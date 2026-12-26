//! Tab completion: what each shell is given for what is typed.

use super::*;

fn themes() -> Vec<String> {
    [
        "tides\tTides (Dark)",
        "tides:dark\tTides · Dark",
        "tides:light\tTides · Light",
    ]
    .into_iter()
    .chain([
        "nocturne\tNocturne (Dark)",
        "nocturne:dark\tNocturne · Dark",
    ])
    .map(str::to_string)
    .collect()
}

fn bash(line: &str) -> String {
    candidates("bash", &[line, " \t\n\"'><=;|&(:"], themes)
        .unwrap()
        .join(" ")
}

#[test]
fn bash_completes_commands_themes_and_repos() {
    assert_eq!(
        bash("strix-theme "),
        "list current show status set apply repos help"
    );
    assert_eq!(bash("strix-theme s"), "show status set");
    assert_eq!(bash("strix-theme set ti"), "tides tides:dark tides:light");
    assert_eq!(bash("strix-theme show noc"), "nocturne nocturne:dark");
    assert_eq!(bash("strix-theme list "), "");
    assert_eq!(bash("strix-theme set nocturne "), "");
    assert_eq!(bash("strix-theme repos "), "list add remove update check");
    assert_eq!(bash("strix-theme repos u"), "update");
    assert_eq!(bash("strix-theme repos check "), "");
}

#[test]
fn bash_gets_only_what_follows_the_colon() {
    assert_eq!(bash("strix-theme set tides:"), "dark light");
    assert_eq!(bash("strix-theme set tides:d"), "dark");
    // Without ':' among the word breaks bash replaces the whole word
    let whole = candidates("bash", &["strix-theme set tides:d", " \t\n"], themes).unwrap();
    assert_eq!(whole, ["tides:dark"]);
}

#[test]
fn the_themes_are_only_read_when_a_theme_fits() {
    let never = || -> Vec<String> { panic!("the themes were read") };
    assert_eq!(
        candidates("bash", &["strix-theme s", ""], never)
            .unwrap()
            .len(),
        3
    );
    assert!(candidates("zsh", &["repos"], never).unwrap().len() == 5);
}

#[test]
fn zsh_gets_descriptions_and_escaped_colons() {
    let commands = candidates("zsh", &[], themes).unwrap();
    assert_eq!(commands[0], "list:Themes and their variants");
    assert_eq!(commands.len(), 8);
    let found = candidates("zsh", &["set"], themes).unwrap();
    assert_eq!(found[1], "tides\\:dark:Tides · Dark");
    assert_eq!(
        candidates("zsh", &["repos", "check"], themes).unwrap(),
        ["/folders"]
    );
    assert!(candidates("zsh", &["list"], themes).unwrap().is_empty());
}

#[test]
fn fish_gets_every_name_with_its_description() {
    let found = candidates("fish", &["strix-theme set ja"], themes).unwrap();
    assert_eq!(found.len(), 5);
    assert_eq!(found[1], "tides:dark\tTides · Dark");
    assert_eq!(
        candidates("fish", &["strix-theme "], themes).unwrap().len(),
        8
    );
    assert!(
        candidates("fish", &["strix-theme set nocturne "], themes)
            .unwrap()
            .is_empty()
    );
    assert!(candidates("fish", &[], themes).unwrap().len() == 8);
}

#[test]
fn the_hook_carries_the_name_of_the_command() {
    let bash = hook("strix-theme", "bash").unwrap();
    assert!(bash.starts_with("_strix_theme() {"));
    assert!(bash.ends_with("complete -F _strix_theme strix-theme\n"));
    assert!(
        hook("strix-theme", "zsh")
            .unwrap()
            .starts_with("#compdef strix-theme\n")
    );
    assert!(
        hook("strix-theme", "fish")
            .unwrap()
            .starts_with("complete -c strix-theme -f")
    );
    assert!(hook("strix-theme", "tcsh").is_err());
    assert!(!bash.contains('@'));
}
