//! Every entry in memory, what fits a text, and the ranking.
//!
//! What fits: every word typed has to be there with its letters together (`fits`): at the
//! beginning of words of the title ("nl" for "Night light"), at the beginning of one with some
//! letters left out ("setings"), or three and more anywhere in one ("shot" in "Screenshot").
//! Letters that only stand somewhere in the right order are no hit. What ends the session or the
//! machine is stricter: there every word typed has to begin one of its own words. When nothing fits,
//! two letters may have changed places ("udpate"), and the text is tried with each pair swapped.
//!
//! Ranking: the fuzzy score of the title (nucleo-matcher, the matcher of the Helix editor), an
//! exact title counts extra, and so does one that begins with the text; an entry found only by its
//! place or extra words counts half. What an app offers inside itself ("Store" in Steam) gets
//! neither extra: that is no name of its own, and what has it as its name goes first. Then usage.
//! Ties go to the kind order (action, app, setting, command, menu), then the shorter title.
//! Results far below the best one are dropped, and so are titles that only have the first letters
//! ("st" for "Sounds of the desktop") once another title has a word that begins with the text.

use std::collections::{HashMap, HashSet};

use nucleo_matcher::pattern::{AtomKind, CaseMatching, Normalization, Pattern};
use nucleo_matcher::{Config as MatcherConfig, Matcher, Utf32Str, chars};
use serde::Serialize;

use crate::config::Config;
use crate::entry::{Entry, Kind, Run, is_emoji};
use crate::sources;
use crate::usage::Usage;

pub struct Index {
    pub entries: Vec<Entry>,
    /// Of each entry, in the same order
    words: Vec<Words>,
    by_id: HashMap<String, usize>,
    /// Problems found while reading the sources. The index works without the broken parts.
    pub warnings: Vec<String>,
}

#[derive(Clone, Debug, Default)]
pub struct Query {
    pub text: String,
    pub filter: Option<Kind>,
    pub scope: Option<String>,
    pub limit: usize,
}

#[derive(Serialize)]
pub struct Hit<'a> {
    #[serde(flatten)]
    pub entry: &'a Entry,
    pub score: f64,
    /// Positions (in characters) of the title that matched, for the bold letters.
    pub hits: Vec<u32>,
}

/// An exact title is worth this much more than its fuzzy score.
const EXACT: f64 = 50.0;
/// Results under this share of the best score are dropped.
const KEEP: f64 = 0.5;

/// The words of a text in small letters without accents: "Wi-Fi" is "wi" and "fi"
fn words(text: &str) -> Vec<String> {
    let mut words = vec![String::new()];
    let mut before = ' ';
    for c in text.chars() {
        let hump = before.is_lowercase() && c.is_uppercase();
        before = c;
        if hump || !c.is_alphanumeric() {
            words.push(String::new());
        }
        if c.is_alphanumeric()
            && let Some(word) = words.last_mut()
        {
            word.push(chars::normalize(chars::to_lower_case(c)));
        }
    }
    words.retain(|word| !word.is_empty());
    words
}

/// How many letters of `word` are left out between those of `piece`, which begins like it
fn left_out(word: &str, piece: &[char]) -> Option<usize> {
    let mut letters = word.chars();
    let mut out = 0;
    for (i, c) in piece.iter().enumerate() {
        let gap = letters.position(|letter| letter == *c)?;
        if i == 0 && gap > 0 {
            return None;
        }
        out += gap;
    }
    Some(out)
}

/// Whether `typed` can be cut into pieces of `least` letters or more that begin one word after the
/// other, with no more than `spare` letters left out
fn cut(typed: &[char], words: &[String], spare: usize, least: usize) -> bool {
    typed.is_empty()
        || words.iter().enumerate().any(|(i, word)| {
            (least..=typed.len()).any(|n| {
                left_out(word, &typed[..n]).is_some_and(|out| {
                    out <= spare && cut(&typed[n..], &words[i + 1..], spare - out, least)
                })
            })
        })
}

/// Whether the letters of one typed word stand together in a text (see the top of this file). When
/// they come from several words of it, each has to give `least` or more.
fn fits(typed: &str, text: &[String], least: usize) -> bool {
    let letters: Vec<char> = typed.chars().collect();
    let spare = letters.len() / 2;
    !letters.is_empty()
        && (letters.len() >= 3 && text.iter().any(|word| word.contains(typed))
            || text
                .iter()
                .any(|word| left_out(word, &letters).is_some_and(|out| out <= spare))
            || cut(&letters, text, spare, least))
}

/// The words an entry is found by
struct Words {
    /// Those of its title, the extra ones, those of its place
    all: Vec<String>,
    /// How many of them are of the title
    title: usize,
    /// How many are its own, without its place
    own: usize,
}

impl Words {
    fn of(e: &Entry) -> Words {
        let mut all = words(&e.title);
        let title = all.len();
        all.extend(words(&e.words));
        let own = all.len();
        all.extend(words(&e.path.join(" ")));
        Words { all, title, own }
    }

    /// Whether every word typed begins one of its own
    fn begun(&self, typed: &[String]) -> bool {
        let own = &self.all[..self.own];
        typed
            .iter()
            .all(|t| !t.is_empty() && own.iter().any(|w| w.starts_with(t)))
    }
}

/// The text with two neighbouring letters of a word swapped, once for every pair: "udpate" was
/// meant to be one of these. Words of three letters and less are left alone.
fn swapped(text: &str) -> Vec<String> {
    let letters: Vec<char> = text.chars().collect();
    let mut out = Vec::new();
    let mut from = 0;
    for word in letters.split(|c| c.is_whitespace()) {
        if word.len() > 3 {
            for i in from..from + word.len() - 1 {
                let mut meant = letters.clone();
                meant.swap(i, i + 1);
                out.push(meant.into_iter().collect());
            }
        }
        from += word.len() + 1;
    }
    out
}

/// Whether every word typed begins a word of the title, or stands in it as three letters or more
fn plainly(title: &str, text: &str) -> bool {
    let title = title.to_lowercase();
    text.split_whitespace().all(|t| {
        title
            .split(|c: char| !c.is_alphanumeric())
            .any(|w| w.starts_with(t))
            || (t.chars().count() >= 3 && title.contains(t))
    })
}

impl Index {
    /// Reads every source of the configuration. Never fails: a broken source is a warning.
    pub fn build(cfg: &Config) -> Index {
        let mut entries = Vec::new();
        let mut warnings = Vec::new();
        let mut take = |what: Result<Vec<Entry>, String>, entries: &mut Vec<Entry>| match what {
            Ok(e) => entries.extend(e),
            Err(e) => warnings.push(e),
        };
        if let Some(m) = &cfg.menu {
            take(sources::menu(m, &cfg.id), &mut entries);
        }
        let has = |id: &str, entries: &[Entry]| {
            entries.iter().any(|e| e.id == id).then(|| id.to_string())
        };
        let (apps, settings) = (
            has(sources::APPS, &entries),
            has(sources::SETTINGS, &entries),
        );
        entries.extend(sources::apps(cfg, apps.as_deref()));
        if let Some(s) = &cfg.settings {
            take(
                sources::settings(s, settings.as_deref(), &cfg.id),
                &mut entries,
            );
        }
        let mut hide = Vec::new();
        if let Some(o) = &cfg.own_entries {
            match sources::own(o) {
                Ok((own, h)) => {
                    entries.extend(own);
                    hide = h;
                }
                Err(e) => warnings.push(e),
            }
        }
        let mut index = Index::from_entries(entries, &hide);
        warnings.append(&mut index.warnings);
        index.warnings = warnings;
        index
    }

    /// Places, ancestors and which entries can be entered; hidden entries and everything below
    /// them left out. A second entry with an id already taken is dropped with a warning.
    pub fn from_entries(entries: Vec<Entry>, hide: &[String]) -> Index {
        let mut warnings = Vec::new();
        let mut seen = HashSet::new();
        let mut list: Vec<Entry> = Vec::with_capacity(entries.len());
        for e in entries {
            if seen.insert(e.id.clone()) {
                list.push(e);
            } else {
                warnings.push(format!("{} is there twice; the first one counts", e.id));
            }
        }
        let pos: HashMap<String, usize> = list
            .iter()
            .enumerate()
            .map(|(i, e)| (e.id.clone(), i))
            .collect();
        for e in &mut list {
            if let Some(p) = &e.parent
                && !pos.contains_key(p)
            {
                warnings.push(format!("{} sits in {p}, which does not exist", e.id));
                e.parent = None;
            }
        }
        // ancestors, nearest first, with a guard against loops
        let parents: Vec<Option<usize>> = list
            .iter()
            .map(|e| e.parent.as_ref().and_then(|p| pos.get(p).copied()))
            .collect();
        for i in 0..list.len() {
            let mut chain = Vec::new();
            let mut cur = parents[i];
            while let Some(p) = cur {
                if p == i || chain.contains(&p) {
                    warnings.push(format!("{} sits inside itself", list[i].id));
                    break;
                }
                chain.push(p);
                cur = parents[p];
            }
            list[i].ancestors = chain.iter().map(|&p| list[p].id.clone()).collect();
            list[i].path = chain.iter().rev().map(|&p| list[p].title.clone()).collect();
        }
        let hidden: HashSet<&str> = hide.iter().map(String::as_str).collect();
        let mut list: Vec<Entry> = list
            .into_iter()
            .filter(|e| {
                !hidden.contains(e.id.as_str())
                    && !e.ancestors.iter().any(|a| hidden.contains(a.as_str()))
            })
            .collect();
        let with_children: HashSet<String> = list.iter().filter_map(|e| e.parent.clone()).collect();
        for e in &mut list {
            e.enter = e.kind == Kind::Menu || with_children.contains(&e.id);
        }
        let by_id = list
            .iter()
            .enumerate()
            .map(|(i, e)| (e.id.clone(), i))
            .collect();
        Index {
            words: list.iter().map(Words::of).collect(),
            entries: list,
            by_id,
            warnings,
        }
    }

    pub fn get(&self, id: &str) -> Option<&Entry> {
        self.by_id.get(id).map(|&i| &self.entries[i])
    }

    /// The entries right inside `scope`, in source order; the top level without one.
    pub fn browse(&self, scope: Option<&str>, filter: Option<Kind>) -> Vec<&Entry> {
        self.entries
            .iter()
            .filter(|e| e.parent.as_deref() == scope)
            .filter(|e| {
                filter.is_none_or(|k| {
                    e.kind == k || (e.kind == Kind::Menu && e.enter && scope.is_none())
                })
            })
            .collect()
    }

    fn in_scope(e: &Entry, q: &Query) -> bool {
        let scope_ok = q
            .scope
            .as_deref()
            .is_none_or(|s| e.ancestors.iter().any(|a| a == s));
        let kind_ok = match q.filter {
            Some(k) => e.kind == k,
            None => true,
        };
        scope_ok && kind_ok
    }

    /// Whether this is what an app offers inside itself, an action of its desktop file.
    fn inside_app(&self, e: &Entry) -> bool {
        let parent = e.parent.as_deref().and_then(|p| self.get(p));
        parent.is_some_and(|p| p.kind == Kind::App)
    }

    /// The results for a text, best first. An empty text browses.
    pub fn query(&self, q: &Query, usage: &Usage, at: u64) -> Vec<Hit<'_>> {
        let text = q.text.trim();
        let limit = if q.limit == 0 { 50 } else { q.limit };
        if text.is_empty() {
            return self
                .browse(q.scope.as_deref(), q.filter)
                .into_iter()
                .take(limit)
                .map(|entry| Hit {
                    entry,
                    score: 0.0,
                    hits: Vec::new(),
                })
                .collect();
        }
        let mut hits = self.find(text, q, usage, at, false);
        if hits.is_empty() {
            let meant = swapped(text);
            let meant = meant.iter().map(|text| self.find(text, q, usage, at, true));
            let best = |hits: &Vec<Hit>| hits.first().map_or(0.0, |h| h.score);
            hits = meant
                .max_by(|a, b| best(a).total_cmp(&best(b)))
                .unwrap_or_default();
        }
        hits.truncate(limit);
        hits
    }

    /// What fits a text, best first. `guessed`: it is not what was typed, so it has to stand in the
    /// words as it is, and nothing that ends the session or the machine is offered for it.
    fn find(&self, text: &str, q: &Query, usage: &Usage, at: u64, guessed: bool) -> Vec<Hit<'_>> {
        let mut matcher = Matcher::new(MatcherConfig::DEFAULT);
        let pattern = Pattern::new(
            text,
            CaseMatching::Ignore,
            Normalization::Smart,
            AtomKind::Fuzzy,
        );
        let lower = text.to_lowercase();
        let typed: Vec<String> = text.split_whitespace().map(|t| words(t).concat()).collect();
        let fits = |text: &[String], least| {
            typed.iter().all(|typed| match guessed {
                true => !typed.is_empty() && text.iter().any(|word| word.contains(typed)),
                false => fits(typed, text, least),
            })
        };
        let mut buf = Vec::new();
        let mut indices = Vec::new();
        let mut hits: Vec<Hit> = Vec::new();
        for (e, words) in self.entries.iter().zip(&self.words) {
            if !Index::in_scope(e, q) || e.ends && (guessed || !words.begun(&typed)) {
                continue;
            }
            indices.clear();
            let named = !self.inside_app(e);
            matcher.config.prefer_prefix = named;
            let title = pattern.indices(
                Utf32Str::new(&e.title, &mut buf),
                &mut matcher,
                &mut indices,
            );
            let score = if let Some(s) = title.filter(|_| fits(&words.all[..words.title], 1)) {
                let exact = named && e.title.to_lowercase() == lower;
                f64::from(s) + if exact { EXACT } else { 0.0 }
            } else {
                indices.clear();
                let hay = format!("{} {} {}", e.title, e.path.join(" "), e.words);
                let score = pattern.score(Utf32Str::new(&hay, &mut buf), &mut matcher);
                match score.filter(|_| fits(&words.all, 3)) {
                    Some(s) => f64::from(s) * 0.5,
                    None => continue,
                }
            };
            let mut positions = indices.clone();
            positions.sort_unstable();
            positions.dedup();
            hits.push(Hit {
                entry: e,
                score: score + usage.bonus(&e.id, at),
                hits: positions,
            });
        }
        hits.sort_by(|a, b| {
            b.score
                .total_cmp(&a.score)
                .then(a.entry.kind.cmp(&b.entry.kind))
                .then(
                    a.entry
                        .title
                        .chars()
                        .count()
                        .cmp(&b.entry.title.chars().count()),
                )
                .then(a.entry.title.cmp(&b.entry.title))
        });
        if let Some(best) = hits.first().map(|h| h.score)
            && best > 0.0
        {
            hits.retain(|h| h.score >= best * KEEP);
        }
        if hits.iter().any(|h| plainly(&h.entry.title, &lower)) {
            // One without letters in its title was found by its words or its place
            hits.retain(|h| h.hits.is_empty() || plainly(&h.entry.title, &lower));
        }
        hits
    }

    /// Everything that `nix flake check` refuses: broken sources, ids twice, entries in places
    /// that do not exist, emoji, actions that run nothing, and with `programs` programs not on PATH.
    pub fn check(&self, programs: bool) -> Vec<String> {
        let mut problems = self.warnings.clone();
        for e in &self.entries {
            for (what, text) in [
                ("title", Some(e.title.as_str())),
                ("words", Some(e.words.as_str())),
                ("detail", e.detail.as_deref()),
            ] {
                if text.is_some_and(|t| t.chars().any(is_emoji)) {
                    problems.push(format!("{}: the {what} has an emoji", e.id));
                }
            }
            match &e.run {
                Run::None if !e.enter && e.kind != Kind::Menu => {
                    problems.push(format!("{}: runs nothing and has nothing inside", e.id))
                }
                Run::Spawn(argv) | Run::Terminal(argv) if argv.is_empty() => {
                    problems.push(format!("{}: runs an empty command", e.id))
                }
                Run::Spawn(argv) | Run::Terminal(argv) if programs && e.kind != Kind::App => {
                    let program = if argv[0] == "sudo" {
                        argv.get(1)
                    } else {
                        argv.first()
                    };
                    if let Some(p) = program
                        && !crate::run::on_path(p)
                    {
                        problems.push(format!("{}: runs {p}, which is not installed", e.id));
                    }
                }
                _ => {}
            }
        }
        problems
    }
}
