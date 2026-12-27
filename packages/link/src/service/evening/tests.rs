//! Each way an evening can go, without a clock and without a desktop.

use super::*;

/// 2026-12-27, 23:10 in Zurich (UTC+1).
const EVENING: u64 = 1_798_409_400;
const HOUR: i64 = 3600;

fn at(after: u64) -> Moment {
    Moment::new(EVENING + after, HOUR)
}

/// Late, nobody there, nothing running.
fn quiet() -> Facts {
    Facts {
        unused: 1800,
        phone: true,
        ..Facts::default()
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
        (quiet(), Why::Nothing, "Nothing is running on it."),
        (
            busy(|f| f.terminal = true),
            Why::Terminal,
            "A program is still running in a terminal.",
        ),
        (
            busy(|f| (f.awake, f.terminal) = (true, true)),
            Why::Awake,
            "It was told to stay awake.",
        ),
        (
            busy(|f| (f.backup, f.awake) = (true, true)),
            Why::Backup,
            "Its backup is running.",
        ),
        (
            busy(|f| (f.update, f.backup) = (true, true)),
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
        busy(|f| f.unused = 300),
        busy(|f| f.playing = true),
        busy(|f| f.outside = true),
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
    assert_eq!(machine.step(&at(5), &busy(|f| f.unused = 0)), [Act::Tell]);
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
    let running = busy(|f| f.backup = true);
    let mut machine = agreed(&running);
    is(&machine, EveningState::Waits, "Its backup is running.");
    assert!(run(&mut machine, 2..600, &running).is_empty());

    let done = busy(|f| {
        f.backup_end = Some(BackupEnd::Done);
        f.windows = vec!["Files".into()];
    });
    assert_eq!(machine.step(&at(600), &done), [Act::Tell]);
    assert_eq!(machine.told().unwrap().until, Some(EVENING + 660));
    assert!(run(&mut machine, 601..660, &done).is_empty());
    assert_eq!(
        machine.step(&at(660), &done),
        [Act::Tell, Act::HoldList(true), Act::CloseWindows]
    );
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
        let mut machine = agreed(&busy(|f| f.backup = true));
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
    let mut machine = agreed(&busy(|f| f.backup = true));
    let acts = run(&mut machine, 2..long + 90, &busy(|f| f.backup = true));
    assert_eq!(acts.last(), Some(&Act::TurnOff));
    is(
        &machine,
        EveningState::Off,
        "The backup is not finished. It goes on tomorrow.",
    );

    let update = busy(|f| f.update = true);
    let mut machine = agreed(&update);
    assert!(run(&mut machine, 2..long + 90, &update).is_empty());
    is(
        &machine,
        EveningState::Stays,
        "The update is still running.",
    );
    assert!(!machine.told().unwrap().anyway);

    let terminal = busy(|f| f.terminal = true);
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
    machine.step(&at(30), &busy(|f| f.backup = true));
    is(&machine, EveningState::Waits, "Its backup is running.");
    // the same while the windows close
    machine.step(&at(60), &quiet());
    let open = busy(|f| f.windows = vec!["Files".into()]);
    assert_eq!(
        run(&mut machine, 61..122, &open),
        [Act::HoldList(true), Act::CloseWindows]
    );
    assert!(run(&mut machine, 122..123, &busy(|f| f.update = true)).is_empty());
    is(&machine, EveningState::Waits, "An update is running.");
}

#[test]
fn whoever_comes_back_stops_it() {
    let here = busy(|f| f.unused = 0);
    // while it waits the plan stays, and at the end somebody is there
    let mut machine = agreed(&busy(|f| f.backup = true));
    machine.step(&at(10), &busy(|f| (f.backup, f.unused) = (true, 0)));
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
        &busy(|f| f.windows = vec!["Files".into()]),
    );
    assert_eq!(
        machine.step(&at(63), &here),
        [Act::Tell, Act::HoldList(false)]
    );

    for facts in [busy(|f| f.playing = true), busy(|f| f.outside = true)] {
        let mut machine = agreed(&quiet());
        machine.step(&at(5), &facts);
        assert_eq!(machine.told().unwrap().state, EveningState::Stays);
    }
}

#[test]
fn a_window_with_a_question_keeps_it_on_until_the_phone_says_anyway() {
    let open = busy(|f| f.windows = vec!["Text Editor".into()]);
    let mut machine = agreed(&quiet());
    let acts = run(&mut machine, 2..90, &open);
    assert_eq!(
        acts,
        [Act::HoldList(true), Act::CloseWindows, Act::HoldList(false)]
    );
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
    for stop in [busy(|f| f.update = true), busy(|f| f.unused = 0)] {
        let mut machine = agreed(&quiet());
        run(&mut machine, 2..90, &open);
        machine.answer(id, true, true, &at(100), &stop);
        assert_eq!(machine.told().unwrap().state, EveningState::Stays);
        assert!(!machine.told().unwrap().anyway);
    }
    assert_eq!(
        machine.answer(id, true, true, &at(100), &open),
        [Act::Tell, Act::TurnOff]
    );
}

#[test]
fn only_the_question_of_now_is_answered_and_only_once() {
    let running = busy(|f| f.backup = true);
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
    let running = busy(|f| f.backup = true);
    // it slept and was woken
    let mut machine = agreed(&running);
    assert_eq!(machine.step(&at(2 * 3600), &quiet()), [Act::Tell]);
    assert_eq!(machine.told(), None);
    // the reason of a stay is gone at noon
    let mut machine = agreed(&quiet());
    machine.step(&at(3), &busy(|f| f.unused = 0));
    assert!(machine.step(&at(8 * 3600), &quiet()).is_empty());
    assert_eq!(machine.step(&at(13 * 3600), &quiet()), [Act::Tell]);
    assert_eq!(machine.told(), None);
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
    assert_eq!(machine.refused("no"), [Act::Tell, Act::HoldList(false)]);
    is(&machine, EveningState::Stays, "no");

    // taken, and still there two minutes later
    let mut machine = agreed(&quiet());
    let acts = run(&mut machine, 2..300, &quiet());
    assert_eq!(acts.last(), Some(&Act::HoldList(false)));
    is(&machine, EveningState::Stays, "It did not turn off.");
}
