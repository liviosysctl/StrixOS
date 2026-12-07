//! How the interface looks. The overview: a line that says where the system is and where it
//! can go, the commits and the installed versions as lists on the left, the details of the
//! selected one on the right. The dashboard while an update runs: its steps, how far the
//! build is, what it works on, and the end of its log. The last line always names the keys.

use super::data::short;
use super::{App, Panel, Question, Subject};
use crate::events::Stage;
use ratatui::Frame;
use ratatui::layout::{Constraint, Layout, Rect};
use ratatui::style::{Modifier, Style};
use ratatui::text::{Line, Span};
use ratatui::widgets::{Block, Clear, Gauge, List, ListItem, Paragraph, Wrap};

pub fn draw(frame: &mut Frame, app: &mut App) {
    let [head, body, foot] = Layout::vertical([
        Constraint::Length(1),
        Constraint::Min(0),
        Constraint::Length(1),
    ])
    .areas(frame.area());
    frame.render_widget(Paragraph::new(header(app)), head);
    if app.dashboard {
        dashboard(frame, app, body);
    } else {
        overview(frame, app, body);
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

/// Where the system is and where it can go
fn header(app: &App) -> Line<'static> {
    let palette = &app.palette;
    let strong = Style::new().fg(palette.text).add_modifier(Modifier::BOLD);
    let muted = Style::new().fg(palette.muted);
    let accent = Style::new().fg(palette.accent);
    let mut line = vec![Span::styled(format!(" {} ", app.name), strong)];
    let Some(source) = &app.source else {
        line.push(Span::styled(
            "this machine does not follow a branch on GitHub",
            muted,
        ));
        return Line::from(line);
    };
    line.push(Span::styled(
        format!(" on {}", short(&source.rev)),
        Style::new().fg(palette.text),
    ));
    if let Some(generation) = app.generations.iter().find(|generation| generation.current) {
        line.push(Span::styled(
            format!(", version {}", generation.number),
            muted,
        ));
    }
    line.push(Span::styled(
        format!("   {}/{} {}: ", source.owner, source.repo, source.branch),
        muted,
    ));
    line.push(match (app.loading, app.commits.new.first()) {
        (true, _) => Span::styled("looking for new commits", muted),
        (false, Some(newest)) => Span::styled(
            format!("{} new, newest {}", app.commits.new.len(), newest.short()),
            accent,
        ),
        (false, None) => Span::styled("up to date", muted),
    });
    if app.commits.offline && !app.loading {
        line.push(Span::styled(
            "  (GitHub was not reached)",
            Style::new().fg(palette.warning),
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
    let keys: &[(&str, &str)] = if app.question.is_some() {
        &[("y", "yes"), ("n", "no")]
    } else if app.dashboard {
        match (app.run.end.is_some(), app.whole_log) {
            (true, false) => &[
                ("enter", "back to the overview"),
                ("l", "whole log"),
                ("q", "quit"),
            ],
            (true, true) => &[
                ("enter", "back to the overview"),
                ("l", "dashboard"),
                ("q", "quit"),
            ],
            (false, false) => &[
                ("x", "stop the update"),
                ("l", "whole log"),
                ("q", "close, the update goes on"),
            ],
            (false, true) => &[
                ("x", "stop the update"),
                ("l", "dashboard"),
                ("q", "close, the update goes on"),
            ],
        }
    } else {
        match app.panel {
            Panel::Commits => &[
                ("u", "update to the newest"),
                ("enter", "update to this commit"),
                ("tab", "versions"),
                ("pgdn", "more details"),
                ("r", "reload"),
                ("q", "quit"),
            ],
            Panel::Generations => &[
                ("enter", "switch to this version"),
                ("c", "clean up old ones"),
                ("tab", "commits"),
                ("pgdn", "more details"),
                ("r", "reload"),
                ("q", "quit"),
            ],
        }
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

fn overview(frame: &mut Frame, app: &mut App, area: Rect) {
    let [left, right] =
        Layout::horizontal([Constraint::Percentage(45), Constraint::Percentage(55)]).areas(area);
    let [top, bottom] =
        Layout::vertical([Constraint::Percentage(60), Constraint::Percentage(40)]).areas(left);
    let palette = &app.palette;
    let text = Style::new().fg(palette.text);
    let muted = Style::new().fg(palette.muted);
    let accent = Style::new().fg(palette.accent);
    let chosen = |focused: bool| {
        if focused {
            Style::new().fg(palette.on_accent).bg(palette.accent)
        } else {
            Style::new().add_modifier(Modifier::BOLD)
        }
    };

    // The commits: new ones marked, then the one that runs, then the ones before it
    let new = app.commits.new.len();
    let commits: Vec<ListItem> = app
        .rows()
        .enumerate()
        .map(|(at, commit)| {
            let (mark, style) = match at {
                at if at < new => ("+", accent),
                at if at == new => ("=", text.add_modifier(Modifier::BOLD)),
                _ => (" ", muted),
            };
            let here = if at == new { "running: " } else { "" };
            ListItem::new(Line::from(vec![
                Span::styled(format!("{mark} {} ", commit.short()), style),
                Span::styled(format!("{}  ", commit.date), muted),
                Span::styled(
                    format!("{here}{}", commit.subject),
                    if at > new { muted } else { text },
                ),
            ]))
        })
        .collect();
    let title = match (app.loading, new) {
        (true, _) => "1 Commits".to_string(),
        (false, 0) => "1 Commits: nothing new".to_string(),
        (false, new) => format!("1 Commits: {new} new"),
    };
    let focused = app.panel == Panel::Commits;
    let list = List::new(commits)
        .block(block(app, title, focused))
        .highlight_style(chosen(focused));
    frame.render_stateful_widget(list, top, &mut app.commit_list);

    let versions: Vec<ListItem> = app
        .generations
        .iter()
        .map(|generation| {
            let style = if generation.current {
                text.add_modifier(Modifier::BOLD)
            } else {
                muted
            };
            let mark = if generation.current { "=" } else { " " };
            let here = if generation.current {
                "  (running)"
            } else {
                ""
            };
            ListItem::new(Line::from(vec![
                Span::styled(format!("{mark} {:>4}  ", generation.number), style),
                Span::styled(
                    format!(
                        "{}  ",
                        generation.date.get(..16).unwrap_or(&generation.date)
                    ),
                    muted,
                ),
                Span::styled(format!("{}{here}", generation.version), style),
            ]))
        })
        .collect();
    let focused = app.panel == Panel::Generations;
    let title = format!("2 Versions installed: {}", app.generations.len());
    let list = List::new(versions)
        .block(block(app, title, focused))
        .highlight_style(chosen(focused));
    frame.render_stateful_widget(list, bottom, &mut app.generation_list);

    let title = match app.selected() {
        Some(Subject::Commit(rev)) => format!("Commit {}", short(&rev)),
        Some(Subject::Generation(number)) => format!("Version {number}: what it changed"),
        None => "Details".to_string(),
    };
    let lines: Vec<Line> = if app.shown == app.selected() {
        app.details
            .iter()
            .map(|line| Line::styled(line.clone(), text))
            .collect()
    } else {
        vec![Line::styled("...", muted)]
    };
    let details = Paragraph::new(lines)
        .block(block(app, title, false))
        .wrap(Wrap { trim: false })
        .scroll((app.scroll, 0));
    frame.render_widget(details, right);
}

fn dashboard(frame: &mut Frame, app: &App, area: Rect) {
    let palette = &app.palette;
    let text = Style::new().fg(palette.text);
    let muted = Style::new().fg(palette.muted);
    let accent = Style::new().fg(palette.accent);
    let run = &app.run;

    let tail = |height: u16| -> Vec<Line> {
        let from = run.log.len().saturating_sub(height as usize);
        run.log[from..]
            .iter()
            .map(|line| Line::styled(line.clone(), muted))
            .collect()
    };
    if app.whole_log {
        let log = Paragraph::new(tail(area.height.saturating_sub(2))).block(block(
            app,
            format!("Log: {} lines", run.log.len()),
            true,
        ));
        frame.render_widget(log, area);
        return;
    }

    let [upper, log_area] =
        Layout::vertical([Constraint::Length(10), Constraint::Min(3)]).areas(area);
    let [left, right] =
        Layout::horizontal([Constraint::Length(34), Constraint::Min(20)]).areas(upper);
    let [build_area, now_area] =
        Layout::vertical([Constraint::Length(5), Constraint::Min(3)]).areas(right);

    // The steps, and how the update stands
    let current = run.stages.last().copied();
    let reached = Stage::ALL.iter().position(|stage| Some(*stage) == current);
    let mut steps: Vec<Line> = Stage::ALL
        .into_iter()
        .enumerate()
        .map(|(at, stage)| {
            let seen = run.stages.contains(&stage);
            let (mark, style) = match (&run.end, seen, Some(stage) == current) {
                (Some((0, _)), true, _) | (_, true, false) => ("[x]", text),
                (Some(_), true, true) => ("[!]", Style::new().fg(palette.error)),
                (None, true, true) => ("[>]", accent.add_modifier(Modifier::BOLD)),
                // A step this update had no need for
                (Some((0, _)), false, _) => ("[-]", muted),
                (_, false, _) if reached.is_some_and(|reached| at < reached) => ("[-]", muted),
                (_, false, _) => ("[ ]", muted),
            };
            Line::styled(format!(" {mark} {}", stage.title()), style)
        })
        .collect();
    steps.push(Line::default());
    steps.push(match (&run.end, &run.target) {
        (Some((0, _)), _) => Line::styled(" Done.", accent.add_modifier(Modifier::BOLD)),
        (Some((7, _)), _) => Line::styled(
            " Went back to the version before.",
            Style::new().fg(palette.warning),
        ),
        (Some((130, _)), _) => Line::styled(" Stopped.", Style::new().fg(palette.warning)),
        (Some((code, _)), _) => {
            Line::styled(format!(" Failed ({code})."), Style::new().fg(palette.error))
        }
        (None, Some((from, to))) => {
            Line::styled(format!(" {} to {}", short(from), short(to)), muted)
        }
        (None, None) if run.starting.is_some() => Line::styled(" Starting...", muted),
        (None, None) => Line::default(),
    });
    frame.render_widget(
        Paragraph::new(steps).block(block(app, "Update".into(), true)),
        left,
    );

    // How far the build is
    let progress = &run.progress;
    let (done, all) = (
        progress.built + progress.fetched,
        progress.builds + progress.fetches,
    );
    let ratio = if all == 0 {
        0.0
    } else {
        (done as f64 / all as f64).clamp(0.0, 1.0)
    };
    let build = block(app, "Build".into(), false);
    let inner = build.inner(build_area);
    frame.render_widget(build, build_area);
    let [bar, counts, bytes] = Layout::vertical([Constraint::Length(1); 3]).areas(inner);
    frame.render_widget(
        Gauge::default()
            .gauge_style(Style::new().fg(palette.accent))
            .label(Span::styled(format!("{:.0} %", ratio * 100.0), text))
            .ratio(ratio),
        bar,
    );
    let counted = format!(
        " built {} of {}   fetched {} of {}",
        progress.built, progress.builds, progress.fetched, progress.fetches
    );
    frame.render_widget(Paragraph::new(Line::styled(counted, text)), counts);
    let fetched = format!(
        " {} of {}",
        size(progress.bytes),
        size(progress.total_bytes.max(progress.bytes))
    );
    frame.render_widget(Paragraph::new(Line::styled(fetched, muted)), bytes);

    let now: Vec<Line> = match (&run.end, &run.target) {
        (Some((_, message)), _) if !message.is_empty() => {
            vec![Line::styled(format!(" {message}"), text)]
        }
        (Some((0, _)), Some((from, to))) if from == to => {
            vec![Line::styled(format!(" Already on {}.", short(to)), text)]
        }
        (Some((0, _)), Some((_, to))) => {
            vec![Line::styled(
                format!(" The system is on {} now.", short(to)),
                text,
            )]
        }
        (Some(_), _) => Vec::new(),
        (None, _) => progress
            .running
            .iter()
            .map(|name| Line::styled(format!(" {name}"), text))
            .collect(),
    };
    let title = if run.end.is_some() {
        "Result".to_string()
    } else {
        format!("Working on: {}", progress.running.len())
    };
    frame.render_widget(
        Paragraph::new(now)
            .block(block(app, title, false))
            .wrap(Wrap { trim: false }),
        now_area,
    );

    let log = Paragraph::new(tail(log_area.height.saturating_sub(2))).block(block(
        app,
        "Log".into(),
        false,
    ));
    frame.render_widget(log, log_area);
}

/// A question in the middle of the screen
fn ask(frame: &mut Frame, app: &App, question: &Question) {
    let palette = &app.palette;
    let words = match question {
        Question::Update(Some(commit)) => {
            format!("Update to {} ({})?", commit.short(), commit.subject)
        }
        Question::Update(None) => match app.commits.new.first() {
            Some(newest) => format!("Update to the newest commit, {}?", newest.short()),
            None => "Update to the newest commit?".to_string(),
        },
        Question::Switch(number) => {
            format!("Switch to version {number}, now and for the next start?")
        }
        Question::Clean => {
            "Keep the last five versions and free the space of the rest?".to_string()
        }
        Question::Stop => "Stop the update? The version that runs stays.".to_string(),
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

/// A number of bytes as one reads it
fn size(bytes: u64) -> String {
    const MIB: f64 = 1024.0 * 1024.0;
    let mib = bytes as f64 / MIB;
    if mib >= 1024.0 {
        format!("{:.1} GiB", mib / 1024.0)
    } else {
        format!("{mib:.0} MiB")
    }
}
