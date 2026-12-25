//! A table in the terminal: its columns as wide as they need to be, and narrower ones with wrapped
//! cells when they do not fit beside each other.

use super::{DIM, RESET, Style, visible, wrap};

/// Between two columns
const GAP: usize = 2;
/// A column is not made narrower than this
const NARROWEST: usize = 6;

fn cells(row: &str) -> Vec<&str> {
    let row = row.trim().trim_start_matches('|').trim_end_matches('|');
    row.split('|').map(str::trim).collect()
}

/// The line between the head and the rest
fn is_rule(cells: &[&str]) -> bool {
    let rule = |c: &&str| c.contains('-') && c.chars().all(|c| "-: ".contains(c));
    cells.iter().all(rule)
}

/// The lines of a cell in a column of this width
fn cell(text: &str, bold: bool, width: usize) -> Vec<String> {
    let mut out = String::new();
    let style = Style {
        bold,
        ..Style::default()
    };
    wrap(text, style, "", "", width, &mut out);
    out.lines().map(str::to_string).collect()
}

fn widths(rows: &[Vec<&str>], columns: usize, room: usize) -> Vec<usize> {
    let widest = |c: usize| {
        let of_column = rows.iter().filter_map(|r| r.get(c));
        let wide = |t: &&str| cell(t, false, usize::MAX).first().map_or(0, |l| visible(l));
        of_column.map(wide).max().unwrap_or(0)
    };
    let mut widths: Vec<usize> = (0..columns).map(widest).collect();
    let room = room.saturating_sub(GAP * columns.saturating_sub(1));
    while widths.iter().sum::<usize>() > room {
        match widths.iter_mut().max() {
            Some(w) if *w > NARROWEST => *w -= 1,
            _ => break,
        }
    }
    widths
}

pub fn lay(rows: &[&str], width: usize, out: &mut String) {
    let rows: Vec<Vec<&str>> = rows.iter().map(|r| cells(r)).collect();
    let has_head = rows.get(1).is_some_and(|r| is_rule(r));
    let rows: Vec<Vec<&str>> = rows.into_iter().filter(|r| !is_rule(r)).collect();
    let columns = rows.iter().map(Vec::len).max().unwrap_or(0);
    let widths = widths(&rows, columns, width);
    for (i, row) in rows.iter().enumerate() {
        let head = i == 0 && has_head;
        let laid: Vec<Vec<String>> = row
            .iter()
            .zip(&widths)
            .map(|(text, w)| cell(text, head, *w))
            .collect();
        let high = laid.iter().map(Vec::len).max().unwrap_or(0);
        for l in 0..high {
            let mut line = String::new();
            for (c, w) in laid.iter().zip(&widths) {
                let text = c.get(l).map_or("", String::as_str);
                let pad = (w + GAP).saturating_sub(visible(text));
                line.push_str(text);
                line.push_str(&" ".repeat(pad));
            }
            out.push_str(line.trim_end());
            out.push('\n');
        }
        if head {
            let long = widths.iter().sum::<usize>() + GAP * columns.saturating_sub(1);
            out.push_str(&format!("{DIM}{}{RESET}\n", "─".repeat(long)));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::super::{markdown, tests::plain};

    #[test]
    fn columns_stand_below_each_other() {
        let md = "| What | Size |\n|---|---|\n| **Containers** | 412 GB |\n| Free | 181 GB |\n\nAnd so on.";
        assert_eq!(
            plain(&markdown(md, 80)),
            "What        Size\n──────────────────\nContainers  412 GB\nFree        181 GB\n\nAnd so on."
        );
    }

    #[test]
    fn a_wide_one_wraps_its_cells() {
        let md = format!("| A | B |\n|---|---|\n| x | {} |", "word ".repeat(20));
        let laid = plain(&markdown(&md, 40));
        assert!(laid.lines().all(|l| l.chars().count() <= 40), "{laid}");
        assert!(laid.lines().count() > 3);
        // Half a table, as it is while it is being written
        assert_eq!(plain(&markdown("| A | B |\n|--", 40)), "A  B\n────");
    }
}
