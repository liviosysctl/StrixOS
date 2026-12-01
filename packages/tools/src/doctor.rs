//! `<id>-doctor [--report]`: looks the system over and says what is wrong, in words.
//!
//!   (nothing)  the checks, one line each: ok, look (worth a look) or fail
//!   --report   the checks and the logs of this start in one archive in the home folder, to
//!              send along with a question; it says what is in it
//!
//! Needs no root. Exit 1 when a check failed. A check that cannot be made (no systemd, no
//! network) must not end the others.

use crate::machine::Machine;
use crate::{Call, Outcome, checks, help, report, wrong_call};

const ARGUMENTS: &str = "[--report]";

pub fn run(call: &Call, args: &[String]) -> Outcome {
    let report = match args.first().map_or("", String::as_str) {
        "" => false,
        "--report" => true,
        "-h" | "--help" => return help(call, ARGUMENTS),
        _ => return wrong_call(call, ARGUMENTS),
    };
    let machine = Machine::from_env()?;
    if report {
        return report::write(&call.id, &machine);
    }
    let failed = checks::all(&mut std::io::stdout(), &call.id, &machine);
    println!();
    if failed == 0 {
        println!("Nothing failed.");
        Ok(0)
    } else {
        println!("{failed} failed.");
        Ok(1)
    }
}
