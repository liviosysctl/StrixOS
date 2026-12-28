//! The order of names as a person reads them: without regard to capitals and accents, and with a number in them counted as
//! one, so that "Picture 2" stands before "Picture 10". The window keeps the order it is told.

use serde_json::Value;

/// A name in its parts: digits and what lies between them
fn parts(name: &str) -> Vec<(bool, String)> {
    let mut out: Vec<(bool, String)> = Vec::new();
    for letter in name.chars().flat_map(char::to_lowercase).map(plain) {
        let digit = letter.is_ascii_digit();
        match out.last_mut().filter(|part| part.0 == digit) {
            Some(part) => part.1.push(letter),
            None => out.push((digit, letter.into())),
        }
    }
    // Zeros in front say nothing about how large a number is
    for part in out.iter_mut().filter(|part| part.0) {
        part.1 = part.1.trim_start_matches('0').to_owned();
    }
    out
}

/// The letter without its accent, for those one meets here
fn plain(letter: char) -> char {
    match letter {
        'à' | 'á' | 'â' | 'ã' | 'ä' | 'å' => 'a',
        'ç' => 'c',
        'è' | 'é' | 'ê' | 'ë' => 'e',
        'ì' | 'í' | 'î' | 'ï' => 'i',
        'ñ' => 'n',
        'ò' | 'ó' | 'ô' | 'õ' | 'ö' | 'ø' => 'o',
        'ù' | 'ú' | 'û' | 'ü' => 'u',
        _ => letter,
    }
}

/// Digits before letters; a longer number is a larger one
type Key = (Vec<(bool, usize, String)>, String);

fn key(name: &str) -> Key {
    let weighed = parts(name)
        .into_iter()
        .map(|(digit, text)| (!digit, if digit { text.len() } else { 0 }, text));
    // Names that differ only in capitals still have an order of their own
    (weighed.collect(), name.to_owned())
}

pub fn by_name(entries: &mut [Value]) {
    entries.sort_by_cached_key(|e| key(e["name"].as_str().unwrap_or_default()));
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn names_stand_as_one_reads_them() {
        let names = [
            "2.txt",
            "10.txt",
            "Apfel",
            "äpfel 2",
            "Äpfel 10",
            "bild",
            "Bild 007",
            "Bild 8",
            "Bild 8 b",
            "Übung",
            "Zebra",
        ];
        let mut mixed: Vec<Value> = names.iter().rev().map(|n| json!({ "name": n })).collect();
        by_name(&mut mixed);
        assert_eq!(
            mixed
                .iter()
                .map(|e| e["name"].as_str().unwrap())
                .collect::<Vec<_>>(),
            names
        );
    }
}
