//! The interface of the store in the terminal, in the manner of the update's: a line that says
//! what list is searched, the line to type in, the packages that fit on the left and the details
//! of the selected one on the right. The last line always names the keys.
//!
//! The interface itself changes nothing and needs no root. Installing and removing is the apps
//! tool, run in the terminal where what it does can be read; it asks for the password.

use super::index::{self, Index, Package};
use super::{Places, installed, refresh};
use crate::machine::{Machine, setting};
use crate::tui::palette::Palette;
use crate::{Call, Outcome};
use ratatui::crossterm::event::{self, KeyCode, KeyEvent, KeyEventKind, KeyModifiers};
use ratatui::layout::{Constraint, Layout, Position, Rect};
use ratatui::style::{Modifier, Style};
use ratatui::text::{Line, Span};
use ratatui::widgets::{Block, Clear, List, ListItem, ListState, Paragraph, Wrap};
use ratatui::{DefaultTerminal, Frame};
use std::collections::HashSet;
use std::process::Command;
use std::sync::mpsc::{self, Receiver, Sender};
use std::time::{Duration, SystemTime};

/// Hits shown for one search: more than fit on a screen, few enough to draw at once
const SHOWN: usize = 200;

/// What the interface asks before it does it
enum Question {
    Install(String),
    Remove(String),
}

/// What a helper thread brings back: the list, and when it was written
type Loaded = Result<(Index, SystemTime), String>;

/// What follows from a key
enum Step {
    Stay,
    Leave,
    /// Answered with yes: the apps tool runs in the terminal
    Do(Question),
}

struct App {
    palette: Palette,
    name: String,
    /// `<id>-apps`, as one types it, and the program behind it
    apps_name: String,
    apps_tool: String,
    root: bool,
    machine: Option<Machine>,
    places: Places,

    index: Option<Index>,
    written: Option<SystemTime>,
    /// Reading the list, or fetching it
    busy: Option<&'static str>,
    installed: HashSet<String>,

    query: String,
    /// The places of the hits among the packages of the index
    hits: Vec<usize>,
    list: ListState,
    question: Option<Question>,
    note: String,

    sender: Sender<Loaded>,
    receiver: Receiver<Loaded>,
}

pub fn run(call: &Call, places: Places) -> Outcome {
    let (sender, receiver) = mpsc::channel();
    let apps_name = format!("{}-apps", call.id);
    let machine = Machine::from_env().ok();
    let mut app = App {
        palette: Palette::load(&call.id),
        name: call.name.clone(),
        apps_tool: setting("APPS").unwrap_or_else(|| apps_name.clone()),
        apps_name,
        // SAFETY: geteuid has no preconditions and cannot fail
        root: unsafe { libc::geteuid() } == 0,
        installed: installed(machine.as_ref()),
        machine,
        places,
        index: None,
        written: None,
        busy: Some("reading the package list"),
        query: String::new(),
        hits: Vec::new(),
        list: ListState::default(),
        question: None,
        note: String::new(),
        sender,
        receiver,
    };
    let (sender, name, places) = (app.sender.clone(), call.name.clone(), app.places.clone());
    std::thread::spawn(move || {
        let _ = sender.send(places.load(&name));
    });

    let mut terminal = ratatui::try_init()?;
    let result = app.work(&mut terminal);
    ratatui::restore();
    result?;
    Ok(0)
}

impl App {
    fn work(&mut self, terminal: &mut DefaultTerminal) -> std::io::Result<()> {
        loop {
            self.receive();
            terminal.draw(|frame| draw(frame, self))?;
            if !event::poll(Duration::from_millis(100))? {
                continue;
            }
            let event::Event::Key(key) = event::read()? else {
                continue;
            };
            if key.kind != KeyEventKind::Press {
                continue;
            }
            match self.key(key) {
                Step::Stay => {}
                Step::Leave => return Ok(()),
                Step::Do(question) => self.answer(&question, terminal)?,
            }
        }
    }

    fn receive(&mut self) {
        while let Ok(loaded) = self.receiver.try_recv() {
            self.busy = None;
            match loaded {
                Ok((index, written)) => {
                    self.index = Some(index);
                    self.written = Some(written);
                    self.search();
                }
                // No list yet is no error to show in yellow: the body says what to do
                Err(why) if self.index.is_none() && why.starts_with("No package list") => {}
                Err(why) => self.note = why,
            }
        }
    }

    /// The hits for what stands in the search line; without text, what is installed
    fn search(&mut self) {
        self.hits = match &self.index {
            Some(index) => index::search(index, &self.query, &self.installed, SHOWN)
                .iter()
                .map(|hit| hit.at)
                .collect(),
            None => Vec::new(),
        };
        self.list.select((!self.hits.is_empty()).then_some(0));
    }

    fn package(&self) -> Option<&Package> {
        let at = *self.hits.get(self.list.selected()?)?;
        self.index.as_ref()?.packages.get(at)
    }

    /// Fetches the list of the channel in the background
    fn fetch(&mut self) {
        if self.busy.is_some() {
            return;
        }
        self.busy = Some("fetching the package list");
        let (sender, places) = (self.sender.clone(), self.places.clone());
        std::thread::spawn(move || {
            let fetched = refresh(&places).map(|(index, _)| (index, SystemTime::now()));
            let _ = sender.send(fetched);
        });
    }

    fn key(&mut self, key: KeyEvent) -> Step {
        self.note.clear();
        let control = key.modifiers.contains(KeyModifiers::CONTROL);
        if control && matches!(key.code, KeyCode::Char('c' | 'q')) {
            return Step::Leave;
        }
        if let Some(question) = self.question.take() {
            return if matches!(key.code, KeyCode::Char('y') | KeyCode::Enter) {
                Step::Do(question)
            } else {
                Step::Stay
            };
        }
        match key.code {
            KeyCode::Esc if self.query.is_empty() => return Step::Leave,
            KeyCode::Esc => {
                self.query.clear();
                self.search();
            }
            KeyCode::Char('u') if control => {
                self.query.clear();
                self.search();
            }
            KeyCode::Char('r') if control => self.fetch(),
            KeyCode::Char(letter) if !control => {
                self.query.push(letter);
                self.search();
            }
            KeyCode::Backspace => {
                self.query.pop();
                self.search();
            }
            KeyCode::Down => self.step(1),
            KeyCode::Up => self.step(-1),
            KeyCode::PageDown => self.step(10),
            KeyCode::PageUp => self.step(-10),
            KeyCode::Home => self.step(isize::MIN),
            KeyCode::End => self.step(isize::MAX),
            KeyCode::Enter => match self.package() {
                Some(package) if self.installed.contains(&package.attr) => {
                    self.question = Some(Question::Remove(package.attr.clone()));
                }
                Some(package) => self.question = Some(Question::Install(package.attr.clone())),
                None => {}
            },
            _ => {}
        }
        Step::Stay
    }

    fn step(&mut self, by: isize) {
        if self.hits.is_empty() {
            return;
        }
        let at = self.list.selected().unwrap_or_default() as isize;
        let last = self.hits.len() as isize - 1;
        self.list
            .select(Some(at.saturating_add(by).clamp(0, last) as usize));
    }

    /// Runs the apps tool in the terminal, where what it does can be read, and comes back at a
    /// key. Root may; everyone else is asked for the password.
    fn answer(
        &mut self,
        question: &Question,
        terminal: &mut DefaultTerminal,
    ) -> std::io::Result<()> {
        let (verb, attr) = match question {
            Question::Install(attr) => ("add", attr),
            Question::Remove(attr) => ("remove", attr),
        };
        ratatui::restore();
        println!("{} {verb} {attr}", self.apps_name);
        let mut command = if self.root {
            Command::new(&self.apps_tool)
        } else {
            let mut command = Command::new("pkexec");
            command.arg(&self.apps_tool);
            command
        };
        let done = command
            .args([verb, attr])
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
        // What is installed changed; the selection stays on the package it was on
        let at = self.list.selected();
        self.installed = installed(self.machine.as_ref());
        self.search();
        if !self.query.is_empty() {
            self.list.select(at.filter(|at| *at < self.hits.len()));
        }
        Ok(())
    }
}

/// How long ago the list was written, in words
fn age(written: SystemTime, now: SystemTime) -> String {
    match now.duration_since(written).unwrap_or_default().as_secs() / 86400 {
        0 => "today".into(),
        1 => "yesterday".into(),
        days => format!("{days} days ago"),
    }
}

fn draw(frame: &mut Frame, app: &mut App) {
    let [head, search, body, foot] = Layout::vertical([
        Constraint::Length(1),
        Constraint::Length(3),
        Constraint::Min(0),
        Constraint::Length(1),
    ])
    .areas(frame.area());
    frame.render_widget(Paragraph::new(header(app)), head);

    let line = Line::from(vec![
        Span::styled(" ", Style::new()),
        Span::styled(app.query.clone(), Style::new().fg(app.palette.text)),
    ]);
    frame.render_widget(
        Paragraph::new(line).block(block(app, "Search nixpkgs".into(), true)),
        search,
    );
    if app.question.is_none() {
        let typed = app.query.chars().count() as u16;
        let column = (search.x + 2 + typed).min(search.right().saturating_sub(2));
        frame.set_cursor_position(Position::new(column, search.y + 1));
    }

    if app.index.is_some() {
        overview(frame, app, body);
    } else {
        empty(frame, app, body);
    }
    frame.render_widget(Paragraph::new(footer(app)), foot);
    if let Some(question) = &app.question {
        ask(frame, app, question);
    }
}

fn block<'a>(app: &App, title: String, focused: bool) -> Block<'a> {
    let color = if focused {
        app.palette.accent
    } else {
        app.palette.border
    };
    Block::bordered()
        .border_style(Style::new().fg(color))
        .title(Span::styled(format!(" {title} "), Style::new().fg(color)))
}

/// What list is searched and how old it is
fn header(app: &App) -> Line<'static> {
    let palette = &app.palette;
    let strong = Style::new().fg(palette.text).add_modifier(Modifier::BOLD);
    let muted = Style::new().fg(palette.muted);
    let mut line = vec![Span::styled(format!(" {} ", app.name), strong)];
    match (&app.index, app.written) {
        (Some(index), Some(written)) => {
            line.push(Span::styled(
                format!(" {} packages", index.packages.len()),
                Style::new().fg(palette.text),
            ));
            line.push(Span::styled(
                format!(", list fetched {}", age(written, SystemTime::now())),
                muted,
            ));
        }
        _ => line.push(Span::styled(" no package list yet", muted)),
    }
    if let Some(busy) = app.busy {
        line.push(Span::styled(
            format!("   {busy}"),
            Style::new().fg(palette.accent),
        ));
    }
    Line::from(line)
}

fn footer(app: &App) -> Line<'static> {
    let palette = &app.palette;
    if !app.note.is_empty() {
        return Line::from(Span::styled(
            format!(" {}", app.note),
            Style::new().fg(palette.warning),
        ));
    }
    let enter = match app.package() {
        Some(package) if app.installed.contains(&package.attr) => "remove it",
        _ => "install it",
    };
    let leave = if app.query.is_empty() {
        "quit"
    } else {
        "clear the search"
    };
    let keys: &[(&str, &str)] = if app.question.is_some() {
        &[("y", "yes"), ("n", "no")]
    } else if app.index.is_none() {
        &[("ctrl+r", "fetch the package list"), ("esc", "quit")]
    } else {
        &[
            ("type", "to search"),
            ("up/down", "choose"),
            ("enter", enter),
            ("ctrl+r", "fetch the list anew"),
            ("esc", leave),
        ]
    };
    let mut line = Vec::new();
    for (key, what) in keys {
        line.push(Span::styled(
            format!(" {key} "),
            Style::new().fg(palette.accent),
        ));
        line.push(Span::styled(
            format!("{what}  "),
            Style::new().fg(palette.muted),
        ));
    }
    Line::from(line)
}

/// Before there is a list: what to do
fn empty(frame: &mut Frame, app: &App, area: Rect) {
    let palette = &app.palette;
    let words = match app.busy {
        Some(busy) => format!("Wait a moment: {busy}."),
        None => "There is no package list on this machine yet. ctrl+r fetches the list of the \
                 channel (about 10 MB); after that it is kept fresh by itself."
            .to_string(),
    };
    let lines = vec![
        Line::default(),
        Line::styled(format!(" {words}"), Style::new().fg(palette.text)),
    ];
    frame.render_widget(
        Paragraph::new(lines)
            .wrap(Wrap { trim: false })
            .block(block(app, "Packages".into(), false)),
        area,
    );
}

fn overview(frame: &mut Frame, app: &mut App, area: Rect) {
    let [left, right] =
        Layout::horizontal([Constraint::Percentage(58), Constraint::Percentage(42)]).areas(area);
    let palette = &app.palette;
    let text = Style::new().fg(palette.text);
    let muted = Style::new().fg(palette.muted);
    let accent = Style::new().fg(palette.accent);
    let warning = Style::new().fg(palette.warning);
    let Some(index) = &app.index else {
        return;
    };

    // The hits: installed ones marked, then the attribute, the version and what it is
    let width = app
        .hits
        .iter()
        .map(|at| index.packages[*at].attr.chars().count())
        .max()
        .unwrap_or(0)
        .clamp(12, 30);
    let rows: Vec<ListItem> = app
        .hits
        .iter()
        .map(|at| {
            let package = &index.packages[*at];
            let here = app.installed.contains(&package.attr);
            let (mark, style) = if here {
                ("*", accent.add_modifier(Modifier::BOLD))
            } else {
                (" ", text)
            };
            let mut line = vec![
                Span::styled(format!("{mark} {:<width$} ", package.attr), style),
                Span::styled(format!("{:<10} ", clip(&package.version, 10)), muted),
            ];
            if package.unfree {
                line.push(Span::styled("unfree ", warning));
            }
            line.push(Span::styled(package.description.clone(), muted));
            ListItem::new(Line::from(line))
        })
        .collect();
    let title = match (app.query.is_empty(), app.hits.len()) {
        (true, 0) => format!("Installed with {}: nothing yet", app.apps_name),
        (true, count) => format!("Installed with {}: {count}", app.apps_name),
        (false, 0) => "Nothing fits".to_string(),
        (false, SHOWN) => format!("The best {SHOWN} that fit"),
        (false, count) => format!("{count} fit"),
    };
    let list = List::new(rows)
        .block(block(app, title, false))
        .highlight_style(Style::new().fg(palette.on_accent).bg(palette.accent));
    frame.render_stateful_widget(list, left, &mut app.list);

    let (title, lines) = match app.package() {
        Some(package) => (package.pname.clone(), details(app, package)),
        None if app.query.is_empty() => (
            "Details".to_string(),
            vec![
                Line::default(),
                Line::styled(" Type the name of an app, or what it does.", text),
                Line::default(),
                Line::styled(
                    format!(
                        " Without a search this list shows what was installed with {}.",
                        app.apps_name
                    ),
                    muted,
                ),
            ],
        ),
        None => ("Details".to_string(), Vec::new()),
    };
    let details = Paragraph::new(lines)
        .block(block(app, title, false))
        .wrap(Wrap { trim: false });
    frame.render_widget(details, right);
}

/// At most `width` letters of a word
fn clip(word: &str, width: usize) -> String {
    word.chars().take(width).collect()
}

/// What is known about the selected package, and what Enter does with it
fn details(app: &App, package: &Package) -> Vec<Line<'static>> {
    let palette = &app.palette;
    let text = Style::new().fg(palette.text);
    let muted = Style::new().fg(palette.muted);
    let here = app.installed.contains(&package.attr);
    let field = |name: &str, value: String, style: Style| {
        Line::from(vec![
            Span::styled(format!(" {name:<10}"), muted),
            Span::styled(value, style),
        ])
    };
    let mut lines = vec![
        Line::default(),
        Line::styled(
            format!(" {} {}", package.pname, package.version),
            text.add_modifier(Modifier::BOLD),
        ),
        Line::default(),
    ];
    if !package.description.is_empty() {
        lines.push(Line::styled(format!(" {}", package.description), text));
        lines.push(Line::default());
    }
    lines.push(field("Package", package.attr.clone(), text));
    lines.push(field("Version", package.version.clone(), text));
    if let Some(homepage) = &package.homepage {
        lines.push(field("Homepage", homepage.clone(), text));
    }
    lines.push(field(
        "License",
        if package.unfree {
            "unfree, allowed by its name".into()
        } else {
            "free".into()
        },
        if package.unfree {
            Style::new().fg(palette.warning)
        } else {
            text
        },
    ));
    lines.push(field(
        "State",
        if here {
            "installed".into()
        } else {
            "not installed".into()
        },
        if here {
            Style::new().fg(palette.accent)
        } else {
            text
        },
    ));
    lines.push(Line::default());
    lines.push(Line::styled(
        format!(
            " enter {}: {} {} {}",
            if here { "removes it" } else { "installs it" },
            app.apps_name,
            if here { "remove" } else { "add" },
            package.attr
        ),
        muted,
    ));
    lines
}

fn ask(frame: &mut Frame, app: &App, question: &Question) {
    let palette = &app.palette;
    let words = match question {
        Question::Install(attr) => format!("Install {attr}? The system is rebuilt with it."),
        Question::Remove(attr) => format!("Remove {attr}? The system is rebuilt without it."),
    };
    let area = frame.area();
    let width = (words.chars().count() as u16 + 6).clamp(30, area.width.max(30));
    let [_, row, _] = Layout::vertical([
        Constraint::Fill(1),
        Constraint::Length(5),
        Constraint::Fill(1),
    ])
    .areas(area);
    let [_, cell, _] = Layout::horizontal([
        Constraint::Fill(1),
        Constraint::Length(width),
        Constraint::Fill(1),
    ])
    .areas(row);
    frame.render_widget(Clear, cell);
    let lines = vec![
        Line::default(),
        Line::styled(format!(" {words}"), Style::new().fg(palette.text)),
    ];
    frame.render_widget(
        Paragraph::new(lines)
            .wrap(Wrap { trim: false })
            .block(block(app, "Sure?".into(), true)),
        cell,
    );
}

#[cfg(test)]
mod tests {
    use super::*;
    use ratatui::Terminal;
    use ratatui::backend::TestBackend;

    /// The interface over the list of the fixture, with gimp installed
    fn app() -> App {
        let (sender, receiver) = mpsc::channel();
        let mut app = App {
            palette: Palette::load("nothing"),
            name: "strix-store".into(),
            apps_name: "strix-apps".into(),
            apps_tool: "strix-apps".into(),
            root: true,
            machine: None,
            places: Places {
                system: None,
                user: None,
                root: true,
            },
            index: Some(index::tests::fixture()),
            written: Some(SystemTime::now() - Duration::from_secs(3 * 86400 + 60)),
            busy: None,
            installed: HashSet::from(["gimp".to_string()]),
            query: String::new(),
            hits: Vec::new(),
            list: ListState::default(),
            question: None,
            note: String::new(),
            sender,
            receiver,
        };
        app.search();
        app
    }

    fn press(app: &mut App, code: KeyCode) -> Step {
        app.key(KeyEvent::new(code, KeyModifiers::NONE))
    }

    fn typed(app: &mut App, text: &str) {
        for letter in text.chars() {
            press(app, KeyCode::Char(letter));
        }
    }

    /// What the interface draws, as lines of text
    fn screen(app: &mut App) -> String {
        let mut terminal = Terminal::new(TestBackend::new(120, 24)).unwrap();
        terminal.draw(|frame| draw(frame, app)).unwrap();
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
    fn without_a_search_it_shows_what_is_installed() {
        let mut app = app();
        let text = screen(&mut app);
        assert!(text.contains("strix-store  7 packages, list fetched 3 days ago"));
        assert!(text.contains("Installed with strix-apps: 1"));
        assert!(text.contains("* gimp"));
        assert!(text.contains("State     installed"));
        assert!(text.contains("enter removes it: strix-apps remove gimp"));
        assert!(text.contains(" enter remove it"));
        assert!(text.contains(" esc quit"));
    }

    #[test]
    fn typing_searches_and_the_details_follow_the_selection() {
        let mut app = app();
        typed(&mut app, "firefox");
        let text = screen(&mut app);
        assert!(text.contains("2 fit"));
        assert!(text.contains("  firefox "));
        assert!(text.contains("Homepage  https://www.mozilla.org/firefox/"));
        assert!(text.contains("enter installs it: strix-apps add firefox"));
        assert!(text.contains(" esc clear the search"));

        press(&mut app, KeyCode::Down);
        assert_eq!(app.package().unwrap().attr, "firefox-esr");
        // The list ends where it ends
        press(&mut app, KeyCode::Down);
        assert_eq!(app.package().unwrap().attr, "firefox-esr");

        typed(&mut app, "zzz");
        let text = screen(&mut app);
        assert!(text.contains("Nothing fits"));
        assert!(app.package().is_none());
    }

    #[test]
    fn an_unfree_package_says_so() {
        let mut app = app();
        typed(&mut app, "spotify");
        let text = screen(&mut app);
        assert!(text.contains("unfree "));
        assert!(text.contains("License   unfree, allowed by its name"));
    }

    #[test]
    fn a_question_comes_before_anything_is_done() {
        let mut app = app();
        typed(&mut app, "firefox");
        press(&mut app, KeyCode::Enter);
        let text = screen(&mut app);
        assert!(text.contains("Install firefox? The system is rebuilt with it."));
        assert!(text.contains(" y yes"));

        // Anything but yes takes the question away and does nothing
        assert!(matches!(press(&mut app, KeyCode::Char('n')), Step::Stay));
        assert!(app.question.is_none());
        assert_eq!(app.query, "firefox");

        let mut app = self::app();
        press(&mut app, KeyCode::Enter);
        let text = screen(&mut app);
        assert!(text.contains("Remove gimp? The system is rebuilt without it."));
        let Step::Do(Question::Remove(attr)) = press(&mut app, KeyCode::Char('y')) else {
            panic!("yes removes it");
        };
        assert_eq!(attr, "gimp");
    }

    #[test]
    fn escape_clears_the_search_first_and_leaves_then() {
        let mut app = app();
        typed(&mut app, "kate");
        press(&mut app, KeyCode::Backspace);
        assert_eq!(app.query, "kat");
        assert!(matches!(press(&mut app, KeyCode::Esc), Step::Stay));
        assert_eq!(app.query, "");
        assert_eq!(app.package().unwrap().attr, "gimp");
        assert!(matches!(press(&mut app, KeyCode::Esc), Step::Leave));
        let quit = KeyEvent::new(KeyCode::Char('c'), KeyModifiers::CONTROL);
        assert!(matches!(app.key(quit), Step::Leave));
    }

    #[test]
    fn without_a_list_it_says_how_to_get_one() {
        let mut app = app();
        app.index = None;
        app.written = None;
        app.search();
        let text = screen(&mut app);
        assert!(text.contains("no package list yet"));
        assert!(text.contains("ctrl+r fetches the list"));
        assert!(text.contains(" ctrl+r fetch the package list"));

        app.busy = Some("fetching the package list");
        let text = screen(&mut app);
        assert!(text.contains("Wait a moment: fetching the package list."));
    }

    #[test]
    fn the_age_of_the_list_in_words() {
        let now = SystemTime::now();
        assert_eq!(age(now, now), "today");
        assert_eq!(age(now - Duration::from_secs(86400 + 5), now), "yesterday");
        assert_eq!(age(now - Duration::from_secs(9 * 86400), now), "9 days ago");
        // A clock that went back
        assert_eq!(age(now + Duration::from_secs(60), now), "today");
    }
}
