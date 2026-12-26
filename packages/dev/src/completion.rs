//! `dev completion PACKAGE NAME`: the tab completion of the theme command in bash, zsh and fish.
//! PACKAGE holds the command NAME and what it prints for each shell (`NAME completion SHELL`,
//! modules/desktop/theme.nix). The command reads the themes of the distribution; nothing is
//! stored, so the default theme is current.
//!
//! Each shell is asked the way it would ask itself. That takes a few lines in the shell's own
//! language, which are text in this file.

use std::env;
use std::path::Path;
use std::process::{Command, Stdio};

/// bash: load the file and call its function as bash would, with the default word breaks
const BASH: &str = r#"source "$1"
COMP_LINE=$3
COMP_POINT=${#3}
COMP_WORDBREAKS=$' \t\n"\'><=;|&(:'
COMPREPLY=()
"$2"
printf '%s\n' "${COMPREPLY[@]}"
"#;

/// zsh: the file with _describe and _files standing in for the completion system, printing
/// what they get
const ZSH: &str = r#"_describe() { print -rl -- "${(@P)2}" }
_files() { print -r -- /folders }
run() { source "$1" }
file=$1; CURRENT=$2; shift 2; words=("$@")
run "$file"
"#;

const COMMANDS: &str = "apply current help list repos set show status";
const REPOS: &str = "add check list remove update";

/// What a shell printed as candidates: sorted, in one line
fn sorted(lines: impl Iterator<Item = String>) -> String {
    let mut names: Vec<String> = lines.filter(|name| !name.is_empty()).collect();
    names.sort();
    names.join(" ")
}

/// The name in a line of _describe: up to the first ':' without a backslash
fn described(line: &str) -> String {
    let mut name = String::new();
    let mut chars = line.chars();
    while let Some(c) = chars.next() {
        match c {
            '\\' => name.extend(chars.next()),
            ':' => break,
            _ => name.push(c),
        }
    }
    name
}

struct Check<'a> {
    package: &'a Path,
    name: &'a str,
    failed: bool,
}

impl Check<'_> {
    /// Runs a shell with the package's commands in its PATH; what it prints, line by line
    fn ask(&self, shell: &str, args: &[&str]) -> Result<Vec<String>, String> {
        let mut path = self.package.join("bin").into_os_string();
        path.push(":");
        path.push(env::var_os("PATH").unwrap_or_default());
        let output = Command::new(shell)
            .args(args)
            .env("PATH", path)
            .stderr(Stdio::inherit())
            .output()
            .map_err(|e| format!("{shell}: {e}"))?;
        if !output.status.success() {
            return Err(format!("{shell} failed"));
        }
        let text = String::from_utf8_lossy(&output.stdout);
        Ok(text.lines().map(str::to_string).collect())
    }

    fn compare(&mut self, shell: &str, line: &str, expected: &str, got: &str) {
        let line = format!("\"{line}\"");
        if got == expected {
            println!("ok   {shell:<5} {line:<30} -> {got}");
        } else {
            println!("FAIL {shell:<5} {line:<30} -> {got}, expected {expected}");
            self.failed = true;
        }
    }

    fn bash(&mut self, typed: &str, expected: &str) -> Result<(), String> {
        let file = self
            .package
            .join("share/bash-completion/completions")
            .join(self.name);
        let function = format!("_{}", self.name.replace('-', "_"));
        let line = format!("{} {typed}", self.name);
        let asked = [
            "-c",
            BASH,
            "bash",
            &file.to_string_lossy(),
            &function,
            &line,
        ];
        let got = sorted(self.ask("bash", &asked)?.into_iter());
        self.compare("bash", &line, expected, &got);
        Ok(())
    }

    /// `before` are the words after the command and before the one being typed
    fn zsh(&mut self, before: &[&str], expected: &str) -> Result<(), String> {
        let file = self
            .package
            .join("share/zsh/site-functions")
            .join(format!("_{}", self.name));
        let current = (before.len() + 2).to_string();
        let file = file.to_string_lossy();
        let mut asked = vec!["-f", "-c", ZSH, "zsh", &file, &current, self.name];
        asked.extend(before);
        asked.push("");
        let got = sorted(self.ask("zsh", &asked)?.iter().map(|line| described(line)));
        let line = format!("{} {} <{current}>", self.name, before.join(" "));
        self.compare("zsh", &line.replace("  ", " "), expected, &got);
        Ok(())
    }

    /// fish is asked itself which completions it offers
    fn fish(&mut self, typed: &str, expected: &str) -> Result<(), String> {
        let folder = self.package.join("share/fish/vendor_completions.d");
        let line = format!("{} {typed}", self.name);
        let script = format!(
            "set fish_complete_path {} $fish_complete_path; complete -C '{line}'",
            folder.display()
        );
        let offered = self.ask("fish", &["--no-config", "-c", &script])?;
        let names = offered
            .iter()
            .map(|line| line.split('\t').next().unwrap_or_default().to_string());
        let got = sorted(names);
        self.compare("fish", &line, expected, &got);
        Ok(())
    }
}

pub fn run(package: &Path, name: &str) -> Result<bool, String> {
    let mut check = Check {
        package,
        name,
        failed: false,
    };

    // Every theme with its variants, as the command itself lists them
    let command = package.join("bin").join(name);
    let names = check.ask(&command.to_string_lossy(), &["list", "--names"])?;
    let themes = sorted(names.iter().map(|line| match line.split_once('\t') {
        Some((theme, _)) => theme.to_string(),
        None => line.clone(),
    }));
    let nocturne = "nocturne nocturne:dark nocturne:light";

    check.bash("", COMMANDS)?;
    check.bash("s", "set show status")?;
    check.bash("set ", &themes)?;
    check.bash("set noc", nocturne)?;
    // bash replaces only the part after ':', so only that part comes back
    check.bash("set nocturne:", "dark light")?;
    check.bash("set nocturne:d", "dark")?;
    check.bash("show noct", nocturne)?;
    check.bash("list ", "")?;
    check.bash("set nocturne ", "")?;
    check.bash("repos ", REPOS)?;
    check.bash("repos u", "update")?;

    check.zsh(&[], COMMANDS)?;
    check.zsh(&["set"], &themes)?;
    check.zsh(&["show"], &themes)?;
    check.zsh(&["list"], "")?;
    check.zsh(&["repos"], REPOS)?;
    check.zsh(&["repos", "check"], "/folders")?;

    check.fish("", COMMANDS)?;
    check.fish("set noc", nocturne)?;
    check.fish("set nocturne:", "nocturne:dark nocturne:light")?;
    check.fish("show ", &themes)?;
    check.fish("set nocturne ", "")?;
    check.fish("repos ", REPOS)?;

    // What each shell loads is well-formed
    let share = package.join("share");
    let zsh = share.join("zsh/site-functions").join(format!("_{name}"));
    let fish = share
        .join("fish/vendor_completions.d")
        .join(format!("{name}.fish"));
    let bash = share.join("bash-completion/completions").join(name);
    check.ask("zsh", &["-n", &zsh.to_string_lossy()])?;
    check.ask("fish", &["--no-config", "-n", &fish.to_string_lossy()])?;
    check.ask("bash", &["-n", &bash.to_string_lossy()])?;

    if check.failed {
        println!("completion checks failed");
        return Ok(false);
    }
    println!("all completion checks passed");
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_described_name_ends_at_the_first_plain_colon() {
        assert_eq!(described("list:Themes and their variants"), "list");
        assert_eq!(
            described("nocturne\\:dark:Nocturne · Dark"),
            "nocturne:dark"
        );
        assert_eq!(described("/folders"), "/folders");
    }

    #[test]
    fn candidates_are_sorted_into_one_line() {
        let lines = ["set", "", "show", "apply"].map(str::to_string);
        assert_eq!(sorted(lines.into_iter()), "apply set show");
    }
}
