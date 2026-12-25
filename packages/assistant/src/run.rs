//! Programs of the desktop that are run for an answer: one that hangs must not keep somebody
//! waiting for ever.

use std::{
    io::{Read, Write},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

/// Runs a program to its end and gives what it wrote; one that takes longer than `limit` is ended
pub fn within(cmd: &mut Command, limit: Duration) -> Result<(bool, Vec<u8>), String> {
    fed(cmd, None, limit)
}

/// The same, with something for it to read
pub fn fed(
    cmd: &mut Command,
    input: Option<Vec<u8>>,
    limit: Duration,
) -> Result<(bool, Vec<u8>), String> {
    let name = cmd.get_program().to_string_lossy().into_owned();
    let stdin = if input.is_some() {
        Stdio::piped()
    } else {
        Stdio::null()
    };
    let mut child = cmd
        .stdin(stdin)
        .stdout(Stdio::piped())
        .spawn()
        .map_err(|e| format!("{name}: {e}"))?;
    // Written and read beside the waiting: more than a pipe holds would stop the program
    if let (Some(bytes), Some(mut to)) = (input, child.stdin.take()) {
        thread::spawn(move || to.write_all(&bytes));
    }
    let mut out = child.stdout.take().ok_or("no output to read")?;
    let reader = thread::spawn(move || {
        let mut said = vec![];
        let _ = out.read_to_end(&mut said);
        said
    });
    let until = Instant::now() + limit;
    loop {
        match child.try_wait() {
            Ok(Some(status)) => {
                let said = reader.join().unwrap_or_default();
                return Ok((status.success(), said));
            }
            Ok(None) if Instant::now() < until => thread::sleep(Duration::from_millis(5)),
            Ok(None) => {
                let _ = child.kill();
                let _ = child.wait();
                return Err(format!("{name} did not answer"));
            }
            Err(e) => return Err(format!("{name}: {e}")),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_program_that_hangs_is_ended() {
        let since = Instant::now();
        let hung = within(Command::new("sleep").arg("30"), Duration::from_millis(100));
        assert_eq!(hung.unwrap_err(), "sleep did not answer");
        assert!(since.elapsed() < Duration::from_secs(5));
        assert!(within(&mut Command::new("no-such-program"), Duration::from_secs(5)).is_err());
    }

    #[test]
    fn more_than_a_pipe_holds_comes_through() {
        let much = vec![7; 300_000];
        let (ok, said) = fed(
            &mut Command::new("cat"),
            Some(much.clone()),
            Duration::from_secs(5),
        )
        .unwrap();
        assert!(ok && said == much);
    }
}
