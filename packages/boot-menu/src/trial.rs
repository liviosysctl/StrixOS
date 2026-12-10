//! Boot counting. A new version of the system is on trial until it has started once: GRUB counts
//! down its starts in grubenv (modules/boot/loader.nix), and when they are used up it starts the
//! last version that came up instead. Nothing here needs GRUB to know numbers or paths: the
//! versions are named by their place in the menu, "<submenu>><entry>", which is what GRUB's
//! `default` takes.
//!
//!   <var>_trial     the version on trial, as its place in the menu
//!   <var>_left      starts it has left, counted down by GRUB
//!   <var>_good      the last version that came up
//!   <var>_fellback  "1": GRUB used up the starts and started <var>_good instead
//!
//! After every boot loader install `on_install` puts the new default on trial; once the machine
//! is up, `on_good` takes the trial for good, or notices that GRUB went back.

use crate::grubenv::Env;
use std::path::Path;

/// A version of the system in grub.cfg
#[derive(Debug, Clone, PartialEq)]
pub struct Entry {
    /// Its place in the menu: the titles of the submenus and its own, joined by ">"
    pub place: String,
    /// The number of its generation, for the entries of the profile's submenu
    pub generation: Option<u64>,
    /// The system it starts, /nix/store/...-nixos-system-...
    pub system: String,
}

/// The variable names in grubenv: GRUB takes letters, digits and _ only
pub fn prefix(id: &str) -> String {
    id.chars()
        .map(|c| if c.is_ascii_alphanumeric() { c } else { '_' })
        .collect()
}

struct Names {
    trial: String,
    left: String,
    good: String,
    fellback: String,
}

impl Names {
    fn of(id: &str) -> Names {
        let p = prefix(id);
        Names {
            trial: format!("{p}_trial"),
            left: format!("{p}_left"),
            good: format!("{p}_good"),
            fellback: format!("{p}_fellback"),
        }
    }
}

/// The first quoted string of a line: the title of a menuentry or submenu
fn quoted(line: &str) -> Option<&str> {
    let start = line.find(['"', '\''])?;
    let quote = line[start..].chars().next()?;
    let rest = &line[start + 1..];
    Some(&rest[..rest.find(quote)?])
}

/// "Strix - Configuration 42 (2026-12-10 - 0.11.0)" is generation 42
fn generation(title: &str) -> Option<u64> {
    let after = title.split(" - Configuration ").nth(1)?;
    let digits: String = after.chars().take_while(char::is_ascii_digit).collect();
    digits.parse().ok()
}

/// The versions of the system in grub.cfg, in the order of the menu. Only those under the
/// submenu of the system profile ("<distro> - All configurations"): their places stay the same
/// while newer versions come, unlike the first entry, which is always the newest.
pub fn entries(cfg: &str) -> Vec<Entry> {
    enum Block {
        Submenu(String),
        Entry(String),
        Other,
    }
    let mut stack: Vec<Block> = Vec::new();
    let mut found = Vec::new();
    for line in cfg.lines().map(str::trim) {
        if line == "}" {
            stack.pop();
            continue;
        }
        if line.ends_with('{') {
            let title = quoted(line).unwrap_or_default().to_string();
            stack.push(if line.starts_with("submenu ") {
                Block::Submenu(title)
            } else if line.starts_with("menuentry ") {
                Block::Entry(title)
            } else {
                Block::Other
            });
            continue;
        }
        let Some(system) = line
            .strip_prefix("linux ")
            .and_then(|args| {
                args.split_whitespace()
                    .find_map(|a| a.strip_prefix("init="))
            })
            .and_then(|init| init.strip_suffix("/init"))
        else {
            continue;
        };
        let mut titles: Vec<&str> = Vec::new();
        let mut in_profile = false;
        for block in &stack {
            match block {
                Block::Submenu(title) => {
                    in_profile |= title.ends_with(" - All configurations");
                    titles.push(title);
                }
                Block::Entry(title) => titles.push(title),
                Block::Other => {}
            }
        }
        if in_profile && matches!(stack.last(), Some(Block::Entry(_))) {
            let place = titles.join(">");
            found.push(Entry {
                generation: titles.last().and_then(|t| generation(t)),
                place,
                system: system.to_string(),
            });
        }
    }
    found
}

/// The generation a profile link points to: /nix/var/nix/profiles/system -> system-42-link
pub fn profile_generation(profile: &Path) -> Option<u64> {
    let target = std::fs::read_link(profile).ok()?;
    let name = target.file_name()?.to_str()?;
    name.strip_suffix("-link")?.rsplit('-').next()?.parse().ok()
}

/// The entry of a generation
pub fn of_generation(entries: &[Entry], number: u64) -> Option<&Entry> {
    entries.iter().find(|e| e.generation == Some(number))
}

/// The newest entry that starts `system`
pub fn of_system<'a>(entries: &'a [Entry], system: &str) -> Option<&'a Entry> {
    entries.iter().find(|e| e.system == system)
}

/// After a boot loader install: the new default goes on trial with `tries` starts, unless it is
/// the version that came up last. `running`: the place of the system that runs now, which came
/// up and is taken as the good one when none is known yet. `tries` 0 switches counting off.
pub fn on_install(
    env: &mut Env,
    id: &str,
    default: Option<&str>,
    running: Option<&str>,
    tries: u32,
) {
    let n = Names::of(id);
    if tries == 0 {
        for name in [&n.trial, &n.left, &n.fellback] {
            env.remove(name);
        }
        return;
    }
    let Some(default) = default else { return };
    if env.get(&n.good).is_none()
        && let Some(running) = running
    {
        env.set(&n.good, running);
    }
    if env.get(&n.good) == Some(default) {
        env.remove(&n.trial);
        env.remove(&n.left);
        env.remove(&n.fellback);
        return;
    }
    // The same version installed again (a theme copied, the menu rewritten): its count goes on
    if env.get(&n.trial) == Some(default) {
        return;
    }
    env.set(&n.trial, default);
    env.set(&n.left, &tries.to_string());
    env.remove(&n.fellback);
}

#[derive(Debug, PartialEq)]
pub enum Verdict {
    /// Nothing changed: no trial, or another version was picked by hand
    Nothing,
    /// The version came up and is the good one now
    Good,
    /// GRUB used up the starts of `failed` and started the good one. The trial stays until the
    /// good one is the default again, so every start goes back until then.
    WentBack { failed: String },
}

/// The machine is up with `running` (its place in the menu, None when it is not in the menu)
pub fn on_good(env: &mut Env, id: &str, running: Option<&str>) -> Verdict {
    let n = Names::of(id);
    if env.get(&n.fellback) == Some("1") {
        env.remove(&n.fellback);
        if let Some(running) = running {
            env.set(&n.good, running);
        }
        let failed = env.get(&n.trial).unwrap_or_default().to_string();
        return Verdict::WentBack { failed };
    }
    let Some(running) = running else {
        return Verdict::Nothing;
    };
    if env.get(&n.trial) == Some(running) {
        env.set(&n.good, running);
        env.remove(&n.trial);
        env.remove(&n.left);
        return Verdict::Good;
    }
    if env.get(&n.good).is_none() {
        env.set(&n.good, running);
        return Verdict::Good;
    }
    Verdict::Nothing
}

/// The GRUB script that counts the starts down, for extraConfig: one branch per start left.
/// Not after grub-reboot (`boot_once`), which picks its entry once on purpose.
pub fn grub_script(id: &str, tries: u32) -> String {
    let p = prefix(id);
    let mut text = format!(
        "# Boot counting (packages/boot-menu): a new version has {tries} starts to come up\n\
         if [ -z \"${{boot_once}}\" -a -n \"${{{p}_trial}}\" ]; then\n"
    );
    for left in (1..=tries).rev() {
        let keyword = if left == tries { "if" } else { "elif" };
        text.push_str(&format!(
            "  {keyword} [ \"${{{p}_left}}\" = \"{left}\" ]; then\n    set {p}_left={}\n    save_env {p}_left\n",
            left - 1
        ));
    }
    text.push_str(&format!(
        "  elif [ -n \"${{{p}_good}}\" ]; then\n    set default=\"${{{p}_good}}\"\n    set {p}_fellback=1\n    save_env {p}_fellback\n  fi\nfi\n"
    ));
    text
}

#[cfg(test)]
mod tests {
    use super::*;

    const CFG: &str = r#"
function savedefault {
    if [ -z "${boot_once}"]; then
    saved_entry="${chosen}"
    save_env saved_entry
    fi
}
menuentry "Strix" --class nixos --unrestricted {
  search --set=drive1 --fs-uuid 1234-ABCD
  linux ($drive1)//kernels/a-bzImage init=/nix/store/new-nixos-system-x/init loglevel=4
  initrd ($drive1)//kernels/a-initrd
}

if [ -f $prefix/strix/others.cfg ]; then
  source $prefix/strix/others.cfg
fi
submenu "Strix - All configurations" --class submenu {
menuentry "Strix - Configuration 44 (2026-12-10 - 27.05)" --class nixos {
  linux ($drive1)//kernels/a-bzImage init=/nix/store/new-nixos-system-x/init loglevel=4
}

menuentry "Strix - Configuration 43 (2026-12-09 - 27.05)" --class nixos {
  linux ($drive1)//kernels/b-bzImage init=/nix/store/old-nixos-system-x/init loglevel=4
}

}
"#;

    const NEW: &str = "Strix - All configurations>Strix - Configuration 44 (2026-12-10 - 27.05)";
    const OLD: &str = "Strix - All configurations>Strix - Configuration 43 (2026-12-09 - 27.05)";

    #[test]
    fn finds_the_versions_of_the_profile_by_place_generation_and_system() {
        let found = entries(CFG);
        assert_eq!(found.len(), 2);
        assert_eq!(of_generation(&found, 44).unwrap().place, NEW);
        assert_eq!(
            of_system(&found, "/nix/store/old-nixos-system-x")
                .unwrap()
                .place,
            OLD
        );
        assert_eq!(found[1].generation, Some(43));
        assert!(of_generation(&found, 1).is_none());
    }

    #[test]
    fn a_new_version_goes_on_trial_and_comes_up() {
        let mut env = Env::default();
        on_install(&mut env, "strix", Some(NEW), Some(OLD), 2);
        assert_eq!(env.get("strix_good"), Some(OLD));
        assert_eq!(env.get("strix_trial"), Some(NEW));
        assert_eq!(env.get("strix_left"), Some("2"));
        // GRUB counted one start down; installing the same version again keeps the count
        env.set("strix_left", "1");
        on_install(&mut env, "strix", Some(NEW), Some(OLD), 2);
        assert_eq!(env.get("strix_left"), Some("1"));
        assert_eq!(on_good(&mut env, "strix", Some(NEW)), Verdict::Good);
        assert_eq!(env.get("strix_good"), Some(NEW));
        assert_eq!(env.get("strix_trial"), None);
        // The good one as default again: nothing on trial
        on_install(&mut env, "strix", Some(NEW), Some(NEW), 2);
        assert_eq!(env.get("strix_trial"), None);
    }

    #[test]
    fn a_version_that_never_came_up_is_left_until_the_good_one_is_default() {
        let mut env = Env::default();
        on_install(&mut env, "strix", Some(NEW), Some(OLD), 2);
        env.set("strix_left", "0");
        env.set("strix_fellback", "1");
        let verdict = on_good(&mut env, "strix", Some(OLD));
        assert_eq!(verdict, Verdict::WentBack { failed: NEW.into() });
        assert_eq!(env.get("strix_fellback"), None);
        // Still on trial with no starts left: the next start goes back again
        assert_eq!(env.get("strix_trial"), Some(NEW));
        on_install(&mut env, "strix", Some(OLD), Some(OLD), 2);
        assert_eq!(env.get("strix_trial"), None);
    }

    #[test]
    fn a_version_picked_by_hand_changes_nothing_and_zero_tries_switch_it_off() {
        let mut env = Env::default();
        on_install(&mut env, "strix", Some(NEW), Some(OLD), 2);
        assert_eq!(on_good(&mut env, "strix", Some(OLD)), Verdict::Nothing);
        assert_eq!(env.get("strix_trial"), Some(NEW));
        on_install(&mut env, "strix", Some(NEW), Some(OLD), 0);
        assert_eq!(env.get("strix_trial"), None);
        assert_eq!(env.get("strix_left"), None);
    }

    #[test]
    fn the_variables_have_names_grub_takes() {
        assert_eq!(prefix("my-distro"), "my_distro");
        let script = grub_script("strix", 2);
        assert!(script.contains("if [ \"${strix_left}\" = \"2\" ]; then\n    set strix_left=1\n"));
        assert!(
            script.contains("elif [ \"${strix_left}\" = \"1\" ]; then\n    set strix_left=0\n")
        );
        assert!(script.contains("set default=\"${strix_good}\""));
        assert_eq!(script.matches("fi\n").count(), 2);
    }

    #[test]
    fn the_generation_of_a_profile_link() {
        let dir = std::env::temp_dir().join(format!("boot-menu-profile-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let link = dir.join("system");
        let _ = std::fs::remove_file(&link);
        std::os::unix::fs::symlink("system-42-link", &link).unwrap();
        assert_eq!(profile_generation(&link), Some(42));
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
