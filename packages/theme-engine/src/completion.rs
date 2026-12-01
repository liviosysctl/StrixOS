//! Tab completion in bash, zsh and fish. What fits at the cursor is decided here, once for all
//! three: `candidates SHELL ...` prints it the way that shell takes it. `completion SHELL`
//! prints the few lines the shell loads to ask (modules/desktop/theme.nix installs them), which
//! have to be in the shell's own language and are therefore text in this file.

/// The commands people type, with what the shells show next to them
const COMMANDS: [(&str, &str); 8] = [
    ("list", "Themes and their variants"),
    ("current", "The current theme"),
    ("show", "Colors of a theme as JSON"),
    ("status", "Whether every part shows the current theme"),
    ("set", "Switch the theme (needs root)"),
    ("apply", "Apply the stored theme again (needs root)"),
    ("repos", "Theme repositories"),
    ("help", "Usage"),
];

/// The sub-commands of `repos`
const REPOS: [(&str, &str); 5] = [
    ("list", "Connected theme repositories"),
    ("add", "Fetch, check and connect a repository (needs root)"),
    ("remove", "Disconnect a repository (needs root)"),
    ("update", "Take the newest commit that passes (needs root)"),
    ("check", "Check a checkout against layout 1"),
];

/// bash: the function asks with the line up to the cursor and takes one candidate per line.
/// Works with sudo too: bash-completion hands `sudo @command@ ...` over to it.
const BASH: &str = r#"_@function@() {
  mapfile -t COMPREPLY < <(@command@ candidates bash "${COMP_LINE:0:COMP_POINT}" "$COMP_WORDBREAKS" 2>/dev/null)
}
complete -F _@function@ @command@
"#;

/// zsh: asks with the words before the one being typed and takes `name:description` lines
const ZSH: &str = r#"#compdef @command@
local -a fits
fits=(${(f)"$(@command@ candidates zsh "${(@)words[2,CURRENT-1]}" 2>/dev/null)"})
if [[ $fits[1] == /folders ]]; then
  _files -/
elif (( $#fits )); then
  _describe '@command@' fits
fi
"#;

/// fish: asks with the line up to the cursor and takes `name<TAB>description` lines
const FISH: &str = r#"complete -c @command@ -f -a '(@command@ candidates fish (commandline -cp) 2>/dev/null)'
"#;

/// What `shell` loads to complete the command `name`
pub fn hook(name: &str, shell: &str) -> Result<String, String> {
    let text = match shell {
        "bash" => BASH,
        "zsh" => ZSH,
        "fish" => FISH,
        _ => return Err(format!("no completion for {shell}: bash, zsh or fish")),
    };
    Ok(text
        .replace("@function@", &name.replace('-', "_"))
        .replace("@command@", name))
}

#[derive(Debug, PartialEq)]
enum Fits {
    /// Names with their descriptions
    Words(Vec<(String, String)>),
    /// A folder (the checkout of `repos check`)
    Folders,
}

/// What fits after `before`, the words between the command and the one being typed. `themes`
/// gives everything `set` takes as "<name>\t<description>" and is only asked when needed.
fn fits(before: &[&str], themes: impl FnOnce() -> Vec<String>) -> Fits {
    let table = |rows: &[(&str, &str)]| {
        rows.iter()
            .map(|(name, about)| (name.to_string(), about.to_string()))
            .collect()
    };
    Fits::Words(match before {
        [] => table(&COMMANDS),
        ["repos"] => table(&REPOS),
        ["repos", "check"] => return Fits::Folders,
        ["set" | "show"] => themes()
            .iter()
            .map(|line| {
                let (name, about) = line.split_once('\t').unwrap_or((line, ""));
                (name.to_string(), about.to_string())
            })
            .collect(),
        _ => Vec::new(),
    })
}

/// The line up to the cursor as words, split at spaces only (bash itself would also split at
/// ':' and break up "janus:dark"). After a space the word being typed is empty.
fn typed(line: &str) -> Vec<&str> {
    let mut words: Vec<&str> = line.split_whitespace().collect();
    if line.is_empty() || line.ends_with(char::is_whitespace) {
        words.push("");
    }
    words
}

/// The lines `shell` gets for `args`: for bash the line up to the cursor and COMP_WORDBREAKS,
/// for zsh the words before the one being typed, for fish the line up to the cursor
pub fn candidates(
    shell: &str,
    args: &[&str],
    themes: impl FnOnce() -> Vec<String>,
) -> Result<Vec<String>, String> {
    match shell {
        "bash" => {
            let words = typed(args.first().copied().unwrap_or_default());
            let (current, before) = words.split_last().unwrap_or((&"", &[]));
            let Fits::Words(found) = fits(before.get(1..).unwrap_or_default(), themes) else {
                return Ok(Vec::new());
            };
            // bash replaces only the part after the last ':' of the word, so the candidates
            // lose what is already typed up to there
            let breaks_at_colon = args.get(1).is_some_and(|breaks| breaks.contains(':'));
            let cut = match current.rfind(':') {
                Some(colon) if breaks_at_colon => colon + 1,
                _ => 0,
            };
            Ok(found
                .into_iter()
                .filter(|(name, _)| name.starts_with(current))
                .map(|(name, _)| name[cut..].to_string())
                .collect())
        }
        "zsh" => Ok(match fits(args, themes) {
            Fits::Folders => vec!["/folders".to_string()],
            // _describe splits a line at its first ':' that has no backslash
            Fits::Words(found) => found
                .into_iter()
                .map(|(name, about)| format!("{}:{about}", name.replace(':', "\\:")))
                .collect(),
        }),
        "fish" => {
            let line = args.join(" ");
            let words = typed(&line);
            let before = words.get(1..words.len() - 1).unwrap_or_default();
            let Fits::Words(found) = fits(before, themes) else {
                return Ok(Vec::new());
            };
            Ok(found
                .into_iter()
                .map(|(name, about)| format!("{name}\t{about}"))
                .collect())
        }
        _ => Err(format!("no completion for {shell}: bash, zsh or fish")),
    }
}

#[cfg(test)]
#[path = "completion_tests.rs"]
mod tests;
