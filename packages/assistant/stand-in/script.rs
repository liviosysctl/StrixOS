//! What the staff of the stand-in answer. A word in the question picks what happens, so that every
//! state can be brought about by hand; without one, each says something of its own.

use crate::{desk, hands::Hands};
use serde_json::{Value, json};

#[derive(Default)]
pub struct Script {
    /// What it does before it writes, and how many milliseconds each takes
    pub steps: Vec<(&'static str, u64)>,
    pub text: String,
    pub sources: Value,
    /// A file it writes: name, type, text
    pub file: Option<(&'static str, &'static str, &'static str)>,
    pub asks: Option<Value>,
    /// What it does on the desktop after these words; what it says then depends on that
    pub hands: Option<Hands>,
    pub fails: bool,
}

impl Script {
    pub fn saying(text: &str) -> Self {
        say(&[], text)
    }
}

/// How a member goes on that paused before the stand-in was started
pub fn left(_who: &str) -> Script {
    say(
        &[("Counted what it takes", 1200)],
        "a name in the certificate. I would keep it for a week and then say whether it earned its place.",
    )
}

fn say(steps: &[(&'static str, u64)], text: &str) -> Script {
    Script {
        steps: steps.to_vec(),
        text: text.into(),
        sources: json!([]),
        ..Script::default()
    }
}

/// The words that bring something about, in this order; `desktop` says whether Livio's is on offer
pub fn answer(who: &str, question: &str, desktop: bool) -> Script {
    let q = question.to_lowercase();
    let has = |words: &[&str]| words.iter().any(|w| q.contains(w));
    if has(&["fail"]) {
        return Script {
            fails: true,
            ..say(&[("Asked the model", 900)], "It began well, and")
        };
    }
    if has(&["delete"]) {
        return Script {
            asks: Some(
                json!({ "title": "Delete 6 snapshots of DEG-DOC-01", "text": "They are older than 90 days. The newest twelve stay.", "verb": "Delete them", "client": false, "calls": [] }),
            ),
            ..say(
                &[("Read the snapshots of DEG-DOC-01", 1200)],
                "Six of them are older than 90 days. Nobody went back to one.",
            )
        };
    }
    if has(&["click", "desktop", "write much", "look"]) && !desktop {
        return Script::saying("I cannot see your desktop from where you write.");
    }
    if has(&["click", "desktop", "write much"]) {
        return Script {
            asks: Some(desk::task(who, question)),
            ..Script::saying("That takes a few clicks. I would do it myself.")
        };
    }
    if has(&["look"]) {
        return Script {
            hands: Some(Hands::Look),
            ..Script::saying("One moment.")
        };
    }
    if has(&["file", "write"]) {
        return Script {
            file: Some((
                "holiday-plan.md",
                "text/markdown",
                "# The days until New Year\n\n| Day | What |\n|---|---|\n| Saturday | The restore of DEG-DB-01 |\n| Monday | The two bills |\n| Wednesday | Nothing |\n",
            )),
            ..say(
                &[("Read the calendar", 700), ("Wrote holiday-plan.md", 2400)],
                "It is one table. Wednesday stays empty, and that is on purpose.",
            )
        };
    }
    if has(&["search", "web"]) {
        return Script {
            sources: json!([{ "title": "restic: Preparing a new repository", "url": "https://restic.readthedocs.io/en/stable/030_preparing_a_new_repo.html" }, { "title": "Hyprland Wiki", "url": "https://wiki.hypr.land" }]),
            ..say(
                &[("Searched the web", 1500), ("Read two pages", 2600)],
                "Both say the same: the repository is encrypted from the start, and without the password nothing in it can be read again. Keep it in two places.",
            )
        };
    }
    if has(&["code"]) {
        return say(
            &[("Read the repository", 800)],
            "It is a loop that waits longer each time:\n\n```rust\nlet mut pause = Duration::from_secs(1);\nwhile let Err(e) = connect() {\n    eprintln!(\"{e}\");\n    thread::sleep(pause);\n    pause = (pause * 2).min(Duration::from_secs(60));\n}\n```\n\nAfter a minute it stays there. `pause` starts again at one second once it stood.",
        );
    }
    if has(&["slow"]) {
        return say(
            &[
                ("Read the logs of the last week", 6000),
                ("Counted what is in them", 6000),
                ("Read them once more", 6000),
            ],
            "Nothing in them is new.",
        );
    }
    if has(&["long"]) {
        return say(&[("Read everything there is", 900)], &LONG.repeat(3));
    }
    own(who)
}

fn own(who: &str) -> Script {
    match who {
        "wheatley" => say(
            &[("Had a look", 900)],
            "Right. Okay. I have had a look, and it is, how do I put this, mostly fine. There is one bit that is less fine, and that bit I would do first.\n\nShall I? I am ready. I was ready before you asked.",
        ),
        "anxiety" => say(
            &[("Checked the dates", 1100), ("Checked them again", 700)],
            "There is time until **Monday**. That is less than it sounds.\n\n- The bill of the electricity is due on the 29th\n- The certificate of DEG-PRX-01 runs until the 14th of January\n\nI would do both today.",
        ),
        "anger" => say(
            &[("Read the alarms", 900)],
            "One alarm! One! Since this morning! It is the disk again, and it is going to be the disk next time as well!",
        ),
        "space" => say(
            &[("Read the pools", 1400)],
            "| Pool | Used | Free |\n|---|---|---|\n| DEG-HV-01 | 576 GB | 181 GB |\n| DEG-HV-02 | 212 GB | 712 GB |\n\nSo much room on the second one! So much space!",
        ),
        "turrets" => say(
            &[("Read the sign-ins", 800)],
            "Nobody is there. Three sign-ins today, all of them yours.",
        ),
        "atlas" => say(
            &[("Read the branch", 1000), ("Ran the tests", 3000)],
            "The tests pass. One of them only passed because it tests nothing: `calendar_empty` never opens the calendar. I would write that one again.",
        ),
        "pbody" => say(
            &[("Tried it", 2600)],
            "It works the way it is written down. It does not work when the network is gone, and nobody had written that down.",
        ),
        "curiosity" => say(
            &[("Looked it up", 1300)],
            "Ooh, that has a story. The first version of it came out in 2015, and the name was a joke that nobody changed afterwards. What do you need it for?",
        ),
        "morality" => say(
            &[],
            "You could. The question is who has to live with it afterwards, and that person was not asked yet.",
        ),
        "adventure" => say(
            &[("Set out", 900)],
            "Give me a container and an afternoon, and I will tell you what it is good for. If I am not back by evening, it was very good.",
        ),
        _ => say(
            &[
                ("Read the notes about it", 900),
                ("Looked at the lab", 1300),
            ],
            "I looked into it, since nobody else would.\n\n1. Everything answers except DEG-CI-01, whose disk is full\n2. The backup of last night ran through\n3. Two bills wait for Monday\n\nNone of it is urgent. All of it will be, if it is left to you.",
        ),
    }
}

const LONG: &str = "## What there is\n\nThe lab has two hosts and fourteen containers. Each does one thing, and most of them do it without being looked at. What needs a look is what stands between them: the names, the certificates and the way in.\n\n- **Names** come from one file, and a machine that is not in it does not exist\n- **Certificates** are made new after sixty days, and an alarm says when that did not happen\n- **The way in** is one door, with two factors\n\n### What I would change\n\nThe index and the logs lie on one pool. When one grows, the other has less room, and both stop on the same day. A limit for each costs nothing and says early which one it is.\n\n> A limit that nobody hears about is not a limit.\n\n";
