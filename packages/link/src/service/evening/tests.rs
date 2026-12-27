//! Each way an evening can go, without a clock and without a desktop.

use super::*;

/// 2026-12-27, 23:10 in Zurich (UTC+1).
const EVENING: u64 = 1_798_409_400;
const HOUR: i64 = 3600;

fn at(after: u64) -> Moment {
    Moment::new(EVENING + after, HOUR)
}

/// Something else than in a quiet evening.
type Change = fn(&mut Facts);

/// Late, nobody there, nothing running.
fn quiet() -> Facts {
    Facts {
        unused: Some(1800),
        playing: Seen::No,
        outside: Seen::No,
        phone: true,
        update: Seen::No,
        backup: Seen::No,
        awake: Seen::No,
        terminal: Seen::No,
        editor: false,
        open: Open::default(),
        backup_end: None,
        windows: Some(Vec::new()),
    }
}

fn busy(set: impl FnOnce(&mut Facts)) -> Facts {
    let mut facts = quiet();
    set(&mut facts);
    facts
}

fn state(machine: &Machine) -> Option<(EveningState, String)> {
    machine.told().map(|e| (e.state, e.text))
}

fn is(machine: &Machine, state_: EveningState, text: &str) {
    assert_eq!(state(machine), Some((state_, text.to_owned())));
}

/// Asked at 23:10, with what the desktop did then.
fn asked(facts: &Facts) -> Machine {
    let mut machine = Machine::new(Some(23), None);
    assert_eq!(machine.step(&at(0), facts), [Act::Tell]);
    machine
}

/// Asked and answered with yes.
fn agreed(facts: &Facts) -> Machine {
    let mut machine = asked(facts);
    let id = machine.told().unwrap().id;
    assert_eq!(machine.answer(id, true, false, &at(1), facts), [Act::Tell]);
    machine
}

/// Steps through the seconds; what was to be done, without the telling.
fn run(machine: &mut Machine, seconds: std::ops::Range<u64>, facts: &Facts) -> Vec<Act> {
    let mut acts: Vec<Act> = seconds.flat_map(|s| machine.step(&at(s), facts)).collect();
    acts.retain(|act| *act != Act::Tell);
    acts
}

#[test]
fn a_moment_knows_its_evening_past_midnight() {
    assert_eq!((at(0).minute, at(3600).minute), (23 * 60 + 10, 10));
    assert_ne!(at(0).day, at(3600).day);
    assert_eq!(at(0).evening(), at(3600).evening());
    // the next noon is another evening
    assert_ne!(at(0).evening(), at(13 * 3600).evening());
}

#[test]
fn the_hour_may_change_with_the_season() {
    // 2027-03-28 at 01:59 the clock goes to 03:00: the same moment is no longer night
    let before = Moment::new(1_806_195_540, HOUR);
    let after = Moment::new(1_806_195_600, 2 * HOUR);
    assert_eq!((before.minute, after.minute), (119, 180));
    let machine = Machine::new(Some(23), None);
    assert!(machine.late(&before) && !machine.late(&after));
    assert_eq!(before.evening(), after.evening());
}

#[test]
fn it_asks_late_when_nobody_is_there_and_says_why() {
    let cases = [
        (
            quiet(),
            Why::Nothing,
            "It sees nothing running, but it cannot see downloads.",
        ),
        (
            busy(|f| f.terminal = Seen::Yes),
            Why::Terminal,
            "A program is still running in a terminal.",
        ),
        (
            busy(|f| (f.terminal, f.editor) = (Seen::Yes, true)),
            Why::Nothing,
            EDITOR,
        ),
        (
            busy(|f| (f.awake, f.terminal) = (Seen::Yes, Seen::Yes)),
            Why::Awake,
            "It was told to stay awake.",
        ),
        (
            busy(|f| (f.backup, f.awake) = (Seen::Yes, Seen::Yes)),
            Why::Backup,
            "Its backup is running.",
        ),
        (
            busy(|f| (f.update, f.backup) = (Seen::Yes, Seen::Yes)),
            Why::Update,
            "An update is running.",
        ),
    ];
    for (facts, why, text) in cases {
        let machine = asked(&facts);
        is(&machine, EveningState::Asks, text);
        assert_eq!(machine.told().unwrap().why, why);
    }
}

#[test]
fn it_does_not_ask_when_something_speaks_against_it() {
    let cases = [
        busy(|f| f.unused = Some(300)),
        busy(|f| f.playing = Seen::Yes),
        busy(|f| f.outside = Seen::Yes),
        busy(|f| f.phone = false),
    ];
    for facts in cases {
        let mut machine = Machine::new(Some(23), None);
        assert!(machine.step(&at(0), &facts).is_empty(), "{facts:?}");
    }
    let nights = [
        (Some(23), 0, true),
        (Some(23), 3600 * 3, true),
        (Some(23), 3600 * 4, false),
    ];
    let later = [
        (Some(0), 0, false),
        (Some(0), 3600, true),
        (Some(21), 0, true),
        (None, 0, false),
    ];
    for (from, after, asks) in nights.into_iter().chain(later) {
        let mut machine = Machine::new(from, None);
        assert_eq!(machine.curious(&at(after)), asks);
        assert_eq!(
            !machine.step(&at(after), &quiet()).is_empty(),
            asks,
            "{from:?} {after}"
        );
    }
}

#[test]
fn it_asks_once_an_evening() {
    let mut machine = asked(&quiet());
    // somebody comes back, and goes again
    assert_eq!(
        machine.step(&at(5), &busy(|f| f.unused = Some(0))),
        [Act::Tell]
    );
    assert_eq!(machine.told(), None);
    assert!(machine.step(&at(7200), &quiet()).is_empty());
    // the link starts anew
    let mut again = Machine::new(Some(23), machine.asked());
    assert!(again.step(&at(7200), &quiet()).is_empty());
    assert_eq!(again.step(&at(24 * 3600), &quiet()), [Act::Tell]);
}

#[test]
fn the_question_goes_at_three_and_with_a_no() {
    let mut machine = asked(&quiet());
    let steps = (0..4 * 60).map(|m| machine.step(&at(m * 60), &quiet()).len());
    assert_eq!(steps.sum::<usize>(), 1);
    assert_eq!(machine.told(), None);

    let mut machine = asked(&quiet());
    let id = machine.told().unwrap().id;
    assert_eq!(
        machine.answer(id, false, false, &at(5), &quiet()),
        [Act::Tell]
    );
    assert_eq!(machine.told(), None);
}

#[test]
fn after_a_yes_it_waits_for_the_backup_and_turns_off() {
    let running = busy(|f| f.backup = Seen::Yes);
    let mut machine = agreed(&running);
    is(&machine, EveningState::Waits, "Its backup is running.");
    assert!(run(&mut machine, 2..600, &running).is_empty());

    let done = busy(|f| {
        f.backup_end = Some(BackupEnd::Done);
        f.windows = Some(vec!["Files".into()]);
    });
    assert_eq!(machine.step(&at(600), &done), [Act::Tell]);
    assert_eq!(machine.told().unwrap().until, Some(EVENING + 660));
    assert!(run(&mut machine, 601..660, &done).is_empty());
    assert_eq!(machine.step(&at(660), &done), [Act::Tell, Act::List]);
    assert!(machine.held());
    // the list may have taken its time: the windows are asked on another look
    assert_eq!(machine.step(&at(662), &done), [Act::CloseWindows]);
    let closed = busy(|f| f.backup_end = Some(BackupEnd::Done));
    assert_eq!(machine.step(&at(663), &closed), [Act::Tell, Act::TurnOff]);
    is(&machine, EveningState::Off, "The backup finished before.");
    assert_eq!(machine.told().unwrap().backup, Some(BackupEnd::Done));
}

#[test]
fn a_failed_backup_does_not_keep_it_on() {
    for (end, told) in [
        (Some(BackupEnd::Failed), BackupEnd::Failed),
        (None, BackupEnd::Failed),
    ] {
        let mut machine = agreed(&busy(|f| f.backup = Seen::Yes));
        let acts = run(&mut machine, 10..90, &busy(|f| f.backup_end = end));
        assert_eq!(acts.last(), Some(&Act::TurnOff));
        assert_eq!(machine.told().unwrap().backup, Some(told));
    }
    // it waited for none, so none is named
    let mut machine = agreed(&quiet());
    run(
        &mut machine,
        10..90,
        &busy(|f| f.backup_end = Some(BackupEnd::Failed)),
    );
    is(&machine, EveningState::Off, "");
}

#[test]
fn after_three_hours_only_a_backup_is_left_behind() {
    let long = 3 * 3600;
    let mut machine = agreed(&busy(|f| f.backup = Seen::Yes));
    let acts = run(&mut machine, 2..long + 90, &busy(|f| f.backup = Seen::Yes));
    assert_eq!(acts.last(), Some(&Act::TurnOff));
    is(
        &machine,
        EveningState::Off,
        "The backup is not finished. It goes on tomorrow.",
    );

    let update = busy(|f| f.update = Seen::Yes);
    let mut machine = agreed(&update);
    assert!(run(&mut machine, 2..long + 90, &update).is_empty());
    is(
        &machine,
        EveningState::Stays,
        "The update is still running.",
    );
    assert!(!machine.told().unwrap().anyway);

    let terminal = busy(|f| f.terminal = Seen::Yes);
    let mut machine = agreed(&terminal);
    assert!(run(&mut machine, 2..long + 90, &terminal).is_empty());
    is(
        &machine,
        EveningState::Stays,
        "A program is still running in a terminal.",
    );
    assert!(machine.told().unwrap().anyway);
}

#[test]
fn what_begins_in_the_last_moment_is_waited_for() {
    let mut machine = agreed(&quiet());
    is(&machine, EveningState::Counts, "It turns off in a minute.");
    machine.step(&at(30), &busy(|f| f.backup = Seen::Yes));
    is(&machine, EveningState::Waits, "Its backup is running.");
    // the same while the windows close
    machine.step(&at(60), &quiet());
    let open = busy(|f| f.windows = Some(vec!["Files".into()]));
    assert_eq!(
        run(&mut machine, 61..122, &open),
        [Act::List, Act::CloseWindows]
    );
    assert!(run(&mut machine, 122..123, &busy(|f| f.update = Seen::Yes)).is_empty());
    is(&machine, EveningState::Waits, "An update is running.");
}

#[test]
fn whoever_comes_back_stops_it() {
    let here = busy(|f| f.unused = Some(0));
    // while it waits the plan stays, and at the end somebody is there
    let mut machine = agreed(&busy(|f| f.backup = Seen::Yes));
    machine.step(
        &at(10),
        &busy(|f| (f.backup, f.unused) = (Seen::Yes, Some(0))),
    );
    is(&machine, EveningState::Waits, "Its backup is running.");
    machine.step(&at(20), &here);
    is(&machine, EveningState::Stays, "Somebody is using it.");

    // in the countdown at once, and so while the windows close
    let mut machine = agreed(&quiet());
    machine.step(&at(3), &here);
    is(&machine, EveningState::Stays, "Somebody is using it.");
    let mut machine = agreed(&quiet());
    run(
        &mut machine,
        2..62,
        &busy(|f| f.windows = Some(vec!["Files".into()])),
    );
    assert_eq!(machine.step(&at(63), &here), [Act::Tell, Act::List]);

    for facts in [
        busy(|f| f.playing = Seen::Yes),
        busy(|f| f.outside = Seen::Yes),
    ] {
        let mut machine = agreed(&quiet());
        machine.step(&at(5), &facts);
        assert_eq!(machine.told().unwrap().state, EveningState::Stays);
    }
}

#[test]
fn what_is_not_known_keeps_it_on() {
    let cases: [(Change, &str); 8] = [
        (|f| f.update = Seen::Unknown, "whether an update is running"),
        (
            |f| f.backup = Seen::Unknown,
            "whether its backup is running",
        ),
        (
            |f| f.terminal = Seen::Unknown,
            "whether a program in a terminal is at work",
        ),
        (
            |f| f.awake = Seen::Unknown,
            "whether it was told to stay awake",
        ),
        (|f| f.unused = None, "whether somebody is using it"),
        (
            |f| f.playing = Seen::Unknown,
            "whether something is playing",
        ),
        (
            |f| f.outside = Seen::Unknown,
            "whether somebody is logged in from outside",
        ),
        (|f| f.windows = None, "which windows are open"),
    ];
    for (blind, what) in cases {
        let (text, blind) = (format!("It cannot see {what}."), busy(blind));
        // it asks nothing, and later still can
        let mut machine = Machine::new(Some(23), None);
        assert!(machine.step(&at(0), &blind).is_empty(), "{text}");
        assert_eq!(machine.step(&at(60), &quiet()), [Act::Tell]);
        // a question that stands is not taken back for it, and a yes waits
        assert!(machine.step(&at(65), &blind).is_empty());
        let id = machine.told().unwrap().id;
        machine.answer(id, true, false, &at(70), &blind);
        is(&machine, EveningState::Waits, &text);
        // in the last minute, and once the windows were asked
        machine.step(&at(75), &quiet());
        machine.step(&at(80), &blind);
        is(&machine, EveningState::Waits, &text);
        let open = busy(|f| f.windows = Some(vec!["Files".into()]));
        assert_eq!(
            run(&mut machine, 85..150, &open),
            [Act::List, Act::CloseWindows]
        );
        assert!(run(&mut machine, 150..3 * 3600, &blind).is_empty());
        is(&machine, EveningState::Waits, &text);
        // for three hours, then it stays on and says why
        run(&mut machine, 3 * 3600..3 * 3600 + 90, &blind);
        is(&machine, EveningState::Stays, &text);
        assert!(!machine.told().unwrap().anyway);
    }
    // and by itself nothing is known
    assert!(Facts::default().unseen().is_some());
}

#[test]
fn after_a_cancel_nothing_of_it_is_wanted() {
    let open = busy(|f| f.windows = Some(vec!["Files".into()]));
    let mut machine = agreed(&open);
    run(&mut machine, 2..63, &open);
    assert!(machine.wants(Act::CloseWindows) && !machine.wants(Act::TurnOff) && machine.held());
    machine.end();
    assert!(!machine.wants(Act::CloseWindows) && !machine.held());

    let mut machine = agreed(&quiet());
    run(&mut machine, 2..63, &quiet());
    assert!(machine.wants(Act::TurnOff));
    machine.end();
    assert!(!machine.wants(Act::TurnOff));
}

#[test]
fn a_window_with_a_question_keeps_it_on_until_the_phone_says_anyway() {
    let open = busy(|f| f.windows = Some(vec!["Text Editor".into()]));
    let mut machine = agreed(&quiet());
    let acts = run(&mut machine, 2..90, &open);
    assert_eq!(acts, [Act::List, Act::CloseWindows, Act::List]);
    is(
        &machine,
        EveningState::Stays,
        "Text Editor wants to know something first.",
    );

    let id = machine.told().unwrap().id;
    // a plain yes is no "anyway", and nobody cuts off an update or whoever came back
    machine.answer(id, true, false, &at(100), &open);
    is(
        &machine,
        EveningState::Stays,
        "Text Editor wants to know something first.",
    );
    let stops: [(Change, EveningState); 6] = [
        (|f| f.unused = Some(0), EveningState::Stays),
        (|f| f.playing = Seen::Yes, EveningState::Stays),
        (|f| f.outside = Seen::Yes, EveningState::Stays),
        (|f| f.outside = Seen::Unknown, EveningState::Waits),
        (|f| f.update = Seen::Yes, EveningState::Waits),
        (|f| f.backup = Seen::Yes, EveningState::Waits),
    ];
    for (stop, state) in stops {
        let mut machine = agreed(&quiet());
        run(&mut machine, 2..90, &open);
        machine.answer(id, true, true, &at(100), &busy(stop));
        assert_eq!(machine.told().unwrap().state, state);
        assert!(!machine.told().unwrap().anyway);
    }
    assert_eq!(
        machine.answer(id, true, true, &at(100), &open),
        [Act::Tell, Act::TurnOff]
    );
}

#[test]
fn only_the_question_of_now_is_answered_and_only_once() {
    let running = busy(|f| f.backup = Seen::Yes);
    let mut machine = asked(&running);
    let id = machine.told().unwrap().id;
    let before = machine.told();
    assert_eq!(
        machine.answer(id - 86400, true, false, &at(1), &running),
        [Act::Tell]
    );
    assert_eq!(machine.told(), before);
    machine.answer(id, true, false, &at(1), &running);
    // the second phone says yes too
    assert_eq!(
        machine.answer(id, true, false, &at(9), &running),
        [Act::Tell]
    );
    is(&machine, EveningState::Waits, "Its backup is running.");
    assert_eq!(machine.yes, at(1).unix);
    // and takes it back
    machine.answer(id, false, false, &at(20), &running);
    assert_eq!(machine.told(), None);
    assert_eq!(
        machine.answer(id, true, false, &at(21), &quiet()),
        [Act::Tell]
    );
    assert_eq!(machine.told(), None);
}

#[test]
fn a_yes_does_not_outlive_its_night() {
    let running = busy(|f| f.backup = Seen::Yes);
    // it slept and was woken
    let mut machine = agreed(&running);
    assert_eq!(machine.step(&at(2 * 3600), &quiet()), [Act::Tell]);
    assert_eq!(machine.told(), None);
    // the reason of a stay is gone at noon
    let mut machine = agreed(&quiet());
    machine.step(&at(3), &busy(|f| f.unused = Some(0)));
    assert!(machine.step(&at(8 * 3600), &quiet()).is_empty());
    assert_eq!(machine.step(&at(13 * 3600), &quiet()), [Act::Tell]);
    assert_eq!(machine.told(), None);
}

#[test]
fn an_answer_from_before_a_sleep_counts_for_nothing() {
    // the yes comes before it looked around
    let mut machine = asked(&quiet());
    let id = machine.told().unwrap().id;
    let morning = at(9 * 3600);
    assert_eq!(
        machine.answer(id, true, false, &morning, &quiet()),
        [Act::Tell]
    );
    assert_eq!(machine.told(), None);
    assert!(run(&mut machine, 9 * 3600..9 * 3600 + 90, &quiet()).is_empty());

    // so does "anyway", before that look and after it
    let editor = busy(|f| f.editor = true);
    for looks in [false, true] {
        let mut machine = agreed(&editor);
        assert!(machine.told().unwrap().anyway);
        if looks {
            machine.step(&morning, &editor);
            is(&machine, EveningState::Stays, EDITOR);
            assert!(!machine.told().unwrap().anyway);
        }
        let acts = machine.answer(id, true, true, &at(9 * 3600 + 1), &editor);
        assert_eq!(acts, [Act::Tell]);
        assert!(!machine.wants(Act::TurnOff));
    }
}

#[test]
fn an_editor_is_not_waited_for_but_asked_about_at_once() {
    let both = busy(|f| (f.backup, f.editor) = (Seen::Yes, true));
    let mut machine = agreed(&both);
    is(&machine, EveningState::Stays, EDITOR);
    // let go, the backup is still waited for, and then nothing asks a second time
    let id = machine.told().unwrap().id;
    machine.answer(id, true, true, &at(5), &both);
    is(&machine, EveningState::Waits, "Its backup is running.");
    machine.step(&at(10), &both);
    is(&machine, EveningState::Waits, "Its backup is running.");
    let editor = busy(|f| f.editor = true);
    assert_eq!(
        run(&mut machine, 15..90, &editor),
        [Act::List, Act::TurnOff]
    );

    // unless somebody was there meanwhile: that may be another text
    let mut machine = agreed(&both);
    machine.answer(id, true, true, &at(5), &both);
    machine.step(
        &at(10),
        &busy(|f| (f.backup, f.unused) = (Seen::Yes, Some(0))),
    );
    is(&machine, EveningState::Waits, "Its backup is running.");
    machine.step(&at(400), &editor);
    is(&machine, EveningState::Stays, EDITOR);
}

#[test]
fn what_is_open_unseen_is_in_every_question_and_keeps_nothing_on() {
    let ssh = "Connected to hv01 in a terminal.";
    let root = "A program of root is open in a terminal, it cannot be read.";
    let open = |set: Change| {
        let mut facts = busy(set);
        facts.open.hosts.insert("hv01".into());
        facts.open.closed.insert(true);
        facts
    };
    let mut machine = asked(&open(|_| {}));
    is(&machine, EveningState::Asks, &format!("{ssh} {root}"));
    assert_eq!(machine.told().unwrap().why, Why::Nothing);
    // the same again is no news
    assert_eq!(machine.step(&at(5), &open(|_| {})), []);
    // nothing of it is waited for: a minute, then off
    let id = machine.told().unwrap().id;
    machine.answer(id, true, false, &at(6), &open(|_| {}));
    let acts = run(&mut machine, 7..90, &open(|_| {}));
    assert_eq!(acts.last(), Some(&Act::TurnOff));

    // behind what leads the question, but not behind what it waits for after the yes
    let backup = open(|f| f.backup = Seen::Yes);
    let says = format!("Its backup is running. {ssh} {root}");
    is(&asked(&backup), EveningState::Asks, &says);
    is(
        &agreed(&backup),
        EveningState::Waits,
        "Its backup is running.",
    );

    // "turn off anyway" is a question as well, "somebody is using it" is none
    let editor = agreed(&open(|f| f.editor = true));
    let says = format!("{EDITOR} {ssh} {root}");
    is(&editor, EveningState::Stays, &says);
    let mut machine = agreed(&open(|_| {}));
    let window = open(|f| f.windows = Some(vec!["Text Editor".into()]));
    run(&mut machine, 2..90, &window);
    let says = format!("Text Editor wants to know something first. {ssh} {root}");
    is(&machine, EveningState::Stays, &says);
    let mut machine = agreed(&open(|_| {}));
    machine.step(&at(10), &open(|f| f.unused = Some(0)));
    is(&machine, EveningState::Stays, USED);
}

#[test]
fn a_question_that_stands_keeps_what_it_has_named() {
    let to = |hosts: &[&str]| {
        let mut facts = quiet();
        facts.open.hosts = hosts.iter().map(|&host| host.to_owned()).collect();
        facts
    };
    let mut machine = asked(&to(&[]));
    assert_eq!(machine.step(&at(5), &to(&["hv01"])), [Act::Tell]);
    is(
        &machine,
        EveningState::Asks,
        "Connected to hv01 in a terminal.",
    );
    // a program that looks there now and then changes nothing any more
    for look in 2..20 {
        let hosts: &[&str] = if look % 2 == 0 { &[] } else { &["hv01"] };
        assert_eq!(machine.step(&at(look * 5), &to(hosts)), []);
    }
    assert_eq!(machine.step(&at(100), &to(&["s1", "gate"])), [Act::Tell]);
    let says = "Connected to gate, hv01 and s1 in terminals.";
    is(&machine, EveningState::Asks, says);
    // what leads it still changes
    let backup = busy(|f| f.backup = Seen::Yes);
    assert_eq!(machine.step(&at(105), &backup), [Act::Tell]);
    let says = format!("Its backup is running. {says}");
    is(&machine, EveningState::Asks, &says);
    // the next evening begins without them
    machine.step(&at(24 * 3600), &quiet());
    machine.step(&at(24 * 3600 + 5), &quiet());
    is(&machine, EveningState::Asks, sentence(Why::Nothing));
}

#[test]
fn a_program_of_somebody_else_is_not_said_to_be_of_root() {
    let closed = busy(|f| f.open.closed = [false, true].into());
    let says = "A program is open in a terminal, it cannot be read. \
                A program of root is open in a terminal, it cannot be read.";
    is(&asked(&closed), EveningState::Asks, says);
}

#[test]
fn it_looks_into_the_terminals_before_it_asks() {
    let mut machine = Machine::new(Some(23), None);
    // 23:10 is minute 0
    let looks = |machine: &Machine, minutes: i64| {
        let moment = Moment::new(EVENING.saturating_add_signed(minutes * 60), HOUR);
        (machine.soon(&moment), machine.curious(&moment))
    };
    assert_eq!(looks(&machine, -26), (false, false));
    assert_eq!(looks(&machine, -25), (true, false));
    assert!(looks(&machine, -10).1);
    machine.step(&at(0), &quiet());
    machine.end();
    assert_eq!(looks(&machine, 1), (false, false));
    assert!(looks(&machine, 24 * 60 - 25).0);
    assert!(!Machine::new(None, None).soon(&at(0)));
}

#[test]
fn off_means_off_and_a_refusal_is_told() {
    let mut machine = agreed(&quiet());
    assert_eq!(machine.set(Some(22)), []);
    assert_eq!(machine.set(None), [Act::Tell]);
    assert_eq!(machine.told(), None);
    assert!(!machine.curious(&at(24 * 3600)));

    let mut machine = agreed(&quiet());
    run(&mut machine, 2..90, &quiet());
    assert_eq!(machine.refused("no"), [Act::Tell, Act::List]);
    is(&machine, EveningState::Stays, "no");

    // taken, and still there two minutes later
    let mut machine = agreed(&quiet());
    let acts = run(&mut machine, 2..300, &quiet());
    assert_eq!(acts.last(), Some(&Act::List));
    is(&machine, EveningState::Stays, "It did not turn off.");
}
