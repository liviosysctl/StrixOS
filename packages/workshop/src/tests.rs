use crate::{
    fold::{self, Group, Outcome},
    plan::{Kind, Plan},
    said::{self, State},
};

const PLAN: &str = r#"
name = "Garden"
[[step]]
id = "clippy"
title = "Clippy"
command = ["cargo", "clippy"]
takes = 45
[[step]]
id = "machines"
for = ["rollout", "large"]
lock = "heavy"
command = ["nix", "build"]
machines = [{ id = "papers", title = "Papers" }, { id = "faults", title = "Faults" }]
"#;

#[test]
fn a_run_goes_only_as_far_as_its_kind() {
    let plan = Plan::parse(PLAN).unwrap();
    let ids = |kind| {
        plan.steps(kind)
            .iter()
            .map(|s| s.id.clone())
            .collect::<Vec<_>>()
    };
    assert_eq!(ids(Kind::Working), ["clippy"]);
    assert_eq!(ids(Kind::Rollout), ["clippy", "machines"]);
    assert_eq!(Kind::of("rollout"), Some(Kind::Rollout));
    assert_eq!(Kind::of("everything"), None);
}

#[test]
fn a_plan_that_cannot_be_shown_is_refused() {
    let twice = PLAN.replace("\"faults\"", "\"papers\"");
    assert!(
        Plan::parse(&twice)
            .unwrap_err()
            .contains("papers is there twice")
    );
    let own = PLAN.replace("id = \"clippy\"", "id = \"yes\"");
    assert!(
        Plan::parse(&own)
            .unwrap_err()
            .contains("yes is there twice")
    );
    let none = PLAN.replace("[\"cargo\", \"clippy\"]", "[]");
    assert!(Plan::parse(&none).unwrap_err().contains("no command"));
    assert!(Plan::parse(&PLAN.replace("takes", "take")).is_err());
}

#[test]
fn a_step_is_heard_whatever_stands_around_it() {
    let line = "vm-test-run> machine # [   12.3] strix-step {\"run\": \"strix-app/papers\", \"step\": \"sign_in\", \"state\": \"ok\", \"seconds\": 0.4, \"number\": 2, \"of\": 26} (finished)";
    let said = said::hear(line).unwrap();
    assert_eq!(
        (said.machine(), said.step.as_str(), said.state),
        ("papers", "sign_in", State::Ok)
    );
    assert_eq!((said.number, said.of, said.seconds), (2, 26, Some(0.4)));
    assert_eq!(said::hear("strix-step {\"run\": \"strix-app/pa"), None);
    assert_eq!(said::hear("machine # nothing"), None);
    assert_eq!(
        said::from("strix-app-papers> machine # x"),
        "strix-app-papers"
    );
    assert_eq!(
        said::over("strix-app-papers> [9.1s] test script finished in 9.1s"),
        Some("strix-app-papers")
    );
    assert_eq!(said::over("strix-app-papers> machine # finished"), None);
    assert_eq!(fold::title("the_ai_step"), "The AI step");
}

fn lines(more: &str) -> String {
    let head = r#"{"ev":"begins","id":"1","at":1000,"pid":1,"name":"Garden","kind":"rollout","folder":"/x","commit":"abc","branch":"main","subject":"s","nodes":[{"id":"commit","title":"Commit","group":"quick","takes":1},{"id":"papers","title":"Papers","group":"machine","takes":320}]}"#;
    format!("{head}\n{more}")
}

#[test]
fn a_run_is_put_together_from_its_lines() {
    let text = lines(
        r#"{"ev":"node","id":"commit","state":"begins","at":1000}
{"ev":"node","id":"commit","state":"ok","at":1500}
{"ev":"waits","at":1600,"why":"game"}
{"ev":"waits","at":1700,"why":null}
{"ev":"node","id":"papers","state":"begins","at":2000}
{"ev":"step","at":2000,"said":{"run":"strix-app/papers","step":"the_two_have_met","state":"begins","number":1,"of":2}}
{"ev":"step","at":2400,"said":{"run":"strix-app/papers","step":"the_two_have_met","state":"ok","number":1,"of":2,"seconds":0.4}}
{"ev":"step","at":2400,"said":{"run":"strix-app/papers","step":"paid","state":"begins","number":2,"of":2}}
{"ev":"step","at":2600,"said":{"run":"strix-app/papers","step":"paid","state":"failed","number":2,"of":2,"why":"no answer"}}
{"ev":"node","id":"papers","state":"failed","at":2600,"why":"no answer"}
{"ev":"ends","at":2700,"result":"failed"}
{"ev":"node","id":"pap"#,
    );
    let run = fold::fold(&text).unwrap();
    assert_eq!(
        (run.result, run.end, run.waits),
        (Some(Outcome::Failed), Some(2700), None)
    );
    let papers = &run.fields[1];
    assert_eq!(
        (papers.head.group, papers.of, papers.state),
        (Group::Machine, 2, Some(State::Failed))
    );
    assert_eq!((papers.begin, papers.end), (Some(2000), Some(2600)));
    assert_eq!(papers.steps[0].title, "The two have met");
    assert_eq!(
        (papers.steps[0].state, papers.steps[0].end),
        (State::Ok, Some(2400))
    );
    assert_eq!(papers.steps[1].why.as_deref(), Some("no answer"));
}

#[test]
fn what_is_no_run_is_none() {
    assert!(fold::fold("").is_none());
    assert!(fold::fold("{\"ev\":\"ends\",\"at\":1,\"result\":\"green\"}").is_none());
}

#[test]
fn a_card_takes_only_its_own_answers() {
    use crate::ask::Ask;
    let yes = Ask::parse(r#"{"kind":"yes","title":"To main?","changes":"a","notice":"b","checked":"c","back":"d","sealed":true}"#).unwrap();
    assert!(yes.takes("yes") && yes.takes("no") && !yes.takes("0") && !yes.takes("kept"));
    let question = |n: usize| {
        format!(
            r#"{{"kind":"question","title":"Which?","options":[{}]}}"#,
            vec![r#"{"title":"One"}"#; n].join(",")
        )
    };
    assert!(Ask::parse(&question(2)).unwrap().takes("1"));
    assert!(!Ask::parse(&question(2)).unwrap().takes("2"));
    assert!(Ask::parse(&question(1)).is_err() && Ask::parse(&question(5)).is_err());
    // A card with only half of what an approval says is none, and a name is no path
    assert!(Ask::parse(r#"{"kind":"yes","title":"To main?","changes":"a"}"#).is_err());
    assert!(
        Ask::parse(r#"{"kind":"key","title":"t","what":"w","made":"m","goes":"g","name":"../x"}"#)
            .is_err()
    );
}

#[test]
fn the_figures_of_the_subscription_are_kept() {
    use crate::usage;
    use serde_json::{Value, json};
    let said = |used: f64| json!({ "session_id": "a", "cost": { "total_cost_usd": 1.5 }, "rate_limits": { "five_hour": { "used_percentage": 34.2, "resets_at": 9 }, "seven_day": { "used_percentage": used, "resets_at": 99 } } });
    let hour = 3_600_000;
    let first = usage::with(&Value::Null, &said(60.0), 1000 * hour);
    assert_eq!(usage::line(&first), "5 hours 34%, week 60%");
    let second = usage::with(&first, &said(61.0), 1000 * hour + 5);
    assert_eq!(second["way"].as_array().unwrap().len(), 1);
    let third = usage::with(&second, &said(62.0), 1001 * hour);
    assert_eq!(third["way"][1][1], 62.0);
    // Without figures (another way to pay) nothing is made up, and what was known stays
    let none = usage::with(&third, &json!({ "session_id": "b" }), 1002 * hour);
    assert_eq!(
        (
            none["week"]["used"].as_f64(),
            none["way"].as_array().unwrap().len()
        ),
        (Some(62.0), 2)
    );
    assert_eq!(usage::line(&usage::with(&Value::Null, &json!({}), 1)), "");
}

#[test]
fn the_end_of_a_session_tells_what_it_was_about() {
    let end = "half a line\"}\n{\"type\":\"ai-title\",\"aiTitle\":\"Old\"}\n{\"type\":\"assistant\",\"cwd\":\"/x\",\"gitBranch\":\"main\",\"message\":{\"content\":[{\"type\":\"text\",\"text\":\"Done.\"},{\"type\":\"tool_use\"}]}}\n{\"type\":\"ai-title\",\"aiTitle\":\"Leaner tests\"}\n{\"type\":\"last-prompt\",\"lastPrompt\":\"and now?\"}";
    let told = crate::sessions::told(end);
    assert_eq!(
        (told["title"].as_str(), told["asked"].as_str()),
        (Some("Leaner tests"), Some("and now?"))
    );
    assert_eq!(
        (
            told["last"].as_str(),
            told["folder"].as_str(),
            told["branch"].as_str()
        ),
        (Some("Done."), Some("/x"), Some("main"))
    );
}

#[test]
fn what_claude_code_says_of_its_sessions() {
    use crate::sessions::{does, list};
    let me = std::process::id();
    let text = format!(
        "A word [to the person]\n[{{\"sessionId\":\"a\",\"pid\":{me},\"status\":\"waiting\"}},{{\"sessionId\":\"b\",\"state\":\"done\"}},{{\"sessionId\":\"c\",\"state\":\"blocked\"}}]"
    );
    let all = list(&text).unwrap();
    let ids: Vec<_> = all
        .iter()
        .map(|r| r["sessionId"].as_str().unwrap())
        .collect();
    assert_eq!(ids, ["a", "c"]);
    assert_eq!(does(all.first()), "waits");
    assert_eq!(does(all.last()), "waits");
    assert_eq!(does(None), "old");
    assert_eq!(list("[]"), Some(Vec::new()));
    assert_eq!(list("error: not signed in"), None);
}

#[test]
fn a_large_run_is_there_only_where_a_step_is_made_for_it() {
    let step = |more: &str| {
        let text = format!(
            "name = \"G\"\n[[step]]\nid = \"a\"\ntitle = \"A\"\ncommand = [\"true\"]\n{more}"
        );
        Plan::parse(&text)
    };
    assert_eq!(step("").unwrap().kinds().len(), 3);
    assert_eq!(step("for = [\"large\"]").unwrap().kinds(), [Kind::Large]);
    assert!(step("lock = \"a/b\"").is_err());
}
