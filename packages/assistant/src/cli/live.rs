//! An answer in the terminal while it is written: the steps of who writes, then the words. What is
//! on the screen already is only written again from the first line that changed, so nothing
//! flickers and it can be read from the start. Where nobody looks (a pipe, a file) the plain text
//! goes out as it comes.

use super::{bold, dim};
use crate::render::{self, Screen};
use serde_json::Value;
use std::io::{self, IsTerminal, Write};

pub struct Live {
    /// None where nobody looks
    screen: Option<Screen>,
    /// The lines of this answer that stand on the screen
    shown: Vec<String>,
    /// What went out of the plain text
    said: String,
}

impl Live {
    pub fn new() -> Self {
        let screen = io::stdout().is_terminal().then(Screen::now);
        let mut live = Self {
            screen,
            shown: vec![],
            said: String::new(),
        };
        live.draw(vec![dim("…")]);
        live
    }

    /// The message as it is now. `name` stands above it when more than one speaks
    pub fn show(&mut self, m: &Value, name: Option<&str>) {
        let text = m["text"].as_str().unwrap_or("");
        let Some(screen) = &self.screen else {
            let new = text.strip_prefix(self.said.as_str()).unwrap_or(text);
            print!("{new}");
            io::stdout().flush().ok();
            self.said = text.into();
            return;
        };
        let mut lines: Vec<String> = name.map(bold).into_iter().collect();
        for s in m["steps"].as_array().into_iter().flatten() {
            let runs = if s["ok"].is_null() { " …" } else { "" };
            lines.push(dim(&format!("{}{runs}", s["text"].as_str().unwrap_or(""))));
        }
        if !text.is_empty() {
            let text = render::markdown(text, screen.width);
            lines.extend(text.lines().map(str::to_string));
        }
        match m["state"].as_str() {
            Some("failed") => {
                let why = m["error"].as_str().unwrap_or("");
                lines.push(bold(&format!("Es hat nicht geklappt. {why}")));
            }
            Some("stopped") => lines.push(dim("Angehalten.")),
            _ => {}
        }
        for f in m["files"].as_array().into_iter().flatten() {
            lines.push(dim(&format!("Datei: {}", f["name"].as_str().unwrap_or(""))));
        }
        for s in m["sources"].as_array().into_iter().flatten() {
            lines.push(dim(&format!("Quelle: {}", s["url"].as_str().unwrap_or(""))));
        }
        if lines.len() == usize::from(name.is_some()) {
            lines.push(dim("…"));
        }
        self.draw(lines);
    }

    fn draw(&mut self, lines: Vec<String>) {
        let Some(screen) = &self.screen else { return };
        print!("{}", redraw(&self.shown, &lines, screen.height));
        io::stdout().flush().ok();
        self.shown = lines;
    }

    /// Nothing more comes: only the sign that something was waited for goes
    pub fn clear(mut self) {
        self.draw(vec![]);
    }

    /// The answer is whole: what comes next stands below it
    pub fn done(self) {
        let ends = self.said.is_empty() || self.said.ends_with('\n');
        if self.screen.is_none() && !ends {
            println!();
        }
    }
}

/// What to send to a terminal on which `old` stands, so that `new` stands there. The cursor is
/// always at the start of the line below. Lines that left the screen at the top stay as they are.
fn redraw(old: &[String], new: &[String], height: usize) -> String {
    let same = old.iter().zip(new).take_while(|(a, b)| a == b).count();
    let reach = old.len().saturating_sub(height.saturating_sub(1));
    let from = same.max(reach);
    let up = old.len() - from.min(old.len());
    let mut out = String::new();
    if up > 0 {
        out.push_str(&format!("\x1b[{up}A\x1b[J"));
    }
    for line in new.iter().skip(from) {
        out.push_str(line);
        out.push('\n');
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn lines(of: &[&str]) -> Vec<String> {
        of.iter().map(|l| (*l).to_string()).collect()
    }

    #[test]
    fn only_what_changed_is_written_again() {
        let old = lines(&["a", "b", "c"]);
        assert_eq!(
            redraw(&old, &lines(&["a", "b", "c d"]), 20),
            "\x1b[1A\x1b[Jc d\n"
        );
        assert_eq!(redraw(&old, &lines(&["a", "b", "c", "d"]), 20), "d\n");
        assert_eq!(redraw(&[], &lines(&["a"]), 20), "a\n");
        // Two lines are in reach on a screen of three
        assert_eq!(
            redraw(&old, &lines(&["x", "y", "z"]), 3),
            "\x1b[2A\x1b[Jy\nz\n"
        );
    }
}
