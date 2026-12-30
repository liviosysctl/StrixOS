//! A run as its file tells it, put together line by line: what each field of the drawing shows.

use crate::{
    plan::Kind,
    said::{Said, State},
};
use serde::{Deserialize, Serialize};

/// The fields every run may have beside its steps
pub const COMMIT: &str = "commit";
pub const CHECK: &str = "check";
pub const YES: &str = "yes";

/// One line of a run. The first is always `Begins`
#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(rename_all = "lowercase", tag = "ev")]
pub enum Line {
    Begins(Head),
    /// A field begins or ends
    Node {
        id: String,
        state: State,
        at: u64,
        #[serde(default, skip_serializing_if = "Option::is_none")]
        why: Option<String>,
    },
    /// A step of a machine
    Step {
        at: u64,
        said: Said,
    },
    /// It cannot go on: `game`, or the name of a lock. Without a reason it goes on
    Waits {
        at: u64,
        why: Option<String>,
    },
    Ends {
        at: u64,
        result: Outcome,
        /// What was tested was the commit, and nothing else, from the first step to the last
        #[serde(default)]
        clean: bool,
    },
}

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
pub struct Head {
    pub id: String,
    pub at: u64,
    pub pid: u32,
    /// The repository as a person calls it
    pub name: String,
    pub kind: Option<Kind>,
    pub folder: String,
    pub commit: String,
    pub branch: String,
    pub subject: String,
    /// How many files were not committed when it began
    #[serde(default)]
    pub open: usize,
    /// The kinds of runs this repository has
    #[serde(default)]
    pub kinds: Vec<Kind>,
    pub nodes: Vec<NodeHead>,
}

#[derive(Clone, Debug, Default, Deserialize, Serialize)]
pub struct NodeHead {
    pub id: String,
    pub title: String,
    pub group: Group,
    /// Seconds, from the last time it was green
    pub takes: u64,
}

#[derive(Clone, Copy, Debug, Default, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Group {
    #[default]
    Quick,
    Machine,
    Last,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Outcome {
    Green,
    Failed,
    Stopped,
    /// Its program is gone and has not said how it ended
    Lost,
}

#[derive(Clone, Debug, Serialize)]
pub struct Run {
    #[serde(flatten)]
    pub head: Head,
    pub waits: Option<String>,
    pub end: Option<u64>,
    pub result: Option<Outcome>,
    /// Every step was green, for exactly this commit. The fresh check may say something else afterwards
    pub tested: bool,
    pub fields: Vec<Node>,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct Node {
    #[serde(flatten)]
    pub head: NodeHead,
    /// Nothing before it began
    pub state: Option<State>,
    pub begin: Option<u64>,
    pub end: Option<u64>,
    pub why: Option<String>,
    pub of: u32,
    pub steps: Vec<Step>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Step {
    pub title: String,
    pub state: State,
    pub begin: u64,
    pub end: Option<u64>,
    pub why: Option<String>,
}

/// `the_two_have_met` as a person reads it
pub fn title(step: &str) -> String {
    let words: Vec<&str> = step
        .split(['_', ' '])
        .map(|w| if w == "ai" { "AI" } else { w })
        .collect();
    let words = words.join(" ");
    let mut letters = words.chars();
    letters
        .next()
        .map_or_else(String::new, |c| c.to_uppercase().chain(letters).collect())
}

/// Nothing where the first line is not that of a run. A line that cannot be read is left out: the last one may be half
/// written
pub fn fold(text: &str) -> Option<Run> {
    let mut lines = text.lines().filter_map(|l| serde_json::from_str(l).ok());
    let Some(Line::Begins(head)) = lines.next() else {
        return None;
    };
    let fields = head.nodes.iter().cloned();
    let fields = fields
        .map(|head| Node {
            head,
            ..Node::default()
        })
        .collect();
    let mut run = Run {
        head,
        waits: None,
        end: None,
        result: None,
        tested: false,
        fields,
    };
    lines.for_each(|line| run.hear(line));
    let check = run.fields.iter().find(|n| n.head.id == CHECK);
    if run.result == Some(Outcome::Green) && check.is_some_and(|n| n.state == Some(State::Failed)) {
        run.result = Some(Outcome::Failed);
    }
    Some(run)
}

impl Run {
    fn hear(&mut self, line: Line) {
        match line {
            Line::Begins(_) => {}
            Line::Node { id, state, at, why } => {
                if let Some(node) = self.fields.iter_mut().find(|n| n.head.id == id) {
                    node.state = Some(state);
                    node.why = why;
                    if state == State::Begins {
                        node.begin = Some(at);
                        node.end = None;
                    } else {
                        node.begin.get_or_insert(at);
                        node.end = Some(at);
                    }
                }
            }
            Line::Step { at, said } => {
                let machine = said.machine().to_owned();
                if let Some(node) = self.fields.iter_mut().find(|n| n.head.id == machine) {
                    node.step(at, said);
                }
            }
            Line::Waits { why, .. } => self.waits = why,
            Line::Ends { at, result, clean } => {
                self.tested = clean && result == Outcome::Green;
                self.end = Some(at);
                self.result = Some(result);
                self.waits = None;
            }
        }
    }
}

impl Node {
    fn step(&mut self, at: u64, said: Said) {
        self.of = self.of.max(said.of);
        let title = title(&said.step);
        if said.state == State::Begins {
            let step = Step {
                title,
                state: said.state,
                begin: at,
                end: None,
                why: None,
            };
            self.steps.push(step);
            return;
        }
        let open = self.steps.iter_mut().rev();
        if let Some(step) = open
            .into_iter()
            .find(|s| s.end.is_none() && s.title == title)
        {
            step.state = said.state;
            step.end = Some(at);
            step.why = said.why;
        }
    }
}
