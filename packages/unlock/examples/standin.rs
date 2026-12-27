//! The verifier for a trial, beside the real one: `standin DIR` listens on
//! DIR/run/strix/unlock.sock, where a link started with `serve --trial PORT DIR` looks for it,
//! keeps its state under DIR/unlock, and takes whoever asks for root and for the user of a desktop
//! session. No PAM service knows it.

use std::os::unix::net::UnixListener;
use std::path::PathBuf;

use unlock::machine::{Machine, Real};
use unlock::state::Folder;
use unlock::verify::Verifier;

struct Trial;

impl Machine for Trial {
    fn up(&self) -> u64 {
        Real.up()
    }
    fn boot(&self) -> String {
        Real.boot()
    }
    fn now(&self) -> u64 {
        Real.now()
    }
    fn session(&self, _uid: u32) -> Option<String> {
        Some("trial".into())
    }
    fn is_root(&self, _uid: u32) -> bool {
        true
    }
}

fn main() {
    let dir = PathBuf::from(std::env::args().nth(1).expect("a folder"));
    let (state, run) = (dir.join("unlock"), dir.join("run/strix"));
    std::fs::create_dir_all(&state).unwrap();
    std::fs::create_dir_all(&run).unwrap();
    let socket = run.join("unlock.sock");
    let _ = std::fs::remove_file(&socket);
    let listener = UnixListener::bind(&socket).unwrap();
    unlock::serve::serve(&listener, Verifier::new(Trial, Folder::new(state))).unwrap();
}
