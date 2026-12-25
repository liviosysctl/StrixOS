//! The versions still installed, from the generations tool.

use crate::nixlog::plain;
use crate::run;
use serde_json::Value;

#[derive(Debug, Clone, PartialEq)]
pub struct Generation {
    pub number: u64,
    pub date: String,
    pub version: String,
    pub kernel: String,
    pub current: bool,
}

/// The versions still installed, newest first, as `nixos-rebuild list-generations --json`
/// prints them
pub fn parse_generations(json: &str) -> Vec<Generation> {
    let list: Value = serde_json::from_str(json).unwrap_or_default();
    let mut generations: Vec<Generation> = list
        .as_array()
        .map_or(&[][..], Vec::as_slice)
        .iter()
        .filter_map(|entry| {
            let text = |name: &str| entry[name].as_str().unwrap_or_default().to_string();
            Some(Generation {
                number: entry["generation"].as_u64()?,
                date: text("date"),
                version: text("nixosVersion"),
                kernel: text("kernelVersion"),
                current: entry["current"].as_bool().unwrap_or_default(),
            })
        })
        .collect();
    generations.sort_by_key(|generation| std::cmp::Reverse(generation.number));
    generations
}

pub fn generations(tool: &str) -> Vec<Generation> {
    parse_generations(&run::read(tool, &["list"]))
}

/// What a generation changed against the one before it, package by package
pub fn generation_details(tool: &str, number: u64) -> Vec<String> {
    let diff = run::read(tool, &["diff", &number.to_string()]);
    plain(&diff).lines().map(str::to_string).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_generations_come_newest_first() {
        let json = r#"[
            {"generation": 141, "date": "2026-11-30 09:10:00", "nixosVersion": "0.9.0", "kernelVersion": "6.18.1", "current": false},
            {"generation": 142, "date": "2026-12-04 12:40:11", "nixosVersion": "0.10.0", "kernelVersion": "6.18.2", "current": true}
        ]"#;
        let generations = parse_generations(json);
        assert_eq!(generations[0].number, 142);
        assert!(generations[0].current && !generations[1].current);
        assert!(parse_generations("not json").is_empty());
    }
}
