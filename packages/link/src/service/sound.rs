//! The phone as a microphone of the desktop: a source "Phone microphone" in PipeWire for as
//! long as the phone sends sound. Any program that records can choose it, and it is the default
//! while it is there, unless the owner chose another source for good.
//!
//! The source is a null sink of the class Audio/Source/Virtual, held by a `pw-cli` that lives
//! as long as it should; `pw-cat` plays what the phone sends into it. The session manager links
//! a playback stream to sinks only, so the two are linked by hand with `pw-link`.

use std::process::Stdio;
use std::time::{Duration, Instant};

use link::Sound;
use tokio::io::AsyncWriteExt;
use tokio::process::{Child, ChildStdin, Command};

use crate::paths;

/// How long the source and the player may take to show their ports.
const READY: Duration = Duration::from_secs(4);

pub struct Microphone {
    /// pw-cli and its input: the source goes when either does
    _holder: Child,
    _keep: ChildStdin,
    feed: Child,
}

impl Microphone {
    /// Sets up the source and the player for sound as the phone describes it.
    pub async fn open(sound: Sound) -> Result<Self, String> {
        let positions: &[&str] = match sound.channels {
            1 => &["MONO"],
            2 => &["FL", "FR"],
            n => return Err(format!("{n} channels are not supported")),
        };
        if !(8_000..=96_000).contains(&sound.rate) {
            return Err(format!("a rate of {} is not supported", sound.rate));
        }
        let source = format!("{}-phone-mic", paths::id());
        let player = format!("{}-phone-feed", paths::id());

        let mut holder = Command::new("pw-cli")
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|e| format!("cannot run pw-cli: {e}"))?;
        let mut keep = holder.stdin.take().ok_or("pw-cli has no input")?;
        let create = format!(
            "create-node adapter {{ factory.name = support.null-audio-sink node.name = {source} \
             node.description = \"Phone microphone\" media.class = Audio/Source/Virtual \
             audio.position = [ {} ] audio.rate = {} priority.session = 2100 }}\n",
            positions.join(" "),
            sound.rate,
        );
        keep.write_all(create.as_bytes())
            .await
            .map_err(|e| format!("cannot talk to pw-cli: {e}"))?;
        let inputs: Vec<String> = positions
            .iter()
            .map(|p| format!("{source}:input_{p}"))
            .collect();
        wait_for("-i", &inputs).await?;

        let properties = format!(
            "{{ node.name = {player}, node.description = \"Phone\", node.autoconnect = false }}"
        );
        let feed = Command::new("pw-cat")
            .args([
                "--playback",
                "--raw",
                "--format",
                "s16",
                "--latency",
                "20ms",
            ])
            .args(["--rate", &sound.rate.to_string()])
            .args(["--channels", &sound.channels.to_string()])
            .args(["-P", &properties, "-"])
            .stdin(Stdio::piped())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|e| format!("cannot run pw-cat: {e}"))?;
        let outputs: Vec<String> = positions
            .iter()
            .map(|p| format!("{player}:output_{p}"))
            .collect();
        wait_for("-o", &outputs).await?;
        for (output, input) in outputs.iter().zip(&inputs) {
            let linked = Command::new("pw-link")
                .args([output, input])
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .status()
                .await
                .is_ok_and(|s| s.success());
            if !linked {
                return Err(format!("cannot link {output} to {input}"));
            }
        }
        Ok(Self {
            _holder: holder,
            _keep: keep,
            feed,
        })
    }

    /// Plays samples into the source.
    pub async fn play(&mut self, samples: &[u8]) -> std::io::Result<()> {
        let input = self
            .feed
            .stdin
            .as_mut()
            .ok_or_else(|| std::io::Error::other("pw-cat has no input"))?;
        input.write_all(samples).await
    }
}

/// Waits until `pw-link` lists all `ports` among the inputs (-i) or outputs (-o).
async fn wait_for(which: &str, ports: &[String]) -> Result<(), String> {
    let start = Instant::now();
    loop {
        let listed = Command::new("pw-link")
            .arg(which)
            .stderr(Stdio::null())
            .output()
            .await
            .map_err(|e| format!("cannot run pw-link: {e}"))?;
        let text = String::from_utf8_lossy(&listed.stdout);
        if ports.iter().all(|p| text.lines().any(|l| l.trim() == p)) {
            return Ok(());
        }
        if start.elapsed() > READY {
            return Err(format!("{} did not appear in PipeWire", ports.join(", ")));
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
}
