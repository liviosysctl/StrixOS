//! The theme of a desktop session: `theme session`, a user service.
//!
//! The theme chosen by hand (`theme set`, root) stays the stored choice of the
//! machine, with the boot splash and the EFI variable. On top of it the session
//! shows a plate of that theme's album (`ALBUMS_FILE`): a picture, in the colors the
//! plate has of its own or in those of the album. Every period (10 minutes) it turns to
//! another plate of the album, unless what it shows is kept (Q14: only the runtime
//! theme moves). A theme from a repository has one picture and stays, unless its
//! repository is turned on for the change: then such themes turn among themselves.
//! The session writes its colors into its own folder (`SESSION_DIR`, in `$XDG_RUNTIME_DIR`):
//! tokens.json for the shell and a file for every program that follows the theme. Only what
//! changed is written, and `SESSION_HOOK` gets the names of those files, so a change of plate
//! wakes up as few programs as it can.
//!
//! The shell's theme picker talks to it over a Unix socket, one JSON object per
//! line, like every back end of the shell:
//!
//! ```text
//! {"id": 1, "method": "state"}                         -> the state below
//! {"id": 2, "method": "preview", "params": {"theme": "tides"}}  this session only
//! {"id": 3, "method": "set", "params": {"theme": "tides"}}      the machine's choice (pkexec),
//!                                                      with "plate" that plate of its album
//! {"id": 4, "method": "keep", "params": {"keep": true}}
//! {"id": 5, "method": "next"}
//! {"id": 6, "method": "variant", "params": {"variant": "light"}}  light or dark, for every theme
//! {"id": 7, "method": "effect", "params": {"effect": false}}  the marbling of the terminal
//! {"id": 8, "method": "plate", "params": {"album": "nocturne", "plate": "tower"}}
//! {"event": "changed", "data": <state>}                after every change
//! ```

use crate::adapters;
use crate::albums::Albums;
use crate::browser::Browser;
use crate::shader;
use crate::system;
use crate::theme::{Catalog, Selection, Theme, Variant};
use serde_json::{Value, json};
use std::fs;
use std::io::{self, BufRead, BufReader, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::io::FromRawFd;
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

/// When the desktop moves on to another theme. The same rules as `Cycle` in
/// StrixUI's crate `strix-design`: keeping a theme does not stop the count, a
/// change that falls due while kept is skipped, a theme chosen by hand starts
/// a new period.
#[derive(Clone, Debug, PartialEq)]
pub struct Cycle {
    pub period: Duration,
    pub elapsed: Duration,
    pub kept: bool,
}

impl Cycle {
    pub fn new(period: Duration, kept: bool) -> Cycle {
        assert!(!period.is_zero(), "a cycle needs a period");
        Cycle {
            period,
            elapsed: Duration::ZERO,
            kept,
        }
    }

    pub fn remaining(&self) -> Duration {
        self.period.saturating_sub(self.elapsed)
    }

    /// A theme chosen by hand
    pub fn restart(&mut self) {
        self.elapsed = Duration::ZERO;
    }

    /// Lets `dt` go by. True when the period ran out and the theme is not kept.
    /// After a long pause it changes once, not once per missed period.
    pub fn tick(&mut self, dt: Duration) -> bool {
        self.elapsed += dt;
        if self.elapsed < self.period {
            return false;
        }
        self.elapsed =
            Duration::from_nanos((self.elapsed.as_nanos() % self.period.as_nanos()) as u64);
        !self.kept
    }
}

/// Another entry of `ids` than `current`, every other one equally likely.
pub fn other<'a>(
    ids: &'a [String],
    current: &str,
    pick: &mut impl FnMut(usize) -> usize,
) -> Option<&'a str> {
    let choices: Vec<&String> = ids.iter().filter(|id| *id != current).collect();
    if choices.is_empty() {
        return None;
    }
    Some(choices[pick(choices.len()) % choices.len()])
}

/// A number below `n` from the kernel's random source
fn random_below(n: usize) -> usize {
    let mut bytes = [0u8; 8];
    let ok = fs::File::open("/dev/urandom")
        .and_then(|mut f| f.read_exact(&mut bytes))
        .is_ok();
    let value = if ok {
        u64::from_ne_bytes(bytes)
    } else {
        Instant::now().elapsed().as_nanos() as u64 ^ std::process::id() as u64
    };
    (value % n.max(1) as u64) as usize
}

/// Everything the session needs from the environment
pub struct Settings {
    pub themes_dir: PathBuf,
    /// The machine's runtime folder (RUNTIME_DIR): its tokens.json says what `set` chose
    pub system_dir: Option<PathBuf>,
    pub selection_file: Option<PathBuf>,
    pub default_theme: String,
    /// albums.json of the design system (ALBUMS_FILE): the plates the session turns
    pub albums_file: Option<PathBuf>,
    /// themes.json of the theme repositories: the themes of those with `cycle` on turn among
    /// themselves. Read anew at every change, so Settings switches it without a restart.
    pub repos_file: Option<PathBuf>,
    pub dir: PathBuf,
    pub state_file: PathBuf,
    pub socket: PathBuf,
    pub period: Duration,
    pub hook: Option<PathBuf>,
    /// pkexec and the theme command, for `set`
    pub pkexec: PathBuf,
    pub command: Option<PathBuf>,
    /// The prompt's configuration (PROMPT_BASE, shell/starship.toml): written again with the
    /// palette of the theme as starship.toml
    pub prompt: Option<PathBuf>,
    /// The shape and the settings of the browser (BROWSER_BASE, then BROWSER_USER): browser.toml
    /// of the distribution and the user's own, which changes single lines of it
    pub browser: Vec<PathBuf>,
}

/// The session: which theme it shows and whether it is kept
pub struct Session {
    pub settings: Settings,
    pub catalog: Catalog,
    pub theme: String,
    pub variant: String,
    pub albums: Albums,
    /// The album and the plate on the desktop; empty where the theme is no album
    pub album: String,
    pub plate: String,
    /// The machine's choice when the session last looked
    pub system: String,
    /// The variant the user asked for (light or dark): every theme that has it is shown in it
    pub wish: Option<String>,
    pub cycle: Cycle,
    /// The effect of the terminal (the marbling behind the text) is on
    pub effect: bool,
}

impl Session {
    pub fn new(settings: Settings) -> Result<Session, String> {
        let catalog = Catalog::load(&settings.themes_dir)?;
        let stored = read_state(&settings.state_file);
        let cycle = Cycle::new(settings.period, stored.kept);
        let albums = Albums::load(settings.albums_file.as_deref());
        let mut session = Session {
            settings,
            catalog,
            theme: String::new(),
            variant: String::new(),
            albums,
            album: String::new(),
            plate: String::new(),
            system: String::new(),
            wish: stored.wish.clone(),
            cycle,
            effect: stored.effect,
        };
        session.system = session.system_choice();
        session.pick(&session.wished(&session.system))?;
        session.resume(&stored);
        session.store()?;
        session.write(true)?;
        Ok(session)
    }

    /// The machine's choice: the stored selection if it works, else the default, light or dark as
    /// the stored one was
    pub fn system_choice(&self) -> String {
        let Ok(default) = Selection::parse(&self.settings.default_theme) else {
            return String::new();
        };
        let stored = self
            .settings
            .selection_file
            .as_ref()
            .and_then(|file| fs::read_to_string(file).ok())
            .and_then(|text| Selection::parse(&text).ok());
        let found = match &stored {
            Some(choice) => self
                .catalog
                .resolve(choice)
                .or_else(|_| self.catalog.stand_in(choice, &default)),
            None => self.catalog.resolve(&default),
        };
        found
            .map(|(t, v)| Selection::resolved(t, v).to_string())
            .unwrap_or_default()
    }

    fn resolve(&self, text: &str) -> Result<(&Theme, &Variant), String> {
        self.catalog.resolve(&Selection::parse(text)?)
    }

    /// Takes `text` (theme or theme:variant) with a plate of its album: the one on the desktop
    /// while that is in it, else the first; none for a theme that is no album
    fn pick(&mut self, text: &str) -> Result<(), String> {
        let (theme, variant) = self.resolve(text)?;
        let (theme, variant) = (theme.id.clone(), variant.id.clone());
        match self.albums.album(&theme) {
            Some(album) if album.id == self.album && album.plates.contains(&self.plate) => {}
            Some(album) => {
                self.plate = album.plates[0].clone();
                self.album = album.id.clone();
            }
            None => {
                self.album.clear();
                self.plate.clear();
            }
        }
        self.theme = theme;
        self.variant = variant;
        Ok(())
    }

    /// Shows `text` (theme or theme:variant) in this session and starts a new period.
    pub fn show(&mut self, text: &str) -> Result<(), String> {
        self.pick(text)?;
        self.cycle.restart();
        self.store()?;
        self.write(false)
    }

    /// Where the session left off: the plate it stored comes back, unless the machine's choice
    /// changed since; then that choice stands. A choice the system no longer knows did not
    /// change, the default took its place.
    fn resume(&mut self, stored: &Stored) {
        let same = stored.system.is_empty()
            || stored.system == self.system
            || Selection::parse(&stored.system)
                .is_ok_and(|s| self.catalog.theme(&s.theme).is_none());
        if same && self.albums.has(&stored.album, &stored.plate) {
            // An album without its theme stays away
            let _ = self.place(&stored.album, &stored.plate);
        }
    }

    /// Takes a plate of an album, in the album's theme
    fn place(&mut self, album: &str, plate: &str) -> Result<(), String> {
        if !self.albums.has(album, plate) {
            return Err(format!("the album \"{album}\" has no plate \"{plate}\""));
        }
        self.pick(&self.wished(album))?;
        self.plate = plate.to_string();
        Ok(())
    }

    /// Shows a plate of an album and starts a new period
    pub fn show_plate(&mut self, album: &str, plate: &str) -> Result<(), String> {
        self.place(album, plate)?;
        self.cycle.restart();
        self.store()?;
        self.write(false)
    }

    /// What is on the screen: the theme and the colors of the plate in it
    fn shown(&self) -> Result<(&Theme, &Variant), String> {
        let (theme, variant) = self.resolve(&format!("{}:{}", self.theme, self.variant))?;
        Ok((
            theme,
            theme.plate(&self.plate, &variant.id).unwrap_or(variant),
        ))
    }

    /// Writes the files of what is shown and lets the programs read those that changed. At the
    /// start of a session the hook runs in any case: what it sets outside of the files may be old.
    fn write(&self, start: bool) -> Result<(), String> {
        let (theme, variant) = self.shown()?;
        let changed = write_output(
            &self.settings.dir,
            theme,
            variant,
            self.settings.prompt.as_deref(),
            &self.settings.browser,
            self.effect,
            (!self.plate.is_empty()).then_some((&self.album, &self.plate)),
        )?;
        if start || !changed.is_empty() {
            self.run_hook(&changed);
        }
        Ok(())
    }

    /// `text` in the variant the user asked for, where its theme has that variant
    fn wished(&self, text: &str) -> String {
        let id = text.split(':').next().unwrap_or(text);
        match &self.wish {
            Some(wish)
                if self
                    .catalog
                    .theme(id)
                    .is_some_and(|t| t.variant(wish).is_some()) =>
            {
                format!("{id}:{wish}")
            }
            _ => text.to_string(),
        }
    }

    /// Takes the machine's choice. A variant chosen there by name becomes the user's wish.
    fn adopt(&mut self, system: &str) -> Result<(), String> {
        let variant = |text: &str| text.split_once(':').map(|(_, v)| v.to_string());
        if !self.system.is_empty() && variant(system) != variant(&self.system) {
            self.wish = variant(system);
            self.store()?;
        }
        self.system = system.to_string();
        self.show(&self.wished(system))
    }

    /// The current theme in another variant, from now on for every theme that has it
    pub fn variant(&mut self, variant: &str) -> Result<(), String> {
        let text = format!("{}:{variant}", self.theme);
        self.resolve(&text)?;
        self.wish = Some(variant.to_string());
        self.store()?;
        self.show(&text)
    }

    /// Called when the machine's runtime folder changed: someone ran `set`
    pub fn system_changed(&mut self) -> Result<bool, String> {
        // A theme folder may have come or gone with a rebuild
        if let Ok(catalog) = Catalog::load(&self.settings.themes_dir) {
            self.catalog = catalog;
        }
        let system = self.system_choice();
        if system.is_empty() || system == self.system {
            return Ok(false);
        }
        self.adopt(&system)?;
        Ok(true)
    }

    /// One step of the clock. True when the theme changed.
    pub fn tick(
        &mut self,
        dt: Duration,
        pick: &mut impl FnMut(usize) -> usize,
    ) -> Result<bool, String> {
        if !self.cycle.tick(dt) {
            return Ok(false);
        }
        self.next(pick)
    }

    /// The themes of the repositories turned on for the change
    pub fn cycle_ids(&self) -> Vec<String> {
        let Some(file) = &self.settings.repos_file else {
            return Vec::new();
        };
        let Ok(list) = crate::repos::Store::new(file).load() else {
            return Vec::new();
        };
        list.repos
            .iter()
            .filter(|r| r.cycle)
            .flat_map(|r| r.themes.iter().cloned())
            .filter(|id| self.catalog.theme(id).is_some())
            .collect()
    }

    /// Another plate of the album now; a theme from a repository gives way to another one of the
    /// repositories turned on for the change, where its own is
    pub fn next(&mut self, pick: &mut impl FnMut(usize) -> usize) -> Result<bool, String> {
        if let Some(album) = self.albums.album(&self.album) {
            let Some(plate) = other(&album.plates, &self.plate, pick).map(String::from) else {
                return Ok(false);
            };
            let album = album.id.clone();
            self.show_plate(&album, &plate)?;
            return Ok(true);
        }
        let ids = self.cycle_ids();
        if !ids.contains(&self.theme) {
            return Ok(false);
        }
        let Some(id) = other(&ids, &self.theme, pick).map(String::from) else {
            return Ok(false);
        };
        self.show(&self.wished(&id))?;
        Ok(true)
    }

    pub fn keep(&mut self, kept: bool) -> Result<(), String> {
        self.cycle.kept = kept;
        self.store()
    }

    /// The effect of the terminal on or off: the files of the theme shown are written again,
    /// without starting a new period
    pub fn set_effect(&mut self, on: bool) -> Result<(), String> {
        self.effect = on;
        self.store()?;
        self.write(false)
    }

    /// Writes what the session remembers: the keep flag, the variant the user asked for, whether
    /// the terminal has its effect, the plate on the desktop and the machine's choice it saw
    fn store(&self) -> Result<(), String> {
        let text = format!(
            "{}\n",
            json!({
                "keep": self.cycle.kept, "variant": self.wish, "effect": self.effect,
                "album": self.album, "plate": self.plate, "system": self.system,
            })
        );
        if let Some(dir) = self.settings.state_file.parent() {
            fs::create_dir_all(dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
        }
        system::write_atomic(&self.settings.state_file, text.as_bytes(), 0o600)
            .map_err(|e| format!("cannot store the state of the session: {e}"))
    }

    /// The machine's choice, through pkexec and the theme command. polkit lets
    /// the active local session do this without a password. With a plate of the theme's album the
    /// session shows that one, in the same step.
    pub fn set(&mut self, text: &str, plate: Option<&str>) -> Result<(), String> {
        let id = text.split(':').next().unwrap_or(text);
        if let Some(plate) = plate
            && !self.albums.has(id, plate)
        {
            return Err(format!("the album \"{id}\" has no plate \"{plate}\""));
        }
        // A variant named here is what the user wants from now on; without one the wish stays
        if let Some((_, variant)) = text.split_once(':') {
            self.resolve(text)?;
            self.wish = Some(variant.to_string());
            self.store()?;
        }
        let selection = {
            let (theme, variant) = self.resolve(&self.wished(text))?;
            Selection::resolved(theme, variant).to_string()
        };
        let command =
            self.settings.command.clone().ok_or(
                "THEME_COMMAND is not set, the machine's theme cannot be chosen from here",
            )?;
        let output = Command::new(&self.settings.pkexec)
            .arg(&command)
            .arg("set")
            .arg(&selection)
            .stdin(Stdio::null())
            .output()
            .map_err(|e| format!("cannot run {}: {e}", self.settings.pkexec.display()))?;
        if !output.status.success() {
            let text = String::from_utf8_lossy(&output.stderr);
            let line = text
                .lines()
                .rev()
                .find(|l| !l.trim().is_empty())
                .unwrap_or("failed");
            return Err(format!("the theme could not be set: {}", line.trim()));
        }
        if let Some(plate) = plate {
            self.album = id.to_string();
            self.plate = plate.to_string();
        }
        self.adopt(&selection)
    }

    /// Tells the programs which files changed, by their names
    fn run_hook(&self, changed: &[&'static str]) {
        let Some(hook) = self.settings.hook.clone() else {
            return;
        };
        let changed = changed.to_vec();
        // Never wait for Hyprland or Ghostty here; what the hook says goes to the journal
        thread::spawn(move || {
            match Command::new(&hook)
                .args(&changed)
                .stdin(Stdio::null())
                .status()
            {
                Ok(status) if !status.success() => eprintln!("hook {}: {status}", hook.display()),
                Ok(_) => {}
                Err(e) => eprintln!("hook {}: {e}", hook.display()),
            }
        });
    }

    pub fn state(&self) -> Value {
        let cycle = self.cycle_ids();
        let themes: Vec<Value> = self
            .catalog
            .themes
            .iter()
            .map(|theme| {
                let variant = theme.variant(&theme.default_variant);
                json!({
                    "id": theme.id,
                    "name": theme.name,
                    "description": theme.description,
                    "variants": theme.variant_ids(),
                    "cycle": cycle.contains(&theme.id),
                    "accent": variant.map(|v| v.color("accent").hex()),
                    "second": variant.and_then(|v| v.colors.get("second")).map(|c| c.hex()),
                    "background": variant.map(|v| v.color("background").hex()),
                    "dir": theme.dir.to_string_lossy(),
                })
            })
            .collect();
        json!({
            "theme": self.theme,
            "variant": self.variant,
            "album": self.album,
            "plate": self.plate,
            "system": self.system,
            "keep": self.cycle.kept,
            "effect": self.effect,
            "remaining": self.cycle.remaining().as_secs(),
            "period": self.cycle.period.as_secs(),
            "themes": themes,
        })
    }

    /// One call from a client
    pub fn handle(&mut self, method: &str, params: &Value) -> Result<(Value, bool), String> {
        let text = |key: &str| {
            params
                .get(key)
                .and_then(Value::as_str)
                .ok_or_else(|| format!("{method} needs {key}"))
        };
        let changed = match method {
            "state" => false,
            "preview" => {
                self.show(text("theme")?)?;
                self.store()?;
                true
            }
            "plate" => {
                self.show_plate(text("album")?, text("plate")?)?;
                true
            }
            "set" => {
                let plate = params.get("plate").and_then(Value::as_str);
                self.set(text("theme")?, plate)?;
                true
            }
            "keep" => {
                let kept = params
                    .get("keep")
                    .and_then(Value::as_bool)
                    .ok_or("keep needs keep (true or false)")?;
                self.keep(kept)?;
                true
            }
            "variant" => {
                self.variant(text("variant")?)?;
                true
            }
            "effect" => {
                let on = params
                    .get("effect")
                    .and_then(Value::as_bool)
                    .ok_or("effect needs effect (true or false)")?;
                self.set_effect(on)?;
                true
            }
            "next" => self.next(&mut random_below)?,
            "version" => return Ok((json!(env!("CARGO_PKG_VERSION")), false)),
            _ => return Err(format!("unknown method \"{method}\"")),
        };
        Ok((self.state(), changed))
    }
}

/// What the state file remembers
struct Stored {
    kept: bool,
    wish: Option<String>,
    /// The effect of the terminal, on unless turned off
    effect: bool,
    album: String,
    plate: String,
    /// The machine's choice when the plate was stored
    system: String,
}

fn read_state(file: &Path) -> Stored {
    let state = fs::read_to_string(file)
        .ok()
        .and_then(|text| serde_json::from_str::<Value>(&text).ok());
    let get = |key: &str| state.as_ref().and_then(|v| v.get(key));
    let text = |key: &str| get(key).and_then(Value::as_str).map(String::from);
    Stored {
        kept: get("keep").and_then(Value::as_bool).unwrap_or(false),
        wish: text("variant"),
        effect: get("effect").and_then(Value::as_bool).unwrap_or(true),
        album: text("album").unwrap_or_default(),
        plate: text("plate").unwrap_or_default(),
        system: text("system").unwrap_or_default(),
    }
}

/// Every file of the session for one variant of a theme: tokens.json, hyprland.lua, ghostty (with
/// the effect of the terminal, ghostty.glsl, when `effect`, and the see-through selection,
/// ghostty-selection.glsl), btop.theme, the GTK and Zen files, mpv.conf, lazygit.yml, the palettes
/// of Qt (qt6.conf, qt5.conf), shell.sh and, with the prompt's configuration `prompt`,
/// starship.toml. A file that would stay the same is not touched; the names of the others are
/// returned. tokens.json is the last, so whoever watches it finds the others already new.
/// `plate` is the album and the plate on the desktop; tokens.json names them for the shell.
pub fn write_output(
    dir: &Path,
    theme: &Theme,
    variant: &Variant,
    prompt: Option<&Path>,
    browser: &[PathBuf],
    effect: bool,
    plate: Option<(&String, &String)>,
) -> Result<Vec<&'static str>, String> {
    let browser = Browser::read(browser);
    let mut tokens = adapters::tokens(theme, variant);
    // The plate on the desktop, for the shell: which picture of which album
    if let (Some((album, plate)), Some(map)) = (plate, tokens.as_object_mut()) {
        map.insert("album".into(), json!(album));
        map.insert("plate".into(), json!(plate));
        // The caption is that of the first picture; the shell knows those of the plates itself
        map.remove("caption");
    }
    let tokens = serde_json::to_string_pretty(&tokens).map_err(|e| e.to_string())? + "\n";
    let shader = dir.join("ghostty.glsl");
    let selection = dir.join("ghostty-selection.glsl");
    let mut ghostty = adapters::ghostty(theme, variant);
    // Ghostty runs its shaders in this order: the effect, then the selection on top
    if effect {
        ghostty.push_str(&shader::ghostty_lines(&shader));
    }
    ghostty.push_str(&shader::selection_lines(&selection));
    let files = [
        ("hyprland.lua", adapters::hyprland(theme, variant)),
        ("ghostty.glsl", shader::GHOSTTY.to_string()),
        (
            "ghostty-selection.glsl",
            shader::selection(variant.terminal.selection),
        ),
        ("ghostty", ghostty),
        ("btop.theme", adapters::btop(theme, variant)),
        ("gtk3.css", adapters::gtk3(theme, variant)),
        ("gtk4.css", adapters::gtk4(theme, variant)),
        (
            "zen-userChrome.css",
            adapters::zen_chrome(theme, variant, &browser),
        ),
        (
            "zen-userContent.css",
            adapters::zen_content(theme, variant, &browser),
        ),
        ("zen-user.js", adapters::zen_prefs(theme, variant, &browser)),
        ("mpv.conf", adapters::mpv(theme, variant)),
        ("lazygit.yml", adapters::lazygit(theme, variant)),
        ("qt6.conf", adapters::qt_colors(theme, variant, true)),
        ("qt5.conf", adapters::qt_colors(theme, variant, false)),
        ("shell.sh", adapters::shell_env(theme, variant)),
    ];
    // The prompt never stops a change of theme: without its base, starship.toml keeps the last
    // theme and the shells fall back to shell/starship.toml as it is
    let prompt = prompt.and_then(|path| match fs::read_to_string(path) {
        Ok(base) => Some(adapters::starship(theme, variant, &base)),
        Err(e) => {
            eprintln!("cannot read {}: {e}", path.display());
            None
        }
    });
    let files = files
        .into_iter()
        .chain(prompt.map(|text| ("starship.toml", text)))
        .chain(std::iter::once(("tokens.json", tokens)));
    fs::create_dir_all(dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
    let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o755));
    let mut changed = Vec::new();
    for (name, text) in files {
        let path = dir.join(name);
        if fs::read(&path).is_ok_and(|old| old == text.as_bytes()) {
            continue;
        }
        system::write_atomic(&path, text.as_bytes(), 0o644)
            .map_err(|e| format!("cannot write {}: {e}", path.display()))?;
        changed.push(name);
    }
    let current = dir.join("current");
    if fs::read_link(&current).ok().as_ref() != Some(&theme.dir) {
        system::symlink_atomic(&theme.dir, &current)
            .map_err(|e| format!("cannot link {}: {e}", current.display()))?;
    }
    Ok(changed)
}

/// The answer to one line from a client
pub fn answer(session: &Mutex<Session>, line: &str) -> (Value, Option<Value>) {
    let call: Value = match serde_json::from_str(line) {
        Ok(v) => v,
        Err(e) => return (json!({ "error": format!("not JSON: {e}") }), None),
    };
    let id = call.get("id").cloned().unwrap_or(Value::Null);
    let method = call.get("method").and_then(Value::as_str).unwrap_or("");
    let params = call.get("params").cloned().unwrap_or(json!({}));
    let mut session = session.lock().unwrap_or_else(|p| p.into_inner());
    match session.handle(method, &params) {
        Ok((result, changed)) => {
            let event = changed.then(|| json!({ "event": "changed", "data": result.clone() }));
            (json!({ "id": id, "result": result }), event)
        }
        Err(error) => (json!({ "id": id, "error": error }), None),
    }
}

/// The clients, to tell every one of them about a change
type Clients = Arc<Mutex<Vec<UnixStream>>>;

fn broadcast(clients: &Clients, message: &Value) {
    let line = format!("{message}\n");
    let mut clients = clients.lock().unwrap_or_else(|p| p.into_inner());
    clients.retain_mut(|c| c.write_all(line.as_bytes()).is_ok());
}

fn client(session: Arc<Mutex<Session>>, clients: Clients, stream: UnixStream) {
    let Ok(mut out) = stream.try_clone() else {
        return;
    };
    if let Ok(copy) = stream.try_clone() {
        clients.lock().unwrap_or_else(|p| p.into_inner()).push(copy);
    }
    for line in BufReader::new(stream).lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let (reply, event) = answer(&session, &line);
        if out.write_all(format!("{reply}\n").as_bytes()).is_err() {
            break;
        }
        if let Some(event) = event {
            broadcast(&clients, &event);
        }
    }
}

/// Watches the machine's runtime folder with inotify
fn watch(dir: &Path) -> io::Result<fs::File> {
    let path = std::ffi::CString::new(dir.as_os_str().as_encoded_bytes())
        .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "path with a NUL"))?;
    // Safety: plain system calls on a fresh descriptor
    unsafe {
        let fd = libc::inotify_init1(libc::IN_CLOEXEC);
        if fd < 0 {
            return Err(io::Error::last_os_error());
        }
        let mask =
            libc::IN_CLOSE_WRITE | libc::IN_MOVED_TO | libc::IN_CREATE | libc::IN_DELETE_SELF;
        if libc::inotify_add_watch(fd, path.as_ptr(), mask) < 0 {
            let error = io::Error::last_os_error();
            libc::close(fd);
            return Err(error);
        }
        Ok(fs::File::from_raw_fd(fd))
    }
}

/// Runs the session: the socket, the clock and the watch on the machine's choice
pub fn serve(settings: Settings) -> Result<(), String> {
    let socket = settings.socket.clone();
    let system_dir = settings.system_dir.clone();
    if let Some(dir) = socket.parent() {
        fs::create_dir_all(dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
        let _ = fs::set_permissions(dir, fs::Permissions::from_mode(0o700));
    }
    let _ = fs::remove_file(&socket);
    let listener = UnixListener::bind(&socket)
        .map_err(|e| format!("cannot listen on {}: {e}", socket.display()))?;
    let session = Arc::new(Mutex::new(Session::new(settings)?));
    let clients: Clients = Arc::new(Mutex::new(Vec::new()));
    {
        let s = session.lock().unwrap_or_else(|p| p.into_inner());
        eprintln!(
            "session theme {}:{} (machine: {}), kept: {}",
            s.theme, s.variant, s.system, s.cycle.kept
        );
    }
    // The colors are written and the socket listens: the shell may start (Type=notify)
    notify_ready();

    // The clock: one step a second
    {
        let session = Arc::clone(&session);
        let clients = Arc::clone(&clients);
        thread::spawn(move || {
            let mut last = Instant::now();
            loop {
                thread::sleep(Duration::from_secs(1));
                let now = Instant::now();
                let dt = now - last;
                last = now;
                let mut s = session.lock().unwrap_or_else(|p| p.into_inner());
                match s.tick(dt, &mut random_below) {
                    Ok(true) => {
                        eprintln!("cycle: now {} {}", s.theme, s.plate);
                        let state = s.state();
                        drop(s);
                        broadcast(&clients, &json!({ "event": "changed", "data": state }));
                    }
                    Ok(false) => {}
                    Err(e) => eprintln!("cycle: {e}"),
                }
            }
        });
    }

    // `set` from anywhere: the machine's runtime folder changes
    if let Some(dir) = system_dir {
        let session = Arc::clone(&session);
        let clients = Arc::clone(&clients);
        thread::spawn(move || {
            loop {
                match watch(&dir) {
                    Ok(mut file) => {
                        let mut buffer = [0u8; 4096];
                        while file.read(&mut buffer).is_ok_and(|n| n > 0) {
                            // Let the engine finish its files
                            thread::sleep(Duration::from_millis(100));
                            let mut s = session.lock().unwrap_or_else(|p| p.into_inner());
                            if let Ok(true) = s.system_changed() {
                                eprintln!("machine: now {}", s.system);
                                let state = s.state();
                                drop(s);
                                broadcast(&clients, &json!({ "event": "changed", "data": state }));
                            }
                        }
                    }
                    // Not there yet (early in the boot): try again
                    Err(_) => thread::sleep(Duration::from_secs(5)),
                }
            }
        });
    }

    for stream in listener.incoming() {
        let Ok(stream) = stream else { continue };
        let session = Arc::clone(&session);
        let clients = Arc::clone(&clients);
        thread::spawn(move || client(session, clients, stream));
    }
    Ok(())
}

/// Tells systemd the service is ready, when it runs as Type=notify
fn notify_ready() {
    let Some(path) = std::env::var_os("NOTIFY_SOCKET") else {
        return;
    };
    if let Ok(socket) = std::os::unix::net::UnixDatagram::unbound() {
        let _ = socket.send_to(b"READY=1", PathBuf::from(path));
    }
}

/// One call to a running session, for scripts and tests
pub fn call(socket: &Path, method: &str, params: Value) -> Result<Value, String> {
    let mut stream = UnixStream::connect(socket)
        .map_err(|e| format!("no session theme service at {}: {e}", socket.display()))?;
    stream.set_read_timeout(Some(Duration::from_secs(30))).ok();
    let line = format!(
        "{}\n",
        json!({ "id": 1, "method": method, "params": params })
    );
    stream
        .write_all(line.as_bytes())
        .map_err(|e| e.to_string())?;
    for line in BufReader::new(stream).lines() {
        let line = line.map_err(|e| e.to_string())?;
        let value: Value = serde_json::from_str(&line).map_err(|e| e.to_string())?;
        if value.get("event").is_some() {
            continue;
        }
        if let Some(error) = value.get("error").and_then(Value::as_str) {
            return Err(error.to_string());
        }
        return Ok(value.get("result").cloned().unwrap_or(Value::Null));
    }
    Err("the service closed the connection".into())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::theme::tests::GOOD;

    fn scratch(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("session-test-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    fn themes(dir: &Path, ids: &[&str]) {
        for id in ids {
            fs::create_dir_all(dir.join(id)).unwrap();
            fs::write(dir.join(id).join("theme.toml"), GOOD).unwrap();
        }
    }

    fn settings(base: &Path) -> Settings {
        themes(
            &base.join("themes"),
            &["nocturne", "tides", "outside", "second"],
        );
        // One plate in colors of its own
        let file = base.join("themes/nocturne/theme.toml");
        fs::write(file, format!("{GOOD}{SUNSET}")).unwrap();
        fs::write(base.join("albums.json"), ALBUMS).unwrap();
        Settings {
            themes_dir: base.join("themes"),
            system_dir: Some(base.join("system")),
            selection_file: Some(base.join("selection")),
            default_theme: "nocturne".into(),
            albums_file: Some(base.join("albums.json")),
            repos_file: Some(base.join("repos/themes.json")),
            dir: base.join("session"),
            state_file: base.join("state/theme-session.json"),
            socket: base.join("run/theme.sock"),
            period: Duration::from_secs(600),
            hook: None,
            pkexec: PathBuf::from("/nonexistent/pkexec"),
            command: None,
            prompt: Some(base.join("starship.toml")),
            browser: vec![base.join("browser.toml"), base.join("own/browser.toml")],
        }
    }

    fn first(_: usize) -> usize {
        0
    }

    const ALBUMS: &str = r#"[
      { "id": "nocturne", "name": "Nocturne", "plates": [
        { "id": "battersea" }, { "id": "sunset" }, { "id": "tower" } ] },
      { "id": "tides", "name": "Tides", "plates": [{ "id": "wave" }, { "id": "rocks" }] },
      { "id": "lost", "name": "An album without a theme", "plates": [{ "id": "x" }] }
    ]"#;
    const SUNSET: &str = "\n[plates.sunset.dark.colors]\naccent = \"#8a4b1f\"\n";

    fn shown(session: &Session) -> (&str, &str, &str) {
        (&session.theme, &session.album, &session.plate)
    }

    fn tokens(base: &Path) -> Value {
        let text = fs::read_to_string(base.join("session/tokens.json")).unwrap();
        serde_json::from_str(&text).unwrap()
    }

    #[test]
    fn the_session_shows_a_plate_of_an_album_and_turns_the_plates() {
        let base = scratch("albums");
        let mut session = Session::new(settings(&base)).unwrap();
        assert_eq!(shown(&session), ("nocturne", "nocturne", "battersea"));
        let first_plate = tokens(&base);
        assert_eq!(first_plate["album"], "nocturne");
        assert_eq!(first_plate["plate"], "battersea");
        assert_eq!(first_plate["colors"]["accent"], "#c8102e");
        // The change turns the plate, and its colors come with it
        assert!(session.tick(Duration::from_secs(600), &mut first).unwrap());
        assert_eq!(shown(&session), ("nocturne", "nocturne", "sunset"));
        assert_eq!(tokens(&base)["theme"], "nocturne");
        assert!(tokens(&base).get("caption").is_none());
        assert_eq!(tokens(&base)["colors"]["accent"], "#8a4b1f");
        // Another album by name: its first plate. The change stays in it
        session
            .handle("preview", &json!({ "theme": "tides" }))
            .unwrap();
        assert_eq!(shown(&session), ("tides", "tides", "wave"));
        assert!(session.next(&mut first).unwrap());
        assert_eq!(shown(&session), ("tides", "tides", "rocks"));
        // A plate chosen in the picker
        let (state, changed) = session
            .handle("plate", &json!({ "album": "nocturne", "plate": "tower" }))
            .unwrap();
        assert!(changed);
        assert_eq!(state["theme"], "nocturne");
        assert_eq!(state["album"], "nocturne");
        assert_eq!(state["plate"], "tower");
        for bad in [("nocturne", "nowhere"), ("lost", "x"), ("nope", "x")] {
            let params = json!({ "album": bad.0, "plate": bad.1 });
            assert!(session.handle("plate", &params).is_err(), "{bad:?}");
        }
        assert_eq!(shown(&session), ("nocturne", "nocturne", "tower"));
        // The next session takes the plate up again
        let again = Session::new(settings(&base)).unwrap();
        assert_eq!(shown(&again), ("nocturne", "nocturne", "tower"));
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn a_stored_plate_comes_back_until_the_machine_chooses_anew() {
        let base = scratch("albums-system");
        fs::write(base.join("selection"), "tides\n").unwrap();
        let mut session = Session::new(settings(&base)).unwrap();
        assert_eq!(shown(&session), ("tides", "tides", "wave"));
        session.show_plate("nocturne", "sunset").unwrap();
        // The machine still says Tides when the next session starts: the stored plate comes back
        let again = Session::new(settings(&base)).unwrap();
        assert_eq!(shown(&again), ("nocturne", "nocturne", "sunset"));
        // The machine's choice changed while nobody was logged in: it stands
        fs::write(base.join("selection"), "outside\n").unwrap();
        let again = Session::new(settings(&base)).unwrap();
        assert_eq!(shown(&again), ("outside", "", ""));
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn a_choice_that_is_gone_means_the_default_album() {
        let base = scratch("gone");
        let light = GOOD[GOOD.find("[variants.dark]").unwrap()..]
            .replace("variants.dark", "variants.light");
        let file = |s: &Settings| {
            let text = format!("{GOOD}\n{light}{SUNSET}");
            fs::write(s.themes_dir.join("nocturne/theme.toml"), text).unwrap();
        };
        let state = |s: &Settings, text: &str| {
            fs::create_dir_all(s.state_file.parent().unwrap()).unwrap();
            fs::write(&s.state_file, text).unwrap();
        };
        fs::write(base.join("selection"), "retired:light\n").unwrap();
        // The album and the plate it stored are gone as well
        let s = settings(&base);
        file(&s);
        state(
            &s,
            r#"{"keep": true, "album": "old", "plate": "retired", "system": "retired:light"}"#,
        );
        let session = Session::new(s).unwrap();
        assert_eq!(shown(&session), ("nocturne", "nocturne", "battersea"));
        assert_eq!(session.variant, "light");
        assert_eq!(session.system, "nocturne:light");
        assert!(session.cycle.kept);
        // A plate of the default album chosen while the machine still named it stays
        let s = settings(&base);
        file(&s);
        state(
            &s,
            r#"{"album": "nocturne", "plate": "tower", "system": "retired:light"}"#,
        );
        let session = Session::new(s).unwrap();
        assert_eq!(shown(&session), ("nocturne", "nocturne", "tower"));
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn a_change_writes_and_names_only_what_differs() {
        let base = scratch("changed");
        let s = settings(&base);
        let log = base.join("hook.log");
        let hook = base.join("hook");
        fs::write(
            &hook,
            format!("#!/bin/sh\necho \"$*\" >>{}\n", log.display()),
        )
        .unwrap();
        fs::set_permissions(&hook, fs::Permissions::from_mode(0o755)).unwrap();
        let s = Settings {
            hook: Some(hook),
            ..s
        };
        let calls = |n: usize| {
            for _ in 0..200 {
                let text = fs::read_to_string(&log).unwrap_or_default();
                if text.lines().count() >= n {
                    return text.lines().map(String::from).collect::<Vec<_>>();
                }
                thread::sleep(Duration::from_millis(20));
            }
            panic!("the hook ran less than {n} times");
        };
        let mut session = Session::new(s).unwrap();
        assert!(calls(1)[0].contains("hyprland.lua"));
        session.show_plate("nocturne", "sunset").unwrap();
        let line = &calls(2)[1];
        assert!(
            line.contains("btop.theme") && line.ends_with("tokens.json"),
            "{line}"
        );
        // The grounds and the text of the album stay, so Hyprland reads nothing again
        assert!(!line.contains("hyprland.lua"), "{line}");
        assert!(!line.contains("ghostty.glsl"), "{line}");
        // The same plate again: nothing to write and nobody to tell
        session.show_plate("nocturne", "sunset").unwrap();
        thread::sleep(Duration::from_millis(100));
        assert_eq!(calls(2).len(), 2);
        let _ = fs::remove_dir_all(&base);
    }

    #[test]
    fn the_cycle_follows_the_rules_of_the_design_system() {
        let mut c = Cycle::new(Duration::from_secs(600), false);
        assert!(!c.tick(Duration::from_secs(599)));
        assert_eq!(c.remaining(), Duration::from_secs(1));
        assert!(c.tick(Duration::from_secs(1)));
        // A long pause changes once, the rest of the period carries over
        assert!(c.tick(Duration::from_secs(3 * 600 + 20)));
        assert_eq!(c.remaining(), Duration::from_secs(580));
        // Kept: the count goes on, the change that falls due is skipped
        c.kept = true;
        assert!(!c.tick(Duration::from_secs(580)));
        assert_eq!(c.remaining(), Duration::from_secs(600));
        // Let go: nothing at once, the change comes at the next turn
        c.kept = false;
        assert!(!c.tick(Duration::from_secs(1)));
        assert!(c.tick(Duration::from_secs(599)));
        // Chosen by hand: a new period
        c.tick(Duration::from_secs(300));
        c.restart();
        assert_eq!(c.remaining(), Duration::from_secs(600));
    }

    #[test]
    fn another_theme_never_the_same() {
        let ids: Vec<String> = ["a", "b", "c"].iter().map(|s| s.to_string()).collect();
        for n in 0..10 {
            let got = other(&ids, "b", &mut |len| n % len).unwrap();
            assert_ne!(got, "b");
        }
        assert_eq!(other(&ids[..1], "a", &mut first), None);
    }

    #[test]
    fn the_session_starts_on_the_machines_choice_and_writes_a_file_for_everyone() {
        let base = scratch("cycle");
        let s = settings(&base);
        fs::write(base.join("selection"), "tides\n").unwrap();
        fs::write(base.join("starship.toml"), "palette = \"strix\"\n").unwrap();
        let mut session = Session::new(s).unwrap();
        assert_eq!(session.theme, "tides");
        assert_eq!(session.system, "tides:dark");
        let tokens = fs::read_to_string(base.join("session/tokens.json")).unwrap();
        assert!(tokens.contains("\"theme\": \"tides\""), "{tokens}");
        assert!(base.join("session/hyprland.lua").is_file());
        assert!(base.join("session/ghostty").is_file());
        let prompt = fs::read_to_string(base.join("session/starship.toml")).unwrap();
        assert!(
            prompt.contains("[palettes.strix]\n# The colors of"),
            "{prompt}"
        );
        assert!(base.join("session/btop.theme").is_file());
        assert!(base.join("session/mpv.conf").is_file());
        assert!(base.join("session/lazygit.yml").is_file());
        assert!(base.join("session/gtk3.css").is_file());
        assert!(base.join("session/gtk4.css").is_file());
        assert!(base.join("session/zen-userChrome.css").is_file());
        assert!(base.join("session/zen-userContent.css").is_file());
        // Without a browser.toml Zen gets the shape the engine knows, and its settings
        let chrome = fs::read_to_string(base.join("session/zen-userChrome.css")).unwrap();
        assert!(chrome.contains("  --strix-radius: 12px;\n"), "{chrome}");
        let prefs = fs::read_to_string(base.join("session/zen-user.js")).unwrap();
        assert!(
            prefs.contains("user_pref(\"zen.theme.accent-color\", \"#"),
            "{prefs}"
        );

        // Ten minutes later: another plate, always of this album
        for _ in 0..20 {
            let before = session.plate.clone();
            assert!(
                session
                    .tick(Duration::from_secs(600), &mut random_below)
                    .unwrap()
            );
            assert_ne!(session.plate, before);
            assert_eq!(session.theme, "tides");
        }
        // The machine's choice did not move
        assert_eq!(
            fs::read_to_string(base.join("selection")).unwrap(),
            "tides\n"
        );
    }

    #[test]
    fn keep_is_stored_and_skips_the_change() {
        let base = scratch("keep");
        let mut session = Session::new(settings(&base)).unwrap();
        assert_eq!(session.plate, "battersea");
        session.keep(true).unwrap();
        assert!(!session.tick(Duration::from_secs(600), &mut first).unwrap());
        assert_eq!(session.plate, "battersea");
        // A new session reads the flag
        let again = Session::new(settings(&base)).unwrap();
        assert!(again.cycle.kept);
        assert_eq!(
            fs::metadata(base.join("state/theme-session.json"))
                .unwrap()
                .permissions()
                .mode()
                & 0o777,
            0o600
        );
    }

    #[test]
    fn the_effect_of_the_terminal_is_on_until_turned_off() {
        let base = scratch("effect");
        let mut session = Session::new(settings(&base)).unwrap();
        assert!(session.effect);
        let dir = session.settings.dir.clone();
        let ghostty = fs::read_to_string(dir.join("ghostty")).unwrap();
        assert!(ghostty.contains(&format!(
            "custom-shader = {}",
            dir.join("ghostty.glsl").display()
        )));
        assert!(
            fs::read_to_string(dir.join("ghostty.glsl"))
                .unwrap()
                .contains("mainImage")
        );
        let remaining = session.cycle.remaining();
        session
            .handle("effect", &json!({ "effect": false }))
            .unwrap();
        let ghostty = fs::read_to_string(dir.join("ghostty")).unwrap();
        assert!(!ghostty.contains(&format!(
            "custom-shader = {}",
            dir.join("ghostty.glsl").display()
        )));
        // The selection stays see-through without the effect
        assert!(ghostty.contains(&format!(
            "custom-shader = {}",
            dir.join("ghostty-selection.glsl").display()
        )));
        // The plate stays and so does the time until the next one
        assert_eq!(session.plate, "battersea");
        assert!(session.cycle.remaining() <= remaining);
        assert_eq!(session.state()["effect"], false);
        // A new session reads it
        assert!(!Session::new(settings(&base)).unwrap().effect);
        assert!(session.handle("effect", &json!({})).is_err());
    }

    #[test]
    fn the_wished_variant_stays_through_the_change() {
        let base = scratch("variant");
        // Every theme with a light variant beside the dark one
        let both = |settings: &Settings| {
            let light = GOOD[GOOD.find("[variants.dark]").unwrap()..]
                .replace("variants.dark", "variants.light");
            for entry in fs::read_dir(&settings.themes_dir).unwrap() {
                fs::write(
                    entry.unwrap().path().join("theme.toml"),
                    format!("{GOOD}\n{light}"),
                )
                .unwrap();
            }
        };
        let s = settings(&base);
        both(&s);
        let mut session = Session::new(s).unwrap();
        assert_eq!(session.variant, "dark");
        assert!(session.variant("sepia").is_err());
        session.variant("light").unwrap();
        assert_eq!(
            (session.theme.as_str(), session.variant.as_str()),
            ("nocturne", "light")
        );
        // Another plate and another album come in the same variant
        assert!(session.tick(Duration::from_secs(600), &mut first).unwrap());
        assert_eq!(session.plate, "sunset");
        assert_eq!(session.variant, "light");
        session.show_plate("tides", "wave").unwrap();
        assert_eq!(session.variant, "light");
        // A new session reads the wish
        let s = settings(&base);
        both(&s);
        assert_eq!(Session::new(s).unwrap().variant, "light");
    }

    #[test]
    fn preview_and_a_choice_of_the_machine() {
        let base = scratch("preview");
        let mut session = Session::new(settings(&base)).unwrap();
        session.tick(Duration::from_secs(300), &mut first).unwrap();
        let (state, changed) = session
            .handle("preview", &json!({ "theme": "outside" }))
            .unwrap();
        assert!(changed);
        assert_eq!(state["theme"], "outside");
        assert_eq!(state["remaining"], 600);
        assert!(
            session
                .handle("preview", &json!({ "theme": "nope" }))
                .unwrap_err()
                .contains("no theme")
        );
        assert!(
            session
                .handle("preview", &json!({}))
                .unwrap_err()
                .contains("needs theme")
        );
        assert!(
            session
                .handle("dance", &json!({}))
                .unwrap_err()
                .contains("unknown method")
        );

        // `set` somewhere else: the machine's runtime folder changed
        fs::write(base.join("selection"), "tides:dark\n").unwrap();
        assert!(session.system_changed().unwrap());
        assert_eq!(session.theme, "tides");
        assert!(!session.system_changed().unwrap());

        // Without the theme command `set` says why
        let error = session
            .handle("set", &json!({ "theme": "nocturne", "plate": "tower" }))
            .unwrap_err();
        assert!(error.contains("THEME_COMMAND"), "{error}");
        let error = session
            .handle("set", &json!({ "theme": "nocturne", "plate": "wave" }))
            .unwrap_err();
        assert!(error.contains("no plate \"wave\""), "{error}");
    }

    #[test]
    fn the_state_lists_the_themes() {
        let base = scratch("state");
        let mut session = Session::new(settings(&base)).unwrap();
        let state = session.state();
        assert_eq!(state["keep"], false);
        assert_eq!(state["period"], 600);
        let themes = state["themes"].as_array().unwrap();
        assert_eq!(themes.len(), 4);
        let outside = themes.iter().find(|t| t["id"] == "outside").unwrap();
        assert_eq!(outside["cycle"], false);
        assert_eq!(outside["accent"], "#c8102e");

        // A theme from a repository stays
        session.show("outside").unwrap();
        assert!(!session.next(&mut first).unwrap());
        // A repository turned on for the change lets its themes turn, without a restart
        fs::create_dir_all(base.join("repos")).unwrap();
        fs::write(
            base.join("repos/themes.json"),
            r#"{"version": 1, "repos": [{"url": "https://example.org/t", "themes": ["outside", "second", "gone"], "cycle": true}]}"#,
        )
        .unwrap();
        assert!(session.next(&mut first).unwrap());
        assert_eq!(shown(&session), ("second", "", ""));
        let state = session.state();
        let themes = state["themes"].as_array().unwrap();
        let outside = themes.iter().find(|t| t["id"] == "outside").unwrap();
        assert_eq!(outside["cycle"], true);
    }

    #[test]
    fn calls_over_the_socket() {
        let base = scratch("socket");
        let mut s = settings(&base);
        s.system_dir = None;
        let socket = s.socket.clone();
        thread::spawn(move || serve(s).unwrap());
        for _ in 0..100 {
            if socket.exists() {
                break;
            }
            thread::sleep(Duration::from_millis(20));
        }
        // A client that waits for events
        let listener = UnixStream::connect(&socket).unwrap();
        listener
            .set_read_timeout(Some(Duration::from_secs(5)))
            .unwrap();
        let mut events = BufReader::new(listener.try_clone().unwrap());
        (&listener)
            .write_all(b"{\"id\": 9, \"method\": \"state\"}\n")
            .unwrap();
        let mut line = String::new();
        events.read_line(&mut line).unwrap();
        assert!(line.contains("\"id\":9"), "{line}");

        let state = call(&socket, "keep", json!({ "keep": true })).unwrap();
        assert_eq!(state["keep"], true);
        line.clear();
        events.read_line(&mut line).unwrap();
        assert!(line.contains("\"event\":\"changed\""), "{line}");
        let state = call(&socket, "next", json!({})).unwrap();
        assert_ne!(state["plate"], "battersea");
        assert!(
            call(&socket, "nope", json!({}))
                .unwrap_err()
                .contains("unknown method")
        );
    }
}
