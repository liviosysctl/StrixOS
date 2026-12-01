//! The Git hook `commit-msg`: rejects commit messages that don't follow the convention in
//! CONTRIBUTING.md.
//!
//!   <type>(<scope>)!: <description>     scope and ! are optional
//!
//! The Nix dev shell activates it (flake.nix).

use std::fs;
use std::path::Path;

const TYPES: [&str; 11] = [
    "feat", "fix", "perf", "refactor", "docs", "test", "build", "ci", "chore", "revert", "style",
];

/// Messages Git writes itself
const BY_GIT: [&str; 5] = ["Merge ", "Revert \"", "fixup! ", "squash! ", "amend! "];

/// What follows the type: an optional lowercase (scope), an optional `!`, then ": "
fn follows_type(rest: &str) -> bool {
    let rest = match rest.strip_prefix('(') {
        None => rest,
        Some(inner) => {
            let Some((scope, rest)) = inner.split_once(')') else {
                return false;
            };
            let plain = |c: char| c.is_ascii_lowercase() || c.is_ascii_digit();
            let fine =
                scope.starts_with(plain) && scope.chars().all(|c| plain(c) || "./-".contains(c));
            if !fine {
                return false;
            }
            rest
        }
    };
    rest.strip_prefix('!').unwrap_or(rest).starts_with(": ")
}

/// The first line, and what is wrong with the message (nothing when it is fine)
fn verdict(message: &str) -> (&str, Option<String>) {
    let mut lines = message.lines().filter(|line| !line.starts_with('#'));
    let first = lines
        .find(|line| !line.trim().is_empty())
        .unwrap_or_default();
    let second = lines.next().unwrap_or_default();
    if BY_GIT.iter().any(|start| first.starts_with(start)) {
        return (first, None);
    }

    let typed = TYPES
        .iter()
        .filter_map(|kind| first.strip_prefix(kind))
        .any(follows_type);
    let described = first
        .match_indices(": ")
        .any(|(at, _)| first[at + 2..].starts_with(|c: char| c != ' '));
    let length = first.chars().count();
    let problem = if !typed {
        Some("it must start with a type, an optional lowercase (scope) and \": \"".to_string())
    } else if !described {
        Some("the description is missing".to_string())
    } else if first.ends_with('.') {
        Some("no full stop at the end of the first line".to_string())
    } else if length > 72 {
        Some(format!("the first line has {length} characters (max. 72)"))
    } else if !second.trim().is_empty() {
        Some("leave the second line empty".to_string())
    } else {
        None
    };
    (first, problem)
}

pub fn run(file: &Path) -> Result<bool, String> {
    let message = fs::read_to_string(file).map_err(|e| format!("{}: {e}", file.display()))?;
    let (first, Some(problem)) = verdict(&message) else {
        return Ok(true);
    };
    eprintln!("\n  Commit message rejected: {problem}\n");
    eprintln!("  Got:      {first}\n");
    eprintln!("  Format:   <type>(<scope>): <description>");
    eprintln!("  Types:    {}", TYPES.join(" "));
    eprintln!("  Examples: feat(instances): add bulk start action");
    eprintln!("            fix(ui): stop list flicker on refresh");
    eprintln!("            feat(config)!: rename PORT to KENOS_PORT\n");
    Ok(false)
}

#[cfg(test)]
mod tests {
    use super::verdict;

    fn fine(message: &str) -> bool {
        verdict(message).1.is_none()
    }

    fn problem(message: &str) -> String {
        verdict(message).1.unwrap_or_default()
    }

    #[test]
    fn messages_that_follow_the_convention() {
        assert!(fine("feat(instances): add bulk start action\n"));
        assert!(fine("fix: stop list flicker on refresh"));
        assert!(fine("feat(config)!: rename PORT to KENOS_PORT"));
        assert!(fine("refactor!: drop the old tools"));
        assert!(fine("chore(release): v1.4.0\n\nA body.\n"));
        assert!(fine(
            "build(nix): update flake inputs and crates\n\n    Updated input\n"
        ));
        assert!(fine(
            "# a comment of the editor\n\nci(check.yml): sign the ISO\n"
        ));
        assert!(fine("feat(ui/bar-2): a\n"));
    }

    #[test]
    fn messages_git_writes_itself() {
        assert!(fine("Merge branch 'main' into staging"));
        assert!(fine("Revert \"feat: add x\""));
        assert!(fine("fixup! feat: add x"));
        assert!(fine("squash! whatever."));
        assert!(fine("amend! x"));
    }

    #[test]
    fn a_type_a_scope_and_a_colon_are_needed() {
        let wanted = "it must start with a type";
        assert!(problem("add bulk start action").starts_with(wanted));
        assert!(problem("feature: add x").starts_with(wanted));
        assert!(problem("feat add x").starts_with(wanted));
        assert!(problem("feat:add x").starts_with(wanted));
        assert!(problem("feat(UI): add x").starts_with(wanted));
        assert!(problem("feat(): add x").starts_with(wanted));
        assert!(problem("feat(-ui): add x").starts_with(wanted));
        assert!(problem("feat(ui: add x").starts_with(wanted));
        assert!(problem("Feat: add x").starts_with(wanted));
        assert!(problem("").starts_with(wanted));
    }

    #[test]
    fn the_rest_of_the_first_line() {
        assert_eq!(problem("feat:  "), "the description is missing");
        assert_eq!(
            problem("feat: add x."),
            "no full stop at the end of the first line"
        );
        let long = format!("feat: {}", "x".repeat(67));
        assert_eq!(problem(&long), "the first line has 73 characters (max. 72)");
        assert!(fine(&format!("feat: {}", "x".repeat(66))));
        // Characters count, not bytes
        assert!(fine(&format!("feat: {}", "ü".repeat(66))));
    }

    #[test]
    fn the_second_line_stays_empty() {
        assert_eq!(
            problem("feat: add x\nand more"),
            "leave the second line empty"
        );
        assert!(fine("feat: add x\n   \nand more"));
        assert!(fine("feat: add x\n# comment\n\nbody"));
    }
}
