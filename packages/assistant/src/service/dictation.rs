//! Dictation: what the microphone hears becomes text on this computer. PipeWire records,
//! whisper.cpp recognises (default.nix says which model and why). The recording is only ever in
//! the memory of this service and gone with the answer; no file and no server sees it. Whoever
//! switched the microphone on holds it: when that connection ends, it is off.

use super::{Params, Res, Service};
use crate::run::fed;
use serde_json::json;
use std::{
    env,
    io::Read,
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex},
    thread::{self, JoinHandle},
    time::Duration,
};

/// What whisper.cpp hears best: 16 bits, one channel
const RATE: usize = 16_000;
/// Longer than anybody dictates in one go: a microphone that was forgotten hears no more
const LONGEST: usize = 10 * 60 * RATE * 2;
/// A word takes longer than this
const SHORTEST: usize = RATE * 2 / 3;
/// Quieter than this, all of it, is a room in which nobody spoke; the model would make words up
const SILENT: f64 = 60.0;
const PATIENCE: Duration = Duration::from_secs(180);
/// Names and words that are dictated here and that a small model spells as it likes. It takes them
/// for what was said before, and listens better in German with them
const WORDS: &str = "Strix, GLaDOS, Wheatley, Atlas, P-body, Backup, To-do, Pull Request, Branch, \
     Commit, Reverse Proxy, NixOS.";

struct Recording {
    client: u64,
    recorder: Child,
    heard: JoinHandle<Vec<u8>>,
}

#[derive(Default)]
pub struct Dictation {
    now: Mutex<Option<Recording>>,
}

pub fn handle(service: &Arc<Service>, p: &Params) -> Option<Res> {
    Some(match p.method.as_str() {
        "dictate_start" => service.dictation.start(p.client).map(|()| json!({})),
        "dictate_stop" => service.dictation.stop().and_then(|sound| {
            let text = recognise(&sound)?;
            Ok(json!({ "text": text }))
        }),
        _ => return None,
    })
}

impl Dictation {
    fn start(&self, client: u64) -> Result<(), String> {
        let mut now = self.now.lock().map_err(|_| "broken lock")?;
        if now.is_some() {
            return Err("the microphone is on already".into());
        }
        let mut recorder = Command::new("pw-record")
            .args(["--rate", "16000", "--channels", "1", "--format", "s16"])
            .args(["--media-role", "Communication", "--raw", "-"])
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .spawn()
            .map_err(|e| format!("pw-record: {e}"))?;
        let out = recorder.stdout.take().ok_or("no sound to read")?;
        let heard = thread::spawn(move || {
            let mut sound = vec![];
            let _ = out.take(LONGEST as u64).read_to_end(&mut sound);
            sound
        });
        *now = Some(Recording {
            client,
            recorder,
            heard,
        });
        Ok(())
    }

    fn stop(&self) -> Result<Vec<u8>, String> {
        let recording = self.now.lock().map_err(|_| "broken lock")?.take();
        Ok(recording.ok_or("the microphone is off")?.end())
    }

    /// The connection that switched it on is gone, and what was heard with it
    pub fn forget(&self, client: u64) {
        if let Ok(mut now) = self.now.lock()
            && let Some(recording) = now.take_if(|r| r.client == client)
        {
            recording.end();
        }
    }
}

impl Recording {
    fn end(mut self) -> Vec<u8> {
        let _ = self.recorder.kill();
        let _ = self.recorder.wait();
        self.heard.join().unwrap_or_default()
    }
}

/// Whether somebody spoke: the loudest tenth of a second counts
fn spoken(sound: &[u8]) -> bool {
    let (samples, _) = sound.as_chunks();
    let samples: Vec<f64> = samples
        .iter()
        .map(|b| f64::from(i16::from_le_bytes(*b)))
        .collect();
    let loudest = samples
        .chunks(RATE / 10)
        .map(|c| (c.iter().map(|s| s * s).sum::<f64>() / c.len() as f64).sqrt())
        .fold(0.0, f64::max);
    sound.len() >= SHORTEST && loudest > SILENT
}

/// The samples with the head of a WAV file before them
fn wav(sound: &[u8]) -> Vec<u8> {
    let size = sound.len() as u32;
    let rate = RATE as u32;
    let mut out = b"RIFF".to_vec();
    out.extend((36 + size).to_le_bytes());
    out.extend(b"WAVEfmt ");
    out.extend(16u32.to_le_bytes());
    // PCM, one channel
    out.extend([1, 0, 1, 0]);
    out.extend(rate.to_le_bytes());
    out.extend((rate * 2).to_le_bytes());
    // Two bytes a sample, 16 bits
    out.extend([2, 0, 16, 0]);
    out.extend(b"data");
    out.extend(size.to_le_bytes());
    out.extend(sound);
    out
}

fn recognise(sound: &[u8]) -> Result<String, String> {
    if !spoken(sound) {
        return Ok(String::new());
    }
    let model = env::var("ASSISTANT_SPEECH_MODEL")
        .map_err(|_| "dictation is not set up on this computer")?;
    let cores = thread::available_parallelism().map_or(4, |n| n.get());
    let mut cmd = Command::new("whisper-cli");
    // It reads the recording from here and, told to write a text file, writes that here as well
    cmd.args(["--model", &model, "--language", "auto"])
        .args(["--file", "-", "--output-txt"])
        .args(["--no-timestamps", "--no-prints", "--suppress-nst"])
        .args(["--prompt", WORDS])
        // Half of what there is: the other half of a laptop's are the same cores once more
        .args(["--threads", &(cores / 2).clamp(2, 8).to_string()])
        .stderr(Stdio::null());
    let (ok, said) = fed(&mut cmd, wav(sound), PATIENCE)?;
    if !ok {
        return Err("the recognition did not work".into());
    }
    Ok(String::from_utf8_lossy(&said)
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" "))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn silence_is_not_recognised() {
        let quiet = vec![0; RATE * 4];
        assert!(!spoken(&quiet));
        assert_eq!(recognise(&quiet).unwrap(), "");
        let mut word = quiet.clone();
        word[RATE..RATE + RATE / 2].copy_from_slice(&2000i16.to_le_bytes().repeat(RATE / 4));
        assert!(spoken(&word));
        assert!(!spoken(&word[RATE..RATE + 100]));
    }

    #[test]
    fn the_head_says_how_long_it_is() {
        let w = wav(&[1, 2, 3, 4]);
        assert_eq!(w.len(), 48);
        assert_eq!(&w[..4], b"RIFF");
        assert_eq!(w[40..44], 4u32.to_le_bytes());
        assert_eq!(w[4..8], 40u32.to_le_bytes());
    }

    /// With the real program and its model, on a sentence that comes with whisper.cpp: what it takes
    /// and where it writes may change with an update. The flake's check assistant-contract gives both.
    #[test]
    #[ignore = "needs whisper-cli, its model and ASSISTANT_SPEECH_SAMPLE"]
    fn a_spoken_sentence_is_written() {
        let sample = std::fs::read(env::var("ASSISTANT_SPEECH_SAMPLE").unwrap()).unwrap();
        let data = sample.windows(4).position(|w| w == b"data").unwrap();
        let said = recognise(&sample[data + 8..]).unwrap();
        assert!(said.contains("what you can do for your country"), "{said}");
    }

    #[test]
    fn nobody_ends_what_is_not_on() {
        let d = Dictation::default();
        assert_eq!(d.stop().unwrap_err(), "the microphone is off");
        d.forget(3);
    }
}
