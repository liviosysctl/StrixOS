//! The interface of the update in the terminal. Before and after an update: what is new on
//! the branch this machine follows and the versions still installed, as lists with their
//! details. While an update runs: its steps, how far the build is, and its log.
//!
//! The interface itself changes nothing and needs no root. An update is a service of the
//! machine it starts (and may stop), which asks for the password when it has to; going to
//! another version is the generations tool, run in the terminal.

pub(crate) mod data;
mod draw;
pub(crate) mod palette;

use crate::events::{Event, Follower};
use crate::history::{self, Commit, Commits};
use crate::job::{Kind, State};
use crate::machine::{Machine, setting};
use crate::source::Source;
use crate::update::Files;
use crate::{Call, Outcome, run};
use data::Generation;
use palette::Palette;
use ratatui::DefaultTerminal;
use ratatui::crossterm::event::{self, KeyCode, KeyEvent, KeyEventKind, KeyModifiers};
use ratatui::widgets::ListState;
use std::fs::File;
use std::os::fd::AsRawFd;
use std::path::PathBuf;
use std::process::Command;
use std::sync::mpsc::{self, Receiver, Sender};
use std::time::{Duration, Instant};

/// How long a selection rests before its details are fetched
const REST: Duration = Duration::from_millis(200);
/// How long a service may take to say its first word, and to be missed after its last
const PATIENCE: Duration = Duration::from_secs(20);
/// Lines of the log kept
const LOG: usize = 5000;

#[derive(Clone, Copy, PartialEq)]
enum Panel {
    Commits,
    Generations,
}

#[derive(Clone, PartialEq)]
enum Subject {
    Commit(String),
    Generation(u64),
}

/// What the interface asks before it does it
enum Question {
    /// To this commit, or to the newest
    Update(Option<Commit>),
    Switch(u64),
    Clean,
    Stop,
}

/// What a helper thread brings back
enum Loaded {
    Commits(Commits),
    Generations(Vec<Generation>),
    Details(Subject, Vec<String>),
}

/// The update that runs, or the one that just ended
#[derive(Default)]
struct Run {
    /// Asked for, and the service has not said a word yet
    starting: Option<Instant>,
    active: bool,
    state: State,
    log: Vec<String>,
    /// Since when nothing holds the lock although no end was told
    alone: Option<Instant>,
    /// What follows from its end is done
    settled: bool,
}

struct App {
    palette: Palette,
    name: String,
    /// `<id>-update`: the service, and with `@<commit>` the service for one commit
    unit: String,
    generations_tool: String,
    check_unit: Option<String>,
    lock_file: PathBuf,
    root: bool,
    machine: Machine,

    source: Option<Source>,
    history: PathBuf,
    commits: Commits,
    loading: bool,
    generations: Vec<Generation>,

    panel: Panel,
    commit_list: ListState,
    generation_list: ListState,
    details: Vec<String>,
    shown: Option<Subject>,
    wanted: Option<(Subject, Instant)>,
    scroll: u16,

    follower: Follower,
    run: Run,
    dashboard: bool,
    whole_log: bool,
    question: Option<Question>,
    note: String,
    /// The exit code of the last update that ran while the interface was open
    code: u8,

    sender: Sender<Loaded>,
    receiver: Receiver<Loaded>,
}

pub fn run(call: &Call) -> Outcome {
    let machine = Machine::from_env()?;
    let events = setting("EVENTS_FILE").ok_or_else(|| "EVENTS_FILE is not set".to_string())?;
    let (sender, receiver) = mpsc::channel();
    let mut app = App {
        palette: Palette::load(&call.id),
        name: call.name.clone(),
        unit: call.name.clone(),
        generations_tool: setting("GENERATIONS")
            .ok_or_else(|| "GENERATIONS is not set".to_string())?,
        check_unit: setting("UPDATE_CHECK_UNIT"),
        lock_file: machine.lock_file.clone(),
        // SAFETY: geteuid has no preconditions and cannot fail
        root: unsafe { libc::geteuid() } == 0,
        source: None,
        history: PathBuf::new(),
        commits: Commits::default(),
        loading: false,
        generations: Vec::new(),
        panel: Panel::Commits,
        commit_list: ListState::default(),
        generation_list: ListState::default(),
        details: Vec::new(),
        shown: None,
        wanted: None,
        scroll: 0,
        follower: Follower::new(PathBuf::from(events)),
        run: Run::default(),
        dashboard: false,
        whole_log: false,
        question: None,
        note: String::new(),
        code: 0,
        sender,
        receiver,
        machine,
    };
    app.attach();
    app.load(&call.id);

    let mut terminal = ratatui::try_init()?;
    let result = app.work(&mut terminal, &call.id);
    ratatui::restore();
    result?;
    Ok(app.code)
}

impl App {
    /// An update that already runs is shown at once; one that is over is history
    fn attach(&mut self) {
        self.follow();
        if !self.run.state.over() && !self.run.state.stages.is_empty() && self.locked() {
            self.run.active = true;
            self.dashboard = true;
        } else {
            self.run = Run::default();
            self.dashboard = false;
            self.code = 0;
        }
    }

    /// Something holds the lock of the rebuild: an update or a rebuild runs
    fn locked(&self) -> bool {
        let Ok(file) = File::open(&self.lock_file) else {
            return false;
        };
        // SAFETY: the descriptor is open for as long as `file` lives; closing it lets go
        unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_SH | libc::LOCK_NB) != 0 }
    }

    /// Reads where the machine stands and fetches the lists in the background
    fn load(&mut self, id: &str) {
        let files = Files::of(&self.machine);
        self.source = Source::of(&self.machine, &files.lock);
        self.loading = true;
        let sender = self.sender.clone();
        let tool = self.generations_tool.clone();
        std::thread::spawn(move || {
            let _ = sender.send(Loaded::Generations(data::generations(&tool)));
        });
        let Some(source) = &self.source else {
            self.loading = false;
            return;
        };
        self.history = history::path(id, source);
        let (dir, urls) = (self.history.clone(), source.urls());
        let (branch, rev) = (source.branch.clone(), source.rev.clone());
        let sender = self.sender.clone();
        std::thread::spawn(move || {
            let commits = history::commits(&dir, &urls, &branch, &rev);
            let _ = sender.send(Loaded::Commits(commits));
        });
    }

    /// The commits as the list shows them: the new ones, the one that runs, the ones before
    fn rows(&self) -> impl Iterator<Item = &Commit> {
        self.commits.new.iter().chain(&self.commits.old)
    }

    fn commit(&self) -> Option<&Commit> {
        self.rows().nth(self.commit_list.selected()?)
    }

    fn generation(&self) -> Option<&Generation> {
        self.generations.get(self.generation_list.selected()?)
    }

    /// Whether `commit` is the one the system runs
    fn runs(&self, commit: &Commit) -> bool {
        self.source
            .as_ref()
            .is_some_and(|source| source.rev == commit.rev)
    }

    fn selected(&self) -> Option<Subject> {
        match self.panel {
            Panel::Commits => self
                .commit()
                .map(|commit| Subject::Commit(commit.rev.clone())),
            Panel::Generations => self.generation().map(|g| Subject::Generation(g.number)),
        }
    }

    fn work(&mut self, terminal: &mut DefaultTerminal, id: &str) -> std::io::Result<()> {
        loop {
            self.follow();
            self.receive();
            self.watch(id);
            terminal.draw(|frame| draw::draw(frame, self))?;
            if !event::poll(Duration::from_millis(100))? {
                continue;
            }
            let event::Event::Key(key) = event::read()? else {
                continue;
            };
            if key.kind == KeyEventKind::Press && !self.key(key, terminal, id)? {
                return Ok(());
            }
        }
    }

    /// Takes what the update told since the last look. One that was started elsewhere meanwhile (the
    /// button in the bar opens this and starts it, the phone may too) is shown like its own
    fn follow(&mut self) {
        for event in self.follower.next() {
            let Some(event) = event else {
                self.run = Run::fresh();
                continue;
            };
            if self.run.starting.is_some() || self.run.state.over() {
                self.run = Run::fresh();
            }
            if matches!(event, Event::Start { .. }) {
                self.run.active = true;
                self.dashboard = true;
            }
            self.run.state.take(&event);
            match event {
                Event::Line(line) => {
                    if self.run.log.len() >= LOG {
                        self.run.log.drain(..LOG / 10);
                    }
                    self.run.log.push(line);
                }
                Event::End { code, .. } => {
                    self.run.active = false;
                    self.code = code;
                }
                _ => {}
            }
        }
    }

    fn receive(&mut self) {
        while let Ok(loaded) = self.receiver.try_recv() {
            match loaded {
                Loaded::Commits(commits) => {
                    self.commits = commits;
                    self.loading = false;
                    // On the newest commit; with nothing new that is the one that runs
                    self.commit_list
                        .select((self.rows().count() > 0).then_some(0));
                }
                Loaded::Generations(generations) => {
                    self.generations = generations;
                    self.generation_list
                        .select((!self.generations.is_empty()).then_some(0));
                }
                Loaded::Details(subject, lines) => {
                    if self.selected().as_ref() == Some(&subject) {
                        self.details = lines;
                        self.shown = Some(subject);
                        self.scroll = 0;
                    }
                }
            }
        }
    }

    /// What time does by itself: the details of a selection that rests, and an update that
    /// never started or went away without a word
    fn watch(&mut self, id: &str) {
        let selected = self.selected();
        if selected != self.shown && self.wanted.as_ref().map(|(s, _)| s) != selected.as_ref() {
            self.wanted = selected.map(|subject| (subject, Instant::now()));
        }
        if let Some((subject, since)) = &self.wanted
            && since.elapsed() >= REST
            && self.shown.as_ref() != Some(subject)
        {
            let (subject, sender) = (subject.clone(), self.sender.clone());
            let (dir, tool) = (self.history.clone(), self.generations_tool.clone());
            // Asked once: the same selection is not fetched again while it is on its way
            self.wanted = Some((subject.clone(), Instant::now() + Duration::from_secs(3600)));
            std::thread::spawn(move || {
                let lines = match &subject {
                    Subject::Commit(rev) => history::commit_details(&dir, rev),
                    Subject::Generation(number) => data::generation_details(&tool, *number),
                };
                let _ = sender.send(Loaded::Details(subject, lines));
            });
        }

        if self
            .run
            .starting
            .is_some_and(|since| since.elapsed() >= PATIENCE)
        {
            self.run = Run::default();
            self.dashboard = false;
            self.note = "The update did not start.".into();
        }
        if self.run.active {
            if self.locked() {
                self.run.alone = None;
            } else if self.run.alone.get_or_insert_with(Instant::now).elapsed() >= PATIENCE {
                self.run.active = false;
                self.run.state.end = Some((
                    1,
                    "The update went away without saying how it ended.".into(),
                ));
                self.code = 1;
            }
        }
        // An update that just ended changed where the machine stands
        if let Some((code, _)) = &self.run.state.end
            && !self.run.settled
        {
            self.run.settled = true;
            if *code == 0 || *code == 7 {
                self.shown = None;
                self.load(id);
            }
            if let Some(check) = &self.check_unit
                && !self.root
            {
                run::quiet("systemctl", &["--user", "start", "--no-block", check]);
            }
        }
    }

    /// False to leave
    fn key(
        &mut self,
        key: KeyEvent,
        terminal: &mut DefaultTerminal,
        id: &str,
    ) -> std::io::Result<bool> {
        self.note.clear();
        if key.code == KeyCode::Char('c') && key.modifiers.contains(KeyModifiers::CONTROL) {
            return Ok(false);
        }
        if let Some(question) = self.question.take() {
            if matches!(key.code, KeyCode::Char('y') | KeyCode::Enter) {
                self.answer(question, terminal, id)?;
            }
            return Ok(true);
        }
        if self.dashboard {
            match key.code {
                KeyCode::Enter | KeyCode::Esc if self.run.state.over() => {
                    self.dashboard = false;
                    self.whole_log = false;
                }
                // Closing never stops an update: it goes on, and is shown when this opens again
                KeyCode::Char('q') | KeyCode::Esc => return Ok(false),
                KeyCode::Char('l') => self.whole_log = !self.whole_log,
                KeyCode::Char('x') if self.run.active => self.question = Some(Question::Stop),
                _ => {}
            }
            return Ok(true);
        }
        match key.code {
            KeyCode::Char('q') | KeyCode::Esc => return Ok(false),
            KeyCode::Tab | KeyCode::BackTab | KeyCode::Left | KeyCode::Right => {
                self.panel = match self.panel {
                    Panel::Commits => Panel::Generations,
                    Panel::Generations => Panel::Commits,
                };
            }
            KeyCode::Char('1') => self.panel = Panel::Commits,
            KeyCode::Char('2') => self.panel = Panel::Generations,
            KeyCode::Down | KeyCode::Char('j') => self.step(1),
            KeyCode::Up | KeyCode::Char('k') => self.step(-1),
            KeyCode::Home | KeyCode::Char('g') => self.step(isize::MIN),
            KeyCode::End | KeyCode::Char('G') => self.step(isize::MAX),
            KeyCode::PageDown => self.scroll = self.scroll.saturating_add(10),
            KeyCode::PageUp => self.scroll = self.scroll.saturating_sub(10),
            KeyCode::Char('r') => self.load(id),
            KeyCode::Char('u') => {
                // Known to be on the newest commit: the lists are read and the source answered
                let newest = self.source.is_some()
                    && !self.loading
                    && !self.commits.offline
                    && self.commits.new.is_empty();
                if newest {
                    self.note = "Already on the newest commit.".into();
                } else {
                    self.question = Some(Question::Update(None));
                }
            }
            KeyCode::Enter => match self.panel {
                Panel::Commits => match self.commit() {
                    Some(commit) if self.runs(commit) => {
                        self.note = "This is the commit the system runs.".into();
                    }
                    Some(commit) => self.question = Some(Question::Update(Some(commit.clone()))),
                    None => {}
                },
                Panel::Generations => match self.generation() {
                    Some(generation) if generation.current => {
                        self.note = "This is the version that runs.".into();
                    }
                    Some(generation) => self.question = Some(Question::Switch(generation.number)),
                    None => {}
                },
            },
            KeyCode::Char('c') if self.panel == Panel::Generations => {
                self.question = Some(Question::Clean);
            }
            _ => {}
        }
        Ok(true)
    }

    fn step(&mut self, by: isize) {
        let (list, count) = match self.panel {
            Panel::Commits => (
                &mut self.commit_list,
                self.commits.new.len() + self.commits.old.len(),
            ),
            Panel::Generations => (&mut self.generation_list, self.generations.len()),
        };
        if count == 0 {
            return;
        }
        let at = list.selected().unwrap_or_default() as isize;
        list.select(Some(
            at.saturating_add(by).clamp(0, count as isize - 1) as usize
        ));
    }

    fn answer(
        &mut self,
        question: Question,
        terminal: &mut DefaultTerminal,
        id: &str,
    ) -> std::io::Result<()> {
        match question {
            Question::Update(commit) => {
                let unit = match &commit {
                    Some(commit) => format!("{}@{}.service", self.unit, commit.rev),
                    None => format!("{}.service", self.unit),
                };
                if self.systemctl(terminal, &["start", "--no-block", &unit])? {
                    self.run = Run {
                        starting: Some(Instant::now()),
                        ..Run::default()
                    };
                    self.dashboard = true;
                } else {
                    self.note = "The update was not started.".into();
                }
            }
            Question::Stop => {
                let (plain, named) = (
                    format!("{}.service", self.unit),
                    format!("{}@*.service", self.unit),
                );
                if !self.systemctl(terminal, &["stop", "--no-block", &plain, &named])? {
                    self.note = "The update was not stopped.".into();
                }
            }
            Question::Switch(number) => {
                self.outside(terminal, &["switch", &number.to_string()])?;
                self.shown = None;
                self.load(id);
            }
            Question::Clean => {
                self.outside(terminal, &["clean"])?;
                self.shown = None;
                self.load(id);
            }
        }
        Ok(())
    }

    /// Starts or stops the service. Root may; everyone else is asked for the password, by
    /// the desktop in its own window or here in the terminal, which the interface leaves
    /// for that.
    fn systemctl(&self, terminal: &mut DefaultTerminal, args: &[&str]) -> std::io::Result<bool> {
        if self.root {
            return Ok(run::quiet("systemctl", args));
        }
        ratatui::restore();
        println!("The password is asked for now.");
        let done = run::ok("systemctl", args);
        *terminal = ratatui::try_init()?;
        terminal.clear()?;
        Ok(done)
    }

    /// Runs the generations tool in the terminal, where what it does can be read, and
    /// comes back at a key
    fn outside(&self, terminal: &mut DefaultTerminal, args: &[&str]) -> std::io::Result<()> {
        ratatui::restore();
        let mut command = if self.root {
            Command::new(&self.generations_tool)
        } else {
            let mut command = Command::new("pkexec");
            command.arg(&self.generations_tool);
            command
        };
        let done = command
            .args(args)
            .status()
            .is_ok_and(|status| status.success());
        println!();
        println!(
            "{} Enter goes back.",
            if done { "Done." } else { "That did not work." }
        );
        let mut line = String::new();
        let _ = std::io::stdin().read_line(&mut line);
        *terminal = ratatui::try_init()?;
        terminal.clear()?;
        Ok(())
    }
}

impl Run {
    /// An update the service just began to tell about
    fn fresh() -> Run {
        Run {
            active: true,
            state: State {
                kind: Kind::Update,
                ..State::default()
            },
            ..Run::default()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::events::{Progress, Stage};
    use ratatui::Terminal;
    use ratatui::backend::TestBackend;

    fn commit(rev: &str, date: &str, subject: &str) -> Commit {
        Commit {
            rev: rev.repeat(40),
            date: date.into(),
            subject: subject.into(),
        }
    }

    /// The interface of a machine on commit `c`, with two newer commits and three versions
    fn app() -> App {
        let (sender, receiver) = mpsc::channel();
        let machine = Machine {
            config_dir: PathBuf::from("/etc/nixos"),
            attr: "strix".into(),
            lock_file: PathBuf::from("/nonexistent/rebuild.lock"),
        };
        let generation = |number, date: &str, version: &str, current| Generation {
            number,
            date: date.into(),
            version: version.into(),
            kernel: "6.18.2".into(),
            current,
        };
        let mut app = App {
            palette: Palette::load("nothing"),
            name: "strix-update".into(),
            unit: "strix-update".into(),
            generations_tool: "strix-generations".into(),
            check_unit: None,
            lock_file: machine.lock_file.clone(),
            root: true,
            machine,
            source: Some(Source {
                owner: "liviosysctl".into(),
                repo: "strixos".into(),
                branch: "main".into(),
                rev: "c".repeat(40),
                flake: "github:liviosysctl/strixos".into(),
                mirror: None,
            }),
            history: PathBuf::new(),
            commits: Commits {
                new: vec![
                    commit(
                        "a",
                        "Dec 07",
                        "fix(link): type on the layout of the desktop's keyboard",
                    ),
                    commit("b", "Dec 07", "build(nix): update StrixUI"),
                ],
                old: vec![
                    commit(
                        "c",
                        "Dec 04",
                        "feat(shell): show the phone in the bar and in Settings",
                    ),
                    commit(
                        "d",
                        "Dec 04",
                        "feat(link): connect the desktop to the Strix app",
                    ),
                ],
                offline: false,
            },
            loading: false,
            generations: vec![
                generation(142, "2026-12-04 12:40:11", "0.10.0", true),
                generation(141, "2026-11-30 09:10:00", "0.9.0", false),
                generation(140, "2026-11-29 18:02:44", "0.9.0", false),
            ],
            panel: Panel::Commits,
            commit_list: ListState::default().with_selected(Some(0)),
            generation_list: ListState::default().with_selected(Some(0)),
            details: vec![
                "Liviosysctl, 2026-12-07 14:06".into(),
                String::new(),
                "fix(link): type on the layout of the desktop's keyboard".into(),
                String::new(),
                "Changed files (2):".into(),
                "M  packages/link/src/service/input.rs".into(),
                "A  packages/link/src/service/layout.rs".into(),
            ],
            shown: Some(Subject::Commit("a".repeat(40))),
            wanted: None,
            scroll: 0,
            follower: Follower::new(PathBuf::from("/nonexistent/update.events")),
            run: Run::default(),
            dashboard: false,
            whole_log: false,
            question: None,
            note: String::new(),
            code: 0,
            sender,
            receiver,
        };
        app.follow();
        app
    }

    /// What the interface draws, as lines of text
    fn screen(app: &mut App) -> String {
        let mut terminal = Terminal::new(TestBackend::new(110, 28)).unwrap();
        terminal.draw(|frame| draw::draw(frame, app)).unwrap();
        let buffer = terminal.backend().buffer();
        let mut text = String::new();
        for y in 0..buffer.area.height {
            for x in 0..buffer.area.width {
                text.push_str(buffer[(x, y)].symbol());
            }
            text.push('\n');
        }
        println!("{text}");
        text
    }

    #[test]
    fn the_overview_says_where_the_system_is_and_where_it_can_go() {
        let mut app = app();
        let text = screen(&mut app);
        assert!(text.contains("on ccccccc, version 142"));
        assert!(text.contains("2 new, newest aaaaaaa"));
        assert!(text.contains("+ aaaaaaa Dec 07"));
        assert!(text.contains("= ccccccc Dec 04  running: feat(shell)"));
        assert!(text.contains("0.10.0  (running)"));
        assert!(text.contains("A  packages/link/src/service/layout.rs"));
        assert!(text.contains("update to the newest"));

        app.panel = Panel::Generations;
        app.shown = None;
        let text = screen(&mut app);
        assert!(text.contains("switch to this version"));
        assert!(text.contains("Version 142: what it changed"));
    }

    #[test]
    fn a_question_comes_before_anything_is_done() {
        let mut app = app();
        app.step(1);
        app.question = Some(Question::Update(app.commit().cloned()));
        let text = screen(&mut app);
        assert!(text.contains("Update to bbbbbbb (build(nix): update StrixUI)?"));
        assert!(text.contains(" y yes"));
    }

    #[test]
    fn an_update_started_elsewhere_is_shown() {
        use crate::events::Sink;
        let dir = crate::scratch::Scratch::new().unwrap();
        let path = dir.path().join("update.events");
        let begin = || {
            Sink::create(&path).unwrap().send(&Event::Start {
                run: "1".into(),
                kind: Kind::Update,
                subject: String::new(),
                at: 0,
            });
        };
        let mut app = app();
        app.follower = Follower::new(path.clone());

        // Nothing holds the lock: that one is history
        begin();
        app.attach();
        assert!(!app.dashboard && !app.run.active);

        // The bar starts one while the overview stands here
        begin();
        app.follow();
        assert!(app.dashboard && app.run.active);
    }

    #[test]
    fn the_dashboard_follows_an_update() {
        let mut app = app();
        app.dashboard = true;
        app.run = Run::fresh();
        app.run.state.target = Some(("c".repeat(40), "a".repeat(40)));
        app.run.state.stages = vec![Stage::Fetch, Stage::Build];
        app.run.state.progress = Progress {
            built: 12,
            builds: 31,
            fetched: 200,
            fetches: 319,
            bytes: 1_288_490_188,
            total_bytes: 2_040_109_465,
            running: vec!["quickshell-0.3.2".into(), "strix-shell".into()],
        };
        app.run.log = vec!["quickshell-0.3.2> [ 42%] Building CXX object".into()];
        let text = screen(&mut app);
        assert!(text.contains("[-] Fetch the themes"));
        assert!(text.contains("[x] Fetch the new version"));
        assert!(text.contains("[>] Download and build"));
        assert!(text.contains("[ ] Switch to it"));
        assert!(text.contains("ccccccc to aaaaaaa"));
        assert!(text.contains("built 12 of 31   fetched 200 of 319"));
        assert!(text.contains("1.2 GiB of 1.9 GiB"));
        assert!(text.contains("Working on: 2"));
        assert!(text.contains("stop the update"));

        app.run.active = false;
        app.run.state.end = Some((
            3,
            "Update failed, the previous version stays active.".into(),
        ));
        let text = screen(&mut app);
        assert!(text.contains("[!] Download and build"));
        assert!(text.contains("Failed (3)."));
        assert!(text.contains("the previous version stays active"));
        assert!(text.contains("back to the overview"));

        app.run
            .state
            .stages
            .extend([Stage::Switch, Stage::Check, Stage::Firmware]);
        app.run.state.end = Some((0, String::new()));
        let text = screen(&mut app);
        assert!(text.contains("[x] Look for firmware"));
        assert!(text.contains("Done."));
        assert!(text.contains("The system is on aaaaaaa now."));
    }
}
