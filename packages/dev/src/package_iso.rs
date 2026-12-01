//! `dev package-iso ISO OUT_DIR`: the release files of an ISO.
//!
//! Writes to OUT_DIR:
//!   the ISO, or parts of it below 2 GiB (GitHub refuses larger release files)
//!   SHA256SUMS      the whole ISO and every part, for sha256sum -c
//!
//! PART_BYTES and SPLIT_ABOVE only exist to test the splitting with a small file.

use sha2::{Digest, Sha256};
use std::env;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::Path;

const PART_BYTES: u64 = 1900 * 1024 * 1024;
const SPLIT_ABOVE: u64 = 2_000_000_000;

fn hex(hash: Sha256) -> String {
    hash.finalize()
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

fn setting(name: &str, default: u64) -> u64 {
    env::var(name)
        .ok()
        .and_then(|value| value.parse().ok())
        .unwrap_or(default)
}

/// A file of the release as it is written: its name, its checksum so far and its size so far
struct Part {
    name: String,
    file: File,
    hash: Sha256,
    written: u64,
}

impl Part {
    fn create(out: &Path, name: String) -> io::Result<Part> {
        let file = File::create(out.join(&name))?;
        Ok(Part {
            name,
            file,
            hash: Sha256::new(),
            written: 0,
        })
    }

    /// Its line in SHA256SUMS
    fn line(self) -> String {
        format!("{}  {}", hex(self.hash), self.name)
    }
}

/// Copies `iso` into `out`, whole or in parts of `part_bytes`, and returns the lines of
/// SHA256SUMS: the whole ISO first, then every part. The whole ISO is listed even when only
/// its parts are written: after joining the parts, sha256sum -c checks the result.
fn package(iso: &Path, out: &Path, part_bytes: u64, split: bool) -> io::Result<Vec<String>> {
    let name = iso.file_name().unwrap_or_default().to_string_lossy();
    let limit = if split { part_bytes } else { u64::MAX };
    let mut source = File::open(iso)?;
    let mut whole = Sha256::new();
    let mut parts = Vec::new();
    let mut part: Option<Part> = None;
    let mut buffer = vec![0u8; 1 << 20];
    loop {
        let read = source.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        whole.update(&buffer[..read]);
        let mut chunk = &buffer[..read];
        while !chunk.is_empty() {
            // A part that is full gives way to the next one
            if let Some(full) = part.take_if(|part| part.written == limit) {
                parts.push(full.line());
            }
            let current = match part.take() {
                Some(open) => part.insert(open),
                None if split => {
                    let next = format!("{name}.part{:02}", parts.len());
                    part.insert(Part::create(out, next)?)
                }
                None => part.insert(Part::create(out, name.to_string())?),
            };
            let room = usize::try_from(limit - current.written).unwrap_or(usize::MAX);
            let (now, later) = chunk.split_at(chunk.len().min(room));
            current.file.write_all(now)?;
            current.hash.update(now);
            current.written += now.len() as u64;
            chunk = later;
        }
    }
    parts.extend(part.map(Part::line));
    let mut sums = vec![format!("{}  {name}", hex(whole))];
    if split {
        sums.extend(parts);
    } else if parts.is_empty() {
        File::create(out.join(&*name))?;
    }
    Ok(sums)
}

pub fn run(iso: &Path, out: &Path) -> Result<bool, String> {
    let size = fs::metadata(iso)
        .map_err(|e| format!("{}: {e}", iso.display()))?
        .len();
    fs::create_dir_all(out).map_err(|e| format!("{}: {e}", out.display()))?;
    let part_bytes = setting("PART_BYTES", PART_BYTES).max(1);
    let split = size > setting("SPLIT_ABOVE", SPLIT_ABOVE);
    let sums = package(iso, out, part_bytes, split).map_err(|e| e.to_string())?;
    let sums = sums.join("\n") + "\n";
    fs::write(out.join("SHA256SUMS"), &sums).map_err(|e| format!("SHA256SUMS: {e}"))?;

    let mut files: Vec<_> = fs::read_dir(out)
        .map_err(|e| e.to_string())?
        .flatten()
        .collect();
    files.sort_by_key(|entry| entry.file_name());
    for entry in files {
        let size = entry.metadata().map(|data| data.len()).unwrap_or_default();
        println!("{size:>12}  {}", entry.file_name().to_string_lossy());
    }
    print!("{sums}");
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::scratch::Scratch;

    const ABC: &str = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

    fn sum(bytes: &[u8]) -> String {
        hex(Sha256::new_with_prefix(bytes))
    }

    #[test]
    fn a_small_iso_stays_whole() {
        let dir = Scratch::new().unwrap();
        let iso = dir.path().join("strix.iso");
        fs::write(&iso, "abc").unwrap();
        let out = dir.path().join("out");
        fs::create_dir(&out).unwrap();
        let sums = package(&iso, &out, 2, false).unwrap();
        assert_eq!(sums, [format!("{ABC}  strix.iso")]);
        assert_eq!(fs::read(out.join("strix.iso")).unwrap(), b"abc");
    }

    #[test]
    fn a_large_iso_is_split_and_every_part_is_listed() {
        let dir = Scratch::new().unwrap();
        let iso = dir.path().join("strix.iso");
        let bytes: Vec<u8> = (0..2_500_000u32).map(|n| (n % 251) as u8).collect();
        fs::write(&iso, &bytes).unwrap();
        let out = dir.path().join("out");
        fs::create_dir(&out).unwrap();
        let sums = package(&iso, &out, 1_000_000, true).unwrap();
        assert_eq!(sums.len(), 4);
        assert_eq!(sums[0], format!("{}  strix.iso", sum(&bytes)));
        assert_eq!(
            sums[1],
            format!("{}  strix.iso.part00", sum(&bytes[..1_000_000]))
        );
        assert_eq!(
            sums[3],
            format!("{}  strix.iso.part02", sum(&bytes[2_000_000..]))
        );
        // Only the parts are written, and joined they are the ISO
        assert!(!out.join("strix.iso").exists());
        let mut joined = fs::read(out.join("strix.iso.part00")).unwrap();
        joined.extend(fs::read(out.join("strix.iso.part01")).unwrap());
        joined.extend(fs::read(out.join("strix.iso.part02")).unwrap());
        assert_eq!(joined, bytes);
    }

    #[test]
    fn a_part_that_ends_with_the_iso_leaves_no_empty_one() {
        let dir = Scratch::new().unwrap();
        let iso = dir.path().join("a.iso");
        fs::write(&iso, "abcabc").unwrap();
        let out = dir.path().join("out");
        fs::create_dir(&out).unwrap();
        let sums = package(&iso, &out, 3, true).unwrap();
        assert_eq!(
            sums[1..],
            [
                format!("{ABC}  a.iso.part00"),
                format!("{ABC}  a.iso.part01")
            ]
        );
    }
}
