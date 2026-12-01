//! A folder for the files of one run, removed when the run is over.

use std::ffi::{CString, OsString};
use std::io;
use std::os::unix::ffi::{OsStrExt, OsStringExt};
use std::path::{Path, PathBuf};

pub struct Scratch(PathBuf);

impl Scratch {
    pub fn new() -> io::Result<Scratch> {
        let template = std::env::temp_dir().join("tools.XXXXXX");
        let mut name = CString::new(template.as_os_str().as_bytes())?.into_bytes_with_nul();
        // SAFETY: `name` is a writable buffer that ends in NUL and outlives the call
        if unsafe { libc::mkdtemp(name.as_mut_ptr().cast()) }.is_null() {
            return Err(io::Error::last_os_error());
        }
        name.pop();
        Ok(Scratch(PathBuf::from(OsString::from_vec(name))))
    }

    pub fn path(&self) -> &Path {
        &self.0
    }
}

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}
