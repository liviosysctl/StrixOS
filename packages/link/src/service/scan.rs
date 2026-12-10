//! The text in a photo from the phone's camera, read by Tesseract in German and English. The
//! photo stays in memory ($XDG_RUNTIME_DIR) and is gone once it is read.

use std::path::Path;
use std::time::Duration;

use tokio::process::Command;

/// A photo that takes longer than this is no photo of a page.
const LIMIT: Duration = Duration::from_secs(60);

/// The text Tesseract finds in the picture at `path`: its lines as they stand, without the
/// empty ones at either end and with at most one empty line between paragraphs. Empty when it
/// finds nothing or cannot run.
pub async fn read(path: &Path) -> String {
    let run = Command::new("tesseract")
        .arg(path)
        .args(["-", "-l", "deu+eng"])
        .kill_on_drop(true)
        .output();
    let output = match tokio::time::timeout(LIMIT, run).await {
        Ok(Ok(output)) if output.status.success() => output,
        Ok(Ok(output)) => {
            eprintln!(
                "tesseract failed: {}",
                String::from_utf8_lossy(&output.stderr).trim()
            );
            return String::new();
        }
        Ok(Err(e)) => {
            eprintln!("cannot run tesseract: {e}");
            return String::new();
        }
        Err(_) => {
            eprintln!("tesseract took too long");
            return String::new();
        }
    };
    tidy(&String::from_utf8_lossy(&output.stdout))
}

/// Trailing spaces off every line, and runs of empty lines down to one.
fn tidy(text: &str) -> String {
    let mut lines: Vec<&str> = Vec::new();
    for line in text.lines().map(str::trim_end) {
        let empty = line.trim().is_empty();
        if empty && lines.last().is_none_or(|l| l.is_empty()) {
            continue;
        }
        lines.push(if empty { "" } else { line });
    }
    while lines.last().is_some_and(|l| l.is_empty()) {
        lines.pop();
    }
    lines.join("\n")
}

#[cfg(test)]
mod tests {
    use super::tidy;

    #[test]
    fn keeps_paragraphs_and_drops_the_rest() {
        let read = "\n\nDie Lösung  \nsteht im Heft.\n\n\n\nRückgabe Freitag\n\u{c}\n";
        assert_eq!(tidy(read), "Die Lösung\nsteht im Heft.\n\nRückgabe Freitag");
        assert_eq!(tidy("  \n\n"), "");
    }
}
