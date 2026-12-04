//! Saving a file that arrives: under a name that overwrites nothing ("photo.jpg", then
//! "photo (2).jpg"), written to a hidden part file first and renamed once complete.

use std::path::{Path, PathBuf};

use tokio::io::AsyncWriteExt;

use crate::{FileHeader, IncomingFile};

pub fn free_name(dir: &Path, name: &str) -> PathBuf {
    let candidate = dir.join(name);
    if !candidate.exists() {
        return candidate;
    }
    let (stem, ext) = match name.rsplit_once('.') {
        Some((stem, ext)) if !stem.is_empty() => (stem, format!(".{ext}")),
        _ => (name, String::new()),
    };
    (2..)
        .map(|n| dir.join(format!("{stem} ({n}){ext}")))
        .find(|p| !p.exists())
        .expect("some number is free")
}

/// Saves the file in `dir`; written to a hidden part file first, renamed when complete.
pub async fn save(
    file: IncomingFile,
    dir: &Path,
    progress: impl FnMut(u64),
) -> crate::Result<(FileHeader, PathBuf)> {
    tokio::fs::create_dir_all(dir).await?;
    let name = file.header.safe_name();
    let part = dir.join(format!(".{name}.part"));
    let mut out = tokio::fs::File::create(&part).await?;
    let header = match file.save(&mut out, progress).await {
        Ok(header) => header,
        Err(e) => {
            drop(out);
            let _ = tokio::fs::remove_file(&part).await;
            return Err(e);
        }
    };
    out.flush().await?;
    drop(out);
    let target = free_name(dir, &name);
    tokio::fs::rename(&part, &target).await?;
    Ok((header, target))
}

#[cfg(test)]
mod tests {
    use super::free_name;

    #[test]
    fn numbers_a_taken_name() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("photo.jpg"), b"x").unwrap();
        std::fs::write(dir.path().join("photo (2).jpg"), b"x").unwrap();
        assert_eq!(
            free_name(dir.path(), "photo.jpg"),
            dir.path().join("photo (3).jpg")
        );
        assert_eq!(free_name(dir.path(), "notes"), dir.path().join("notes"));
    }
}
