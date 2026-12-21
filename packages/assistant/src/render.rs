//! GLaDOS's answers in the terminal: her Markdown made readable. Words wrap at the edge of the
//! terminal (at most 100 columns), list items hang under their bullet, `**bold**` is bold and
//! `code` coloured; headings are bold, quotes and code blocks dimmed. Not a terminal: the text
//! as it came.

use std::io::{self, IsTerminal};

const BOLD: &str = "\x1b[1m";
const DIM: &str = "\x1b[2m";
const ITALIC: &str = "\x1b[3m";
const CODE: &str = "\x1b[36m";
const RESET: &str = "\x1b[0m";

#[derive(Clone, Copy, Default, PartialEq)]
struct Style {
    bold: bool,
    italic: bool,
    code: bool,
}

impl Style {
    fn ansi(self) -> String {
        let mut s = String::new();
        if self.bold {
            s.push_str(BOLD);
        }
        if self.italic {
            s.push_str(ITALIC);
        }
        if self.code {
            s.push_str(CODE);
        }
        s
    }
}

/// The width to wrap at
fn width() -> usize {
    let cols = std::env::var("COLUMNS")
        .ok()
        .and_then(|c| c.parse().ok())
        .or_else(|| {
            let tty = std::fs::File::open("/dev/tty").ok()?;
            let out = std::process::Command::new("stty")
                .arg("size")
                .stdin(tty)
                .output()
                .ok()?;
            String::from_utf8(out.stdout)
                .ok()?
                .split_whitespace()
                .nth(1)?
                .parse()
                .ok()
        });
    cols.unwrap_or(80).clamp(40, 100)
}

/// Words with their style; a space between words is implied
fn words(text: &str, base: Style) -> Vec<(String, Style)> {
    let mut out: Vec<(String, Style)> = vec![];
    let mut style = base;
    let mut word = String::new();
    let mut glued = false;
    let chars: Vec<char> = text.chars().collect();
    let mut i = 0;
    let push =
        |word: &mut String, style: Style, glued: &mut bool, out: &mut Vec<(String, Style)>| {
            if word.is_empty() {
                return;
            }
            if *glued && let Some(last) = out.last_mut() {
                // A style change inside a word (e.g. **Paperless**:) keeps it one word
                last.0.push_str(&format!("{RESET}{}{}", style.ansi(), word));
            } else {
                out.push((format!("{}{}", style.ansi(), word), style));
            }
            word.clear();
            *glued = true;
        };
    while i < chars.len() {
        let c = chars[i];
        if c == '`' {
            push(&mut word, style, &mut glued, &mut out);
            style.code = !style.code;
            i += 1;
        } else if !style.code && c == '*' && chars.get(i + 1) == Some(&'*') {
            push(&mut word, style, &mut glued, &mut out);
            style.bold = !style.bold;
            i += 2;
        } else if !style.code
            && c == '*'
            && (style.italic || chars.get(i + 1).is_some_and(|n| !n.is_whitespace()))
        {
            push(&mut word, style, &mut glued, &mut out);
            style.italic = !style.italic;
            i += 1;
        } else if c.is_whitespace() {
            push(&mut word, style, &mut glued, &mut out);
            glued = false;
            i += 1;
        } else {
            word.push(c);
            i += 1;
        }
    }
    push(&mut word, style, &mut glued, &mut out);
    out
}

/// The visible length of a word with escape codes in it
fn visible(s: &str) -> usize {
    let mut n = 0;
    let mut esc = false;
    for c in s.chars() {
        match (esc, c) {
            (false, '\x1b') => esc = true,
            (true, 'm') => esc = false,
            (true, _) => {}
            (false, _) => n += 1,
        }
    }
    n
}

/// One paragraph, wrapped: the first line after `first`, the others after `rest`
fn wrap(text: &str, base: Style, first: &str, rest: &str, width: usize, out: &mut String) {
    let mut line = String::from(first);
    let mut len = visible(first);
    let mut empty = true;
    for (w, _) in words(text, base) {
        let wl = visible(&w);
        if !empty && len + 1 + wl > width {
            out.push_str(line.trim_end());
            out.push_str(RESET);
            out.push('\n');
            line = String::from(rest);
            len = visible(rest);
            empty = true;
        }
        if !empty {
            line.push(' ');
            len += 1;
        }
        line.push_str(&w);
        line.push_str(RESET);
        len += wl;
        empty = false;
    }
    out.push_str(line.trim_end());
    out.push_str(RESET);
    out.push('\n');
}

/// A list marker at the start of a line: (indent, marker as shown, the rest)
fn item(line: &str) -> Option<(usize, String, &str)> {
    let indent = line.len() - line.trim_start().len();
    let t = line.trim_start();
    for b in ["- ", "* ", "+ "] {
        if let Some(rest) = t.strip_prefix(b) {
            return Some((indent, "•".into(), rest));
        }
    }
    let digits: String = t.chars().take_while(|c| c.is_ascii_digit()).collect();
    if !digits.is_empty()
        && let Some(rest) = t[digits.len()..].strip_prefix(". ")
    {
        return Some((indent, format!("{digits}."), rest));
    }
    None
}

pub fn markdown(text: &str) -> String {
    if !io::stdout().is_terminal() {
        return text.to_string();
    }
    format(text, width())
}

fn format(text: &str, width: usize) -> String {
    let mut out = String::new();
    let mut fence = false;
    for line in text.lines() {
        let t = line.trim_start();
        if t.starts_with("```") {
            fence = !fence;
            continue;
        }
        if fence {
            out.push_str(&format!("  {DIM}{line}{RESET}\n"));
        } else if t.is_empty() {
            out.push('\n');
        } else if let Some(h) = t.strip_prefix('#') {
            let h = h.trim_start_matches('#').trim();
            wrap(
                h,
                Style {
                    bold: true,
                    ..Default::default()
                },
                "",
                "",
                width,
                &mut out,
            );
        } else if let Some(q) = t.strip_prefix('>') {
            wrap(
                q.trim(),
                Style::default(),
                &format!("{DIM}│{RESET} "),
                &format!("{DIM}│{RESET} "),
                width,
                &mut out,
            );
        } else if matches!(t, "---" | "***" | "___") {
            out.push_str(&format!("{DIM}{}{RESET}\n", "─".repeat(width.min(40))));
        } else if let Some((indent, marker, rest)) = item(line) {
            let pad = " ".repeat(2 + indent.min(8));
            let first = format!("{pad}{DIM}{marker}{RESET} ");
            let hang = " ".repeat(pad.len() + marker.chars().count() + 1);
            wrap(rest, Style::default(), &first, &hang, width, &mut out);
        } else {
            wrap(t, Style::default(), "", "", width, &mut out);
        }
    }
    while out.ends_with("\n\n") {
        out.pop();
    }
    out.trim_end_matches('\n').to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn plain(s: &str) -> String {
        let mut out = String::new();
        let mut esc = false;
        for c in s.chars() {
            match (esc, c) {
                (false, '\x1b') => esc = true,
                (true, 'm') => esc = false,
                (true, _) => {}
                (false, c) => out.push(c),
            }
        }
        out
    }

    #[test]
    fn lists_hang_and_markers_go() {
        let md = "Heute gibt es **einen** Eintrag:\n\n- **ApertureMEMORY für mich:** das Backend liest und schreibt das Journal über `memory_write`, und noch mehr Text.";
        let p = plain(&format(md, 40));
        assert!(!p.contains("**") && !p.contains('`'));
        let lines: Vec<&str> = p.lines().collect();
        assert_eq!(lines[0], "Heute gibt es einen Eintrag:");
        assert!(lines[2].starts_with("  • ApertureMEMORY"));
        assert!(lines[3].starts_with("    ") && !lines[3].starts_with("     "));
        assert!(lines.iter().all(|l| l.chars().count() <= 40));
    }

    #[test]
    fn bold_inside_a_word_stays_one_word() {
        let p = plain(&format("**Paperless**: ok", 80));
        assert_eq!(p, "Paperless: ok");
    }
}
