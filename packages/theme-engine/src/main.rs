//! The theme engine: lists, checks and applies themes.
//!
//! Paths and names come from the environment, set by the NixOS module, so the
//! program itself knows nothing about the distribution it runs in.

mod adapters;
mod albums;
mod browser;
mod color;
mod completion;
mod cursor;
mod draw;
mod mark;
mod repos;
mod session;
mod shader;
mod system;
mod terminal;
mod theme;
mod zen;

use std::env;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::process::ExitCode;
use theme::{Catalog, Selection, Theme, Variant};

const USAGE: &str = "\
Usage: {name} <command>

  list                    Themes and their variants, the current one marked
  list --names            Everything `set` takes, one per line with a tab and a
                          description
  current                 The current theme, as <theme>:<variant>
  show [THEME]            Colors of a theme as JSON (default: the current one)
  status                  Whether every part of the system shows the current theme
  set THEME               Switch to THEME (<theme> or <theme>:<variant>), needs root
  apply                   Apply the stored theme again, needs root (runs at boot)

Tab completion:
  completion SHELL        What bash, zsh or fish loads to complete this command
  candidates SHELL ...    What fits at the cursor, asked by those lines

Build and boot:
  check DIR [--default THEME]
                          Check every theme in DIR, exit 1 on any problem
  render KIND THEME [--themes DIR]
                          Print what an adapter needs: tokens, plymouth,
                          palette, hyprland, ghostty, btop, gtk3, gtk4, mpv, lazygit
                          (gtk.css of GTK apps, Files among them), or an SVG:
                          mark, mark-half, mark-closed (its states), mark-turned
                          (its other half), mark-mid (29 to 64 pixels), mark-small
                          (below), word, or a sign from its file, FILE.svg. For
                          an icon as square:NAME, on the plate of an app tile:NAME
  complete DIR --base BASE [--wallpaper FILE]
                          Fill in what the theme in DIR leaves out from the theme
                          in BASE and write it back as a full theme.toml; without
                          a wallpaper.jpg it gets FILE (and BASE/wallpaper.toml)
  draw grub OUT THEME --themes DIR --name NAME --motto TEXT --font-name FONT
            [--wallpaper FILE]
                          Write the pieces of a GRUB theme into OUT (background.svg
                          for rsvg-convert, the box pieces, theme.txt)
  draw plymouth OUT THEME --themes DIR --id ID --name NAME --script FILE
                          Write the pieces of a Plymouth theme into OUT
                          (accent.png, ID.script, ID.plymouth); its pictures are
                          drawn with render
  boot-select             In the initrd: pick the boot splash of the stored theme
  cursor THEME SOURCE TARGET --themes DIR --name NAME
                          Write the Xcursor theme SOURCE (Bibata) into TARGET in the
                          colours of THEME: a deep shade of the accent for the body,
                          the text colour for the rim; only the sizes screens use

Theme repositories (themes from outside, layout 1):
  repos list [--json]     Connected repositories, their commit and themes
  repos add URL           Fetch, check and connect a repository (https:// or
                          owner/repo for GitHub), needs root
  repos remove REPO       Disconnect it (address or name) and remove its themes
  repos cycle REPO on|off Let its themes change among themselves on the
                          desktop (off when connected), needs root
  repos update [REPO]     Take the newest commit that passes, of every
                          repository or of one; a failing one keeps its commit
  repos check DIR         Check a checkout against layout 1 (for theme authors)
  A rebuild makes new themes available: strix-update does both.

The theme of a desktop session (a user service):
  session                 Serve: a plate of the theme's album, another one every
                          CYCLE_PERIOD unless kept, on SESSION_SOCKET
  session call METHOD [JSON]
                          One call to it: state, preview, set, keep, next, variant,
                          effect

Environment: THEMES_DIR, STATE_DIR, RUNTIME_DIR, DEFAULT_THEME, PLYMOUTH_PREFIX,
PLYMOUTH_BASE_CONF, PLYMOUTH_THEMES, PLYMOUTH_CONF, EFI_VARIABLE, EFIVARS_DIR,
CONSOLE_DEVICE, REPOS_FILE, BUILTIN_THEMES, GIT, THEME_REPOS_ALLOW_LOCAL (tests),
SESSION_DIR, SESSION_STATE, SESSION_SOCKET, CYCLE_PERIOD, SESSION_HOOK, PKEXEC,
THEME_COMMAND.
";

/// Settings from the environment. Each command takes what it needs.
struct Config {
    themes_dir: Option<PathBuf>,
    state_dir: Option<PathBuf>,
    runtime_dir: Option<PathBuf>,
    default_theme: Option<String>,
    plymouth_prefix: Option<String>,
    plymouth_base_conf: Option<PathBuf>,
    plymouth_themes: Option<PathBuf>,
    plymouth_conf: Option<PathBuf>,
    efi_variable: Option<String>,
    efivars_dir: PathBuf,
    console_device: PathBuf,
    repos_file: Option<PathBuf>,
    builtin_themes: Option<PathBuf>,
    git: PathBuf,
    allow_local: bool,
}

impl Config {
    fn from_env() -> Config {
        let text = |name: &str| env::var(name).ok().filter(|value| !value.is_empty());
        let path = |name: &str| text(name).map(PathBuf::from);
        Config {
            themes_dir: path("THEMES_DIR"),
            state_dir: path("STATE_DIR"),
            runtime_dir: path("RUNTIME_DIR"),
            default_theme: text("DEFAULT_THEME"),
            plymouth_prefix: text("PLYMOUTH_PREFIX"),
            plymouth_base_conf: path("PLYMOUTH_BASE_CONF"),
            plymouth_themes: path("PLYMOUTH_THEMES"),
            plymouth_conf: path("PLYMOUTH_CONF"),
            efi_variable: text("EFI_VARIABLE"),
            efivars_dir: path("EFIVARS_DIR")
                .unwrap_or_else(|| PathBuf::from("/sys/firmware/efi/efivars")),
            console_device: path("CONSOLE_DEVICE").unwrap_or_else(|| PathBuf::from("/dev/tty0")),
            repos_file: path("REPOS_FILE"),
            builtin_themes: path("BUILTIN_THEMES"),
            git: path("GIT").unwrap_or_else(|| PathBuf::from("git")),
            allow_local: text("THEME_REPOS_ALLOW_LOCAL").is_some_and(|v| v == "1"),
        }
    }

    fn require<'a, T>(value: &'a Option<T>, name: &str) -> Result<&'a T, String> {
        value.as_ref().ok_or_else(|| format!("{name} is not set"))
    }

    fn catalog(&self) -> Result<Catalog, String> {
        Catalog::load(Config::require(&self.themes_dir, "THEMES_DIR")?)
    }

    fn selection_file(&self) -> Result<PathBuf, String> {
        Ok(Config::require(&self.state_dir, "STATE_DIR")?.join("selection"))
    }

    fn default_selection(&self) -> Result<Selection, String> {
        Selection::parse(Config::require(&self.default_theme, "DEFAULT_THEME")?)
    }
}

/// Where the current selection came from
enum Source {
    Stored,
    Default,
    /// The stored one did not work, with the reason
    Fallback(String),
}

/// The theme in effect: the stored selection if it resolves, else the default.
fn current<'a>(
    config: &Config,
    catalog: &'a Catalog,
) -> Result<(&'a Theme, &'a Variant, Source), String> {
    let stored = match config.state_dir {
        Some(_) => match fs::read_to_string(config.selection_file()?) {
            Ok(text) => Some(text),
            Err(error) if error.kind() == io::ErrorKind::NotFound => None,
            Err(error) => return Err(format!("cannot read the stored theme: {error}")),
        },
        None => None,
    };
    let default = config.default_selection()?;
    let broken = |error| format!("the default theme does not work: {error}");
    let Some(text) = stored else {
        let (theme, variant) = catalog.resolve(&default).map_err(broken)?;
        return Ok((theme, variant, Source::Default));
    };
    let choice = Selection::parse(&text);
    let reason = match choice.clone().and_then(|choice| catalog.resolve(&choice)) {
        Ok((theme, variant)) => return Ok((theme, variant, Source::Stored)),
        Err(reason) => reason,
    };
    let (theme, variant) = match &choice {
        Ok(choice) => catalog.stand_in(choice, &default),
        Err(_) => catalog.resolve(&default),
    }
    .map_err(broken)?;
    Ok((theme, variant, Source::Fallback(reason)))
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().collect();
    let name = args
        .first()
        .map(|arg0| {
            Path::new(arg0)
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_default()
        })
        .unwrap_or_else(|| "theme".to_string());
    let config = Config::from_env();
    let rest: Vec<&str> = args.iter().skip(1).map(String::as_str).collect();

    let result = match rest.as_slice() {
        ["list"] => list(&config),
        ["list", "--names"] => list_names(&config),
        ["current"] => print_current(&config),
        ["show"] => show(&config, None),
        ["show", selection] => show(&config, Some(selection)),
        ["status"] => status(&config),
        ["set", selection] => set(&config, selection),
        ["apply"] => apply_stored(&config),
        ["completion", shell] => completion::hook(&name, shell).map(|text| {
            print!("{text}");
            true
        }),
        ["candidates", shell, typed @ ..] => candidates(&config, shell, typed),
        ["check", dir] => check(Path::new(dir), None),
        ["check", dir, "--default", selection] => check(Path::new(dir), Some(selection)),
        ["render", kind, selection] => render(&config, kind, selection, None),
        ["render", kind, selection, "--themes", dir] => {
            render(&config, kind, selection, Some(Path::new(dir)))
        }
        ["complete", dir, "--base", base] => complete(Path::new(dir), Path::new(base), None),
        ["complete", dir, "--base", base, "--wallpaper", picture] => {
            complete(Path::new(dir), Path::new(base), Some(Path::new(picture)))
        }
        ["draw", kind, out, selection, flags @ ..] => {
            draw_files(kind, Path::new(out), selection, flags)
        }
        ["boot-select"] => boot_select(&config),
        [
            "cursor",
            selection,
            source,
            target,
            "--themes",
            dir,
            "--name",
            title,
        ] => make_cursor(
            selection,
            Path::new(source),
            Path::new(target),
            Path::new(dir),
            title,
        ),
        ["repos", "list"] => repos_list(&config),
        ["repos", "list", "--json"] => repos_list_json(&config),
        ["repos", "add", url] => repos_add(&config, url),
        ["repos", "remove", repo] => repos_remove(&config, repo),
        ["repos", "cycle", repo, "on"] => repos_cycle(&config, repo, true),
        ["repos", "cycle", repo, "off"] => repos_cycle(&config, repo, false),
        ["repos", "update"] => repos_update(&config, None),
        ["repos", "update", repo] => repos_update(&config, Some(repo)),
        ["repos", "check", dir] => repos_check(&config, Path::new(dir)),
        ["session"] => session_serve(&config),
        ["session", "call", method] => session_call(method, "{}"),
        ["session", "call", method, params] => session_call(method, params),
        [] | ["help"] | ["--help"] | ["-h"] => {
            print!("{}", USAGE.replace("{name}", &name));
            Ok(true)
        }
        ["--version"] => {
            println!("{name} {}", env!("CARGO_PKG_VERSION"));
            Ok(true)
        }
        _ => {
            eprint!("{}", USAGE.replace("{name}", &name));
            return ExitCode::from(2);
        }
    };
    match result {
        Ok(true) => ExitCode::SUCCESS,
        Ok(false) => ExitCode::FAILURE,
        Err(message) => {
            eprintln!("{name}: {message}");
            ExitCode::FAILURE
        }
    }
}

fn warn_fallback(source: &Source) {
    if let Source::Fallback(reason) = source {
        eprintln!("warning: the stored theme does not work ({reason}), using the default");
    }
}

fn list(config: &Config) -> Result<bool, String> {
    let catalog = config.catalog()?;
    let current = current(config, &catalog).ok().map(|(t, v, source)| {
        warn_fallback(&source);
        (t.id.clone(), v.id.clone())
    });
    for theme in &catalog.themes {
        for variant_id in theme.variant_ids() {
            let variant = &theme.variants[variant_id];
            let mark = if current.as_ref() == Some(&(theme.id.clone(), variant.id.clone())) {
                "*"
            } else {
                " "
            };
            let selection = format!("{}:{}", theme.id, variant.id);
            println!("{mark} {selection:<24} {} · {}", theme.name, variant.name);
        }
    }
    for (id, _) in &catalog.broken {
        println!("  {id:<24} has errors, run the check to see them");
    }
    Ok(true)
}

fn list_names(config: &Config) -> Result<bool, String> {
    let catalog = config.catalog()?;
    for line in adapters::names(&catalog.themes) {
        println!("{line}");
    }
    Ok(true)
}

/// What fits at the cursor, one per line. Without a themes folder there are no themes to offer.
fn candidates(config: &Config, shell: &str, typed: &[&str]) -> Result<bool, String> {
    let themes = || {
        config
            .catalog()
            .map(|catalog| adapters::names(&catalog.themes))
            .unwrap_or_default()
    };
    for line in completion::candidates(shell, typed, themes)? {
        println!("{line}");
    }
    Ok(true)
}

fn print_current(config: &Config) -> Result<bool, String> {
    let catalog = config.catalog()?;
    let (theme, variant, source) = current(config, &catalog)?;
    warn_fallback(&source);
    println!("{}", Selection::resolved(theme, variant));
    Ok(true)
}

fn show(config: &Config, selection: Option<&str>) -> Result<bool, String> {
    let catalog = config.catalog()?;
    let (theme, variant) = match selection {
        Some(text) => catalog.resolve(&Selection::parse(text)?)?,
        None => {
            let (theme, variant, source) = current(config, &catalog)?;
            warn_fallback(&source);
            (theme, variant)
        }
    };
    let json = serde_json::to_string_pretty(&adapters::tokens(theme, variant))
        .map_err(|e| e.to_string())?;
    println!("{json}");
    Ok(true)
}

/// One adapter's outcome, printed as one line by `set`, `apply` and `status`.
enum Outcome {
    Done(String),
    Skipped(String),
    Failed(String),
}

fn report(part: &str, outcome: &Outcome) {
    match outcome {
        Outcome::Done(text) => println!("  {part:<10}{text}"),
        Outcome::Skipped(text) => println!("  {part:<10}skipped: {text}"),
        Outcome::Failed(text) => println!("  {part:<10}FAILED: {text}"),
    }
}

fn set(config: &Config, text: &str) -> Result<bool, String> {
    let selection = Selection::parse(text)?;
    let catalog = config.catalog()?;
    // Check before storing anything
    catalog.resolve(&selection)?;
    if !system::is_root() {
        return Err("switching the theme needs root, run it with sudo".to_string());
    }
    let state_dir = Config::require(&config.state_dir, "STATE_DIR")?;
    fs::create_dir_all(state_dir)
        .map_err(|e| format!("cannot create {}: {e}", state_dir.display()))?;
    let _lock = system::Lock::take(&state_dir.join(".lock"))
        .map_err(|e| format!("cannot lock {}: {e}", state_dir.display()))?;
    system::write_atomic(
        &config.selection_file()?,
        format!("{selection}\n").as_bytes(),
        0o644,
    )
    .map_err(|e| format!("cannot store the theme: {e}"))?;
    apply(config, &catalog)
}

fn apply_stored(config: &Config) -> Result<bool, String> {
    if !system::is_root() {
        return Err("applying the theme needs root, run it with sudo".to_string());
    }
    let catalog = config.catalog()?;
    for (id, _) in &catalog.broken {
        eprintln!("warning: the theme \"{id}\" has errors and is left out");
    }
    match &config.state_dir {
        Some(state_dir) => {
            fs::create_dir_all(state_dir)
                .map_err(|e| format!("cannot create {}: {e}", state_dir.display()))?;
            let _lock = system::Lock::take(&state_dir.join(".lock"))
                .map_err(|e| format!("cannot lock {}: {e}", state_dir.display()))?;
            apply(config, &catalog)
        }
        None => apply(config, &catalog),
    }
}

/// Brings every part of the system to the current theme.
fn apply(config: &Config, catalog: &Catalog) -> Result<bool, String> {
    let (theme, variant, source) = current(config, catalog)?;
    warn_fallback(&source);
    let selection = Selection::resolved(theme, variant);
    println!("{} · {} ({selection})", theme.name, variant.name);

    let outcomes = [
        ("tokens", apply_tokens(config, theme, variant)),
        ("console", apply_console(config, variant)),
        ("plymouth", apply_plymouth(config, &selection)),
        ("boot", apply_boot(config, &selection)),
    ];
    let mut ok = true;
    for (part, outcome) in &outcomes {
        report(part, outcome);
        ok &= !matches!(outcome, Outcome::Failed(_));
    }
    Ok(ok)
}

fn apply_tokens(config: &Config, theme: &Theme, variant: &Variant) -> Outcome {
    let Some(runtime_dir) = &config.runtime_dir else {
        return Outcome::Skipped("RUNTIME_DIR is not set".to_string());
    };
    let json = match serde_json::to_string_pretty(&adapters::tokens(theme, variant)) {
        Ok(json) => json + "\n",
        Err(error) => return Outcome::Failed(error.to_string()),
    };
    // The files of the desktop first: programs that follow tokens.json reload them on its change
    let files = [
        ("hyprland.lua", adapters::hyprland(theme, variant)),
        ("ghostty", terminal::ghostty(theme, variant)),
        ("btop.theme", adapters::btop(theme, variant)),
        ("tokens.json", json),
    ];
    let result = fs::create_dir_all(runtime_dir)
        .and_then(|()| {
            files.iter().try_for_each(|(name, text)| {
                system::write_atomic(&runtime_dir.join(name), text.as_bytes(), 0o644)
            })
        })
        .and_then(|()| system::symlink_atomic(&theme.dir, &runtime_dir.join("current")));
    match result {
        Ok(()) => Outcome::Done(format!("{}", runtime_dir.join("tokens.json").display())),
        Err(error) => Outcome::Failed(format!(
            "cannot write to {}: {error}",
            runtime_dir.display()
        )),
    }
}

fn apply_console(config: &Config, variant: &Variant) -> Outcome {
    let device = &config.console_device;
    match system::set_console_palette(device, &adapters::console_palette(variant)) {
        Ok(()) => match system::redraw_console(device) {
            Ok(true) => Outcome::Done("palette set, screen redrawn".to_string()),
            Ok(false) => Outcome::Done(
                "palette set (the visible console is in graphics mode, the others redraw when switched to)"
                    .to_string(),
            ),
            Err(error) => Outcome::Failed(format!(
                "palette set, but the screen could not be redrawn: {error}"
            )),
        },
        Err(error) if error.kind() == io::ErrorKind::NotFound => Outcome::Skipped(format!(
            "no virtual console ({} is missing)",
            config.console_device.display()
        )),
        Err(error) => Outcome::Failed(format!(
            "cannot set the palette on {}: {error}",
            config.console_device.display()
        )),
    }
}

/// Plymouth outside the initrd: the splash at shutdown and reboot.
fn apply_plymouth(config: &Config, selection: &Selection) -> Outcome {
    let (Some(prefix), Some(base), Some(runtime_dir)) = (
        &config.plymouth_prefix,
        &config.plymouth_base_conf,
        &config.runtime_dir,
    ) else {
        return Outcome::Skipped("no boot splash configured".to_string());
    };
    let variant = selection.variant.as_deref().expect("resolved selection");
    let name = adapters::plymouth_name(prefix, &selection.theme, variant);
    let base_text = match fs::read_to_string(base) {
        Ok(text) => text,
        Err(error) => return Outcome::Failed(format!("cannot read {}: {error}", base.display())),
    };
    let missing = config
        .plymouth_themes
        .as_ref()
        .is_some_and(|dir| !dir.join(&name).join(format!("{name}.plymouth")).is_file());
    let (conf, text) = if missing {
        (
            base_text.clone(),
            format!("no splash \"{name}\", kept the default"),
        )
    } else {
        (
            adapters::plymouth_conf(&base_text, &name),
            format!("splash {name}"),
        )
    };
    match system::write_atomic(&runtime_dir.join("plymouthd.conf"), conf.as_bytes(), 0o644) {
        Ok(()) if missing => Outcome::Failed(text),
        Ok(()) => Outcome::Done(text),
        Err(error) => Outcome::Failed(format!("cannot write plymouthd.conf: {error}")),
    }
}

/// The boot splash in the initrd reads the theme from an EFI variable.
fn apply_boot(config: &Config, selection: &Selection) -> Outcome {
    let Some(name) = &config.efi_variable else {
        return Outcome::Skipped("no boot splash configured".to_string());
    };
    let variable = system::EfiVariable::new(&config.efivars_dir, name);
    if !variable.available() {
        return Outcome::Skipped("not booted with EFI".to_string());
    }
    let value = selection.to_string();
    match variable.read() {
        Ok(Some(stored)) if stored == value.as_bytes() => {
            return Outcome::Done("next boot already shows it".to_string());
        }
        Ok(_) => {}
        Err(error) => {
            return Outcome::Failed(format!("cannot read {}: {error}", variable.path.display()));
        }
    }
    match variable.write(value.as_bytes()) {
        Ok(()) => Outcome::Done("from the next boot".to_string()),
        Err(error) => Outcome::Failed(format!("cannot write {}: {error}", variable.path.display())),
    }
}

fn status(config: &Config) -> Result<bool, String> {
    let catalog = config.catalog()?;
    let (theme, variant, source) = current(config, &catalog)?;
    let selection = Selection::resolved(theme, variant);
    let origin = match &source {
        Source::Stored => "stored".to_string(),
        Source::Default => "default, nothing stored".to_string(),
        Source::Fallback(reason) => format!("default, the stored one does not work: {reason}"),
    };
    println!("{} · {} ({selection}, {origin})", theme.name, variant.name);

    let tokens = match &config.runtime_dir {
        None => Outcome::Skipped("RUNTIME_DIR is not set".to_string()),
        Some(dir) => {
            let path = dir.join("tokens.json");
            match fs::read_to_string(&path)
                .map(|text| serde_json::from_str::<serde_json::Value>(&text))
            {
                Ok(Ok(value)) if value == adapters::tokens(theme, variant) => {
                    Outcome::Done(format!("{}", path.display()))
                }
                Ok(Ok(_)) => {
                    Outcome::Failed(format!("{} holds another theme, run apply", path.display()))
                }
                Ok(Err(error)) => Outcome::Failed(format!("{} is broken: {error}", path.display())),
                Err(error) => Outcome::Failed(format!("cannot read {}: {error}", path.display())),
            }
        }
    };
    let console = match system::console_palette(&config.console_device) {
        Ok(palette) if palette == adapters::console_palette(variant) => {
            Outcome::Done("palette matches".to_string())
        }
        Ok(_) => Outcome::Failed("another palette is set, run apply".to_string()),
        Err(error) if error.kind() == io::ErrorKind::NotFound => {
            Outcome::Skipped("no virtual console".to_string())
        }
        Err(error) if error.kind() == io::ErrorKind::PermissionDenied => {
            Outcome::Skipped("needs root to read".to_string())
        }
        Err(error) => Outcome::Failed(format!("cannot read the palette: {error}")),
    };
    let plymouth = match (&config.plymouth_prefix, &config.runtime_dir) {
        (Some(prefix), Some(dir)) => {
            let name = adapters::plymouth_name(prefix, &selection.theme, &variant.id);
            match fs::read_to_string(dir.join("plymouthd.conf")) {
                Ok(text)
                    if text
                        .lines()
                        .any(|line| line.trim() == format!("Theme={name}")) =>
                {
                    Outcome::Done(format!("splash {name}"))
                }
                Ok(_) => Outcome::Failed(format!("plymouthd.conf does not name {name}, run apply")),
                Err(error) => Outcome::Failed(format!("cannot read plymouthd.conf: {error}")),
            }
        }
        _ => Outcome::Skipped("no boot splash configured".to_string()),
    };
    let boot = match &config.efi_variable {
        None => Outcome::Skipped("no boot splash configured".to_string()),
        Some(name) => {
            let variable = system::EfiVariable::new(&config.efivars_dir, name);
            if !variable.available() {
                Outcome::Skipped("not booted with EFI".to_string())
            } else {
                match variable.read() {
                    Ok(Some(value)) if value == selection.to_string().as_bytes() => {
                        Outcome::Done("next boot shows it".to_string())
                    }
                    Ok(Some(value)) => Outcome::Failed(format!(
                        "next boot shows {}, run apply",
                        String::from_utf8_lossy(&value)
                    )),
                    Ok(None) => {
                        Outcome::Failed("nothing stored for the next boot, run apply".to_string())
                    }
                    Err(error) => {
                        Outcome::Failed(format!("cannot read {}: {error}", variable.path.display()))
                    }
                }
            }
        }
    };

    let mut ok = true;
    for (part, outcome) in [
        ("tokens", &tokens),
        ("console", &console),
        ("plymouth", &plymouth),
        ("boot", &boot),
    ] {
        report(part, outcome);
        ok &= !matches!(outcome, Outcome::Failed(_));
    }
    Ok(ok)
}

fn check(dir: &Path, default: Option<&str>) -> Result<bool, String> {
    let catalog = Catalog::load(dir)?;
    for theme in &catalog.themes {
        println!(
            "ok      {:<16} {}",
            theme.id,
            theme.variant_ids().join(", ")
        );
    }
    for (id, errors) in &catalog.broken {
        println!("ERROR   {id}");
        for error in errors {
            println!("          {error}");
        }
    }
    let mut ok = catalog.broken.is_empty();
    if catalog.themes.is_empty() && catalog.broken.is_empty() {
        println!("ERROR   no theme in {}", dir.display());
        ok = false;
    }
    if let Some(text) = default {
        match Selection::parse(text).and_then(|selection| catalog.resolve(&selection).map(|_| ())) {
            Ok(()) => println!("ok      default {text}"),
            Err(error) => {
                println!("ERROR   default {text}: {error}");
                ok = false;
            }
        }
    }
    Ok(ok)
}

/// draw grub|plymouth: the boot pictures of a variant, as files in a folder
fn draw_files(kind: &str, out: &Path, selection: &str, flags: &[&str]) -> Result<bool, String> {
    let mut values = std::collections::BTreeMap::new();
    let mut rest = flags.iter();
    while let Some(flag) = rest.next() {
        let name = flag
            .strip_prefix("--")
            .ok_or_else(|| format!("expected an option, got \"{flag}\""))?;
        let value = rest
            .next()
            .ok_or_else(|| format!("--{name} needs a value"))?;
        values.insert(name, *value);
    }
    let need = |name: &str| -> Result<&str, String> {
        values
            .get(name)
            .copied()
            .ok_or_else(|| format!("draw {kind} needs --{name}"))
    };
    let catalog = Catalog::load(Path::new(need("themes")?))?;
    let (theme, variant) = catalog.resolve(&Selection::parse(selection)?)?;
    let known: &[&str] = match kind {
        "grub" => &["themes", "name", "motto", "font-name", "wallpaper"],
        "plymouth" => &["themes", "id", "name", "script"],
        other => return Err(format!("unknown kind \"{other}\" (known: grub, plymouth)")),
    };
    if let Some(extra) = values.keys().find(|k| !known.contains(k)) {
        return Err(format!("draw {kind} does not take --{extra}"));
    }
    if kind == "grub" {
        let options = draw::Grub {
            name: need("name")?,
            motto: need("motto")?,
            font_name: need("font-name")?,
            wallpaper: values.get("wallpaper").map(Path::new),
        };
        draw::grub(out, theme, variant, &options)?;
    } else {
        let script = fs::read_to_string(need("script")?).map_err(|e| e.to_string())?;
        draw::plymouth(out, variant, need("id")?, need("name")?, &script)?;
    }
    Ok(true)
}

/// The pointer of one theme: its body a deep shade of the accent, its rim the text colour
fn make_cursor(
    text: &str,
    source: &Path,
    target: &Path,
    themes: &Path,
    title: &str,
) -> Result<bool, String> {
    let catalog = Catalog::load(themes)?;
    let (_, variant) = catalog.resolve(&Selection::parse(text)?)?;
    let paint = cursor::Paint {
        body: variant.color("surface").mix(variant.color("accent"), 0.4),
        rim: variant.color("text"),
    };
    cursor::recolor_theme(source, target, title, paint)?;
    Ok(true)
}

fn render(config: &Config, kind: &str, text: &str, themes: Option<&Path>) -> Result<bool, String> {
    let catalog = match themes {
        Some(dir) => Catalog::load(dir)?,
        None => config.catalog()?,
    };
    let (theme, variant) = catalog.resolve(&Selection::parse(text)?)?;
    let output = match kind {
        "tokens" => {
            serde_json::to_string_pretty(&adapters::tokens(theme, variant))
                .map_err(|e| e.to_string())?
                + "\n"
        }
        "plymouth" => adapters::plymouth_colors(variant),
        "palette" => adapters::palette_lines(variant).join("\n") + "\n",
        "hyprland" => adapters::hyprland(theme, variant),
        "ghostty" => terminal::ghostty(theme, variant),
        "btop" => adapters::btop(theme, variant),
        "gtk3" => adapters::gtk3(theme, variant),
        "gtk4" => adapters::gtk4(theme, variant),
        "mpv" => adapters::mpv(theme, variant),
        "lazygit" => adapters::lazygit(theme, variant),
        other => {
            let (shape, name) = other
                .split_once(':')
                .filter(|(shape, _)| ["square", "tile"].contains(shape))
                .unwrap_or(("", other));
            let mark = if name.ends_with(".svg") {
                let drawing =
                    fs::read_to_string(name).map_err(|e| format!("cannot read {name}: {e}"))?;
                mark::Mark::read(drawing).map_err(|e| format!("{name}: {e}"))?
            } else {
                mark::Mark::named(name).ok_or_else(|| {
                    format!(
                        "unknown kind \"{other}\" (known: tokens, plymouth, palette, hyprland, ghostty, btop, gtk3, gtk4, mpv, lazygit, {}, FILE.svg)",
                        mark::NAMES.join(", ")
                    )
                })?
            };
            match shape {
                "tile" => mark.tile(variant),
                "square" => mark.square().svg(variant, ""),
                _ => mark.svg(variant, ""),
            }
        }
    };
    print!("{output}");
    Ok(true)
}

/// Runs in the initrd before Plymouth starts. Never fails the boot: on any
/// problem the default splash stays.
fn boot_select(config: &Config) -> Result<bool, String> {
    let result = (|| -> Result<String, String> {
        let name = Config::require(&config.efi_variable, "EFI_VARIABLE")?;
        let prefix = Config::require(&config.plymouth_prefix, "PLYMOUTH_PREFIX")?;
        let themes = Config::require(&config.plymouth_themes, "PLYMOUTH_THEMES")?;
        let conf_path = Config::require(&config.plymouth_conf, "PLYMOUTH_CONF")?;
        let variable = system::EfiVariable::new(&config.efivars_dir, name);
        if !variable.available() {
            return Ok("not booted with EFI, default splash".to_string());
        }
        let value = match variable
            .read()
            .map_err(|e| format!("cannot read {}: {e}", variable.path.display()))?
        {
            Some(value) => value,
            None => return Ok("no theme stored, default splash".to_string()),
        };
        let text =
            String::from_utf8(value).map_err(|_| "the stored theme is not text".to_string())?;
        let selection = Selection::parse(&text)?;
        let variant = selection
            .variant
            .as_deref()
            .ok_or_else(|| format!("the stored theme \"{text}\" has no variant"))?;
        let splash = adapters::plymouth_name(prefix, &selection.theme, variant);
        if !themes
            .join(&splash)
            .join(format!("{splash}.plymouth"))
            .is_file()
        {
            return Ok(format!(
                "no splash \"{splash}\" in this initrd, default splash"
            ));
        }
        let conf = fs::read_to_string(conf_path)
            .map_err(|e| format!("cannot read {}: {e}", conf_path.display()))?;
        // The file may be a link into the read-only store; the rename replaces the link
        system::write_atomic(
            conf_path,
            adapters::plymouth_conf(&conf, &splash).as_bytes(),
            0o644,
        )
        .map_err(|e| format!("cannot write {}: {e}", conf_path.display()))?;
        Ok(format!("splash {splash} for {selection}"))
    })();
    match result {
        Ok(message) => println!("{message}"),
        Err(message) => println!("{message}, default splash"),
    }
    Ok(true)
}

fn repos_store(config: &Config) -> Result<repos::Store, String> {
    Ok(repos::Store::new(Config::require(
        &config.repos_file,
        "REPOS_FILE",
    )?))
}

/// Ids of the distribution's own themes, which no repository may use
fn builtin_ids(config: &Config) -> Result<Vec<String>, String> {
    let dir = Config::require(&config.builtin_themes, "BUILTIN_THEMES")?;
    let catalog = Catalog::load(dir)?;
    Ok(catalog
        .themes
        .iter()
        .map(|t| t.id.clone())
        .chain(catalog.broken.iter().map(|(id, _)| id.clone()))
        .collect())
}

/// The default theme of the distribution (DEFAULT_THEME in BUILTIN_THEMES): what a theme from
/// outside leaves out comes from it. None when either is not set.
fn base_theme(config: &Config) -> Result<Option<theme::Theme>, String> {
    let (Some(dir), Some(default)) = (&config.builtin_themes, &config.default_theme) else {
        return Ok(None);
    };
    let id = Selection::parse(default)?.theme;
    // A machine may start with a theme from outside; then there is nothing to fill in from
    if !dir.join(&id).is_dir() {
        return Ok(None);
    }
    theme::load(&dir.join(&id))
        .map(Some)
        .map_err(|e| format!("the default theme {id} has errors: {}", e.join("; ")))
}

/// complete: a theme from outside with everything it leaves out taken from the default theme,
/// written back as a full theme.toml; without a picture it gets the default theme's
fn complete(dir: &Path, base_dir: &Path, wallpaper: Option<&Path>) -> Result<bool, String> {
    let base = theme::load(base_dir).map_err(|e| {
        format!(
            "the base theme {} has errors: {}",
            base_dir.display(),
            e.join("; ")
        )
    })?;
    let theme = theme::load_with(dir, Some(&base)).map_err(|e| e.join("\n"))?;
    let note = format!(
        "Completed by the theme engine: every value the theme leaves out is the one of {}.",
        base.id
    );
    system::write_atomic(
        &dir.join("theme.toml"),
        theme::to_toml(&theme, &note).as_bytes(),
        0o644,
    )
    .map_err(|e| format!("cannot write {}: {e}", dir.join("theme.toml").display()))?;
    // Without a picture of its own the theme takes the base's, with its caption when the base
    // has one (wallpaper.toml beside its theme.toml)
    if let Some(picture) = wallpaper
        && !dir.join("wallpaper.jpg").exists()
    {
        fs::copy(picture, dir.join("wallpaper.jpg"))
            .map_err(|e| format!("cannot copy {}: {e}", picture.display()))?;
        let credits = base_dir.join("wallpaper.toml");
        if credits.is_file() {
            fs::copy(&credits, dir.join("wallpaper.toml"))
                .map_err(|e| format!("cannot copy {}: {e}", credits.display()))?;
        }
    }
    Ok(true)
}

/// Runs `work` with everything an update needs, under the lock of STATE_DIR
fn with_updater<T>(
    config: &Config,
    work: impl FnOnce(&repos::Updater) -> Result<T, String>,
) -> Result<T, String> {
    let store = repos_store(config)?;
    let builtin = builtin_ids(config)?;
    let fetcher = repos::Fetcher::new(config.git.clone(), config.allow_local);
    let _lock = match &config.state_dir {
        Some(dir) => {
            fs::create_dir_all(dir).map_err(|e| format!("cannot create {}: {e}", dir.display()))?;
            Some(
                system::Lock::take(&dir.join(".repos.lock"))
                    .map_err(|e| format!("cannot lock {}: {e}", dir.display()))?,
            )
        }
        None => None,
    };
    let scratch = config
        .state_dir
        .clone()
        .map(|dir| dir.join("fetch"))
        .unwrap_or_else(|| env::temp_dir().join("theme-repos"));
    let base = base_theme(config)?;
    let updater = repos::Updater {
        store: &store,
        fetcher: &fetcher,
        builtin: &builtin,
        base: base.as_ref(),
        scratch: &scratch,
    };
    work(&updater)
}

fn short(rev: &Option<String>) -> String {
    rev.as_deref()
        .map(|r| r.chars().take(7).collect())
        .unwrap_or_else(|| "-".to_string())
}

fn repos_list(config: &Config) -> Result<bool, String> {
    let file = repos_store(config)?.load()?;
    if file.repos.is_empty() {
        println!("No theme repository is connected.");
    }
    for repo in &file.repos {
        println!("{}", repo.label());
        println!("  {:<10}{}", "address", repo.url);
        println!("  {:<10}{}", "commit", short(&repo.rev));
        println!("  {:<10}{}", "themes", repo.themes.join(", "));
        if let Some(problem) = &repo.problem {
            println!("  {:<10}{problem}", "problem");
        }
    }
    Ok(true)
}

fn repos_list_json(config: &Config) -> Result<bool, String> {
    let file = repos_store(config)?.load()?;
    let json = serde_json::to_string_pretty(&file.repos).map_err(|e| e.to_string())?;
    println!("{json}");
    Ok(true)
}

fn repos_add(config: &Config, url: &str) -> Result<bool, String> {
    let repo = with_updater(config, |up| up.add(url))?;
    println!(
        "Connected {} at {}: {}",
        repo.label(),
        short(&repo.rev),
        repo.themes.join(", ")
    );
    println!("A rebuild makes the themes available.");
    Ok(true)
}

fn repos_remove(config: &Config, text: &str) -> Result<bool, String> {
    let repo = with_updater(config, |up| up.remove(text))?;
    println!(
        "Removed {} and its themes: {}",
        repo.label(),
        repo.themes.join(", ")
    );
    println!("A rebuild takes them off the system.");
    Ok(true)
}

fn repos_cycle(config: &Config, text: &str, on: bool) -> Result<bool, String> {
    let repo = with_updater(config, |up| up.set_cycle(text, on))?;
    println!(
        "The themes of {} {}: {}",
        repo.label(),
        if on {
            "change among themselves"
        } else {
            "stay until another is chosen"
        },
        repo.themes.join(", ")
    );
    Ok(true)
}

fn repos_update(config: &Config, only: Option<&str>) -> Result<bool, String> {
    let report = with_updater(config, |up| up.update(only))?;
    let mut ok = true;
    for (label, outcome) in &report {
        match outcome {
            repos::Outcome::Current => println!("  {label}: up to date"),
            repos::Outcome::Taken { rev } => {
                println!("  {label}: now at {}", short(&Some(rev.clone())))
            }
            repos::Outcome::Kept { problem } => {
                println!("  {label}: kept the old commit, {problem}");
                ok = false;
            }
        }
    }
    Ok(ok)
}

fn repos_check(config: &Config, dir: &Path) -> Result<bool, String> {
    let builtin = match &config.builtin_themes {
        Some(_) => builtin_ids(config)?,
        None => {
            eprintln!(
                "note: BUILTIN_THEMES is not set, the ids are not compared with the themes of the distribution"
            );
            Vec::new()
        }
    };
    let base = base_theme(config)?;
    if base.is_none() {
        eprintln!(
            "note: DEFAULT_THEME or BUILTIN_THEMES is not set, a theme has to bring every value itself"
        );
    }
    match repos::check(dir, &builtin, &[], base.as_ref()) {
        Ok(checked) => {
            println!("ok      {}: {}", checked.name, checked.themes.join(", "));
            Ok(true)
        }
        Err(fails) => {
            for fail in &fails {
                println!("ERROR   {fail}");
            }
            Ok(false)
        }
    }
}

fn session_settings(config: &Config) -> Result<session::Settings, String> {
    let text = |name: &str| env::var(name).ok().filter(|v| !v.is_empty());
    let need = |name: &str| text(name).ok_or_else(|| format!("{name} is not set"));
    let period = match text("CYCLE_PERIOD") {
        Some(v) => v
            .trim_end_matches('s')
            .parse::<u64>()
            .ok()
            .filter(|s| *s > 0)
            .ok_or_else(|| format!("CYCLE_PERIOD must be seconds, not \"{v}\""))?,
        None => 600,
    };
    Ok(session::Settings {
        themes_dir: Config::require(&config.themes_dir, "THEMES_DIR")?.clone(),
        system_dir: config.runtime_dir.clone(),
        selection_file: config.state_dir.as_ref().map(|d| d.join("selection")),
        default_theme: Config::require(&config.default_theme, "DEFAULT_THEME")?.clone(),
        albums_file: text("ALBUMS_FILE").map(PathBuf::from),
        repos_file: config.repos_file.clone(),
        dir: PathBuf::from(need("SESSION_DIR")?),
        state_file: PathBuf::from(need("SESSION_STATE")?),
        socket: PathBuf::from(need("SESSION_SOCKET")?),
        period: std::time::Duration::from_secs(period),
        hook: text("SESSION_HOOK").map(PathBuf::from),
        pkexec: PathBuf::from(text("PKEXEC").unwrap_or_else(|| "pkexec".into())),
        command: text("THEME_COMMAND").map(PathBuf::from),
        browser: ["BROWSER_BASE", "BROWSER_USER"]
            .into_iter()
            .filter_map(text)
            .map(PathBuf::from)
            .collect(),
    })
}

fn session_serve(config: &Config) -> Result<bool, String> {
    session::serve(session_settings(config)?)?;
    Ok(true)
}

fn session_call(method: &str, params: &str) -> Result<bool, String> {
    let socket = env::var("SESSION_SOCKET").map_err(|_| "SESSION_SOCKET is not set".to_string())?;
    let params: serde_json::Value =
        serde_json::from_str(params).map_err(|e| format!("the parameters are not JSON: {e}"))?;
    let result = session::call(Path::new(&socket), method, params)?;
    println!(
        "{}",
        serde_json::to_string_pretty(&result).map_err(|e| e.to_string())?
    );
    Ok(true)
}
