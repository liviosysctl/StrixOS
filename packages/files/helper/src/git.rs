//! What git knows about a folder: the branch, and what is new or has changed.
//!
//! A folder may come from anywhere, and git by itself starts programs that a folder names: in its settings, in files
//! they include, in hooks, through its submodules, or to fetch what is missing. So git never sees the .git of the
//! folder. It gets one of ours with settings of our own, where only what can hold no command is lent from there: the
//! commit, the names, the objects, the list of files (index) and what is to be ignored. Of the settings a few come
//! along, those that are one of a few words and without which every file on a stick would count as changed.

use crate::names::as_text;
use serde_json::{Map, Value, json};
use std::{
    ffi::OsString,
    fs, io,
    os::unix::fs::{DirBuilderExt, MetadataExt, symlink},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::atomic::{AtomicU64, Ordering},
};

type Answer = Result<Value, String>;

/// Where the parts of a repository lie. The last three are the same in most of them
struct Repo {
    /// The folder with the .git in it
    top: PathBuf,
    /// What belongs to this folder alone: HEAD and the index
    tree: PathBuf,
    /// What all worktrees share: objects, branches, settings
    common: PathBuf,
}

/// A small file as text. Nothing that is no file is opened: a pipe would never end
fn small(path: &Path) -> Option<String> {
    let meta = fs::metadata(path).ok()?;
    if !meta.is_file() || meta.len() > 1 << 20 {
        return None;
    }
    fs::read(path)
        .ok()
        .map(|held| String::from_utf8_lossy(&held).into_owned())
}

/// Follows a path that is written down in a file of git
fn named(folder: &Path, text: &str) -> Option<PathBuf> {
    fs::canonicalize(folder.join(text.trim_end_matches(['\n', '\r']))).ok()
}

impl Repo {
    /// The repository a folder lies in, as git looks for it: upwards, and not onto another file system
    fn around(path: &Path) -> Option<Self> {
        let path = fs::canonicalize(path).ok()?;
        let device = fs::metadata(&path).ok()?.dev();
        for top in path.ancestors() {
            if fs::metadata(top).ok()?.dev() != device {
                return None;
            }
            let git = top.join(".git");
            let tree = match fs::metadata(&git) {
                Ok(meta) if meta.is_dir() => fs::canonicalize(&git).ok()?,
                Ok(_) => named(top, small(&git)?.strip_prefix("gitdir: ")?)?,
                Err(_) => continue,
            };
            let common = small(&tree.join("commondir"))
                .map_or_else(|| Some(tree.clone()), |text| named(&tree, &text))?;
            if !tree.join("HEAD").is_file() || !common.join("objects").is_dir() {
                continue;
            }
            // Among the files of git itself there is nothing to say
            if path.starts_with(&tree) || path.starts_with(&common) {
                return None;
            }
            return Some(Self {
                top: top.to_owned(),
                tree,
                common,
            });
        }
        None
    }
}

/// The settings that may come from a folder: each is one of these words, or it is left out
const PLAIN: [(&str, &[&str]); 9] = [
    ("core.filemode", SWITCH),
    ("core.ignorecase", SWITCH),
    ("core.symlinks", SWITCH),
    ("core.trustctime", SWITCH),
    ("core.checkstat", &["default", "minimal"]),
    ("core.autocrlf", &["true", "false", "input"]),
    ("core.eol", &["lf", "crlf", "native"]),
    ("status.showuntrackedfiles", &["no", "normal", "all"]),
    ("extensions.objectformat", &["sha1", "sha256"]),
];
const SWITCH: &[&str] = &["true", "false", "yes", "no", "on", "off", "1", "0"];

/// A git folder of our own for one look, gone again with it
struct Lent {
    dir: PathBuf,
    env: Vec<(&'static str, OsString)>,
    top: PathBuf,
}

impl Drop for Lent {
    fn drop(&mut self) {
        // Takes the links away, never what they lead to
        let _ = fs::remove_dir_all(&self.dir);
    }
}

impl Lent {
    fn of(repo: &Repo, head: &str) -> io::Result<Self> {
        static LAST: AtomicU64 = AtomicU64::new(0);
        let number = LAST.fetch_add(1, Ordering::Relaxed);
        let dir = std::env::var_os("XDG_RUNTIME_DIR")
            .map_or_else(std::env::temp_dir, PathBuf::from)
            .join(format!("strix-files-git-{}-{number}", std::process::id()));
        // Fails where something is there already, so nobody else can have laid it out for us
        fs::DirBuilder::new().mode(0o700).create(&dir)?;
        let mut lent = Self {
            env: Vec::new(),
            top: repo.top.clone(),
            dir,
        };
        let (own, tree) = (lent.dir.clone(), lent.dir.join("tree"));
        fs::create_dir(&tree)?;
        fs::create_dir(own.join("info"))?;
        fs::write(tree.join("HEAD"), head)?;
        fs::write(tree.join("commondir"), "..\n")?;
        // Git wants to see one here as well
        fs::write(own.join("HEAD"), "ref: refs/heads/none\n")?;
        for name in ["refs", "packed-refs", "reftable", "info/exclude"] {
            symlink(repo.common.join(name), own.join(name))?;
        }
        symlink(repo.tree.join("reftable"), tree.join("reftable"))?;
        // An index may be in two parts
        for part in fs::read_dir(&repo.tree)?.flatten() {
            let name = part.file_name();
            let index = name == "index" || as_text(&name).starts_with("sharedindex.");
            if index && part.path().is_file() {
                symlink(part.path(), tree.join(name))?;
            }
        }
        // Not by a link: what is written in there about other places counts from where it lies
        let objects = fs::canonicalize(repo.common.join("objects"))?;
        lent.env = vec![
            ("GIT_DIR", tree.into()),
            ("GIT_COMMON_DIR", own.into()),
            ("GIT_OBJECT_DIRECTORY", objects.into()),
        ];
        let reftable = repo.common.join("reftable").is_dir();
        lent.settle(repo, reftable)?;
        Ok(lent)
    }

    /// Writes the settings: ours, and the plain ones of the person and of the folder, in this order
    fn settle(&mut self, repo: &Repo, reftable: bool) -> io::Result<()> {
        let file = self.dir.join("config");
        let mut text = "[core]\n\trepositoryformatversion = 1\n\tbare = false\n".to_owned();
        if reftable {
            text += "[extensions]\n\trefstorage = reftable\n";
        }
        fs::write(&file, &text)?;
        let theirs = repo.common.join("config");
        let mut sources = vec![(Vec::new(), true)];
        if theirs.is_file() {
            sources.push((
                vec!["--no-includes".into(), "-f".into(), theirs.into()],
                false,
            ));
        }
        for (from, person) in sources {
            let mut args: Vec<OsString> = vec!["config".into()];
            args.extend(from);
            let keys = "^(core|status|extensions)\\.";
            args.extend(["--null".into(), "--get-regexp".into(), keys.into()]);
            for pair in self.ask(&args, person).unwrap_or_default().split('\0') {
                // A name alone means yes
                let (key, value) = pair.split_once('\n').unwrap_or((pair, "true"));
                let lower = value.to_lowercase();
                let Some((section, name)) = key.split_once('.') else {
                    continue;
                };
                let known = PLAIN
                    .iter()
                    .any(|(k, words)| *k == key && words.contains(&lower.as_str()));
                if known {
                    text += &format!("[{section}]\n\t{name} = {lower}\n");
                } else if person && key == "core.excludesfile" && !value.contains(char::is_control)
                {
                    // The list of what the person never wants to see, their own file
                    let value = value.replace('\\', "\\\\").replace('"', "\\\"");
                    text += &format!("[core]\n\texcludesfile = \"{value}\"\n");
                }
            }
        }
        fs::write(&file, text)
    }

    /// What git says. The settings of the person only where they are asked for: a filter in them would be started by
    /// the attributes of the folder, and read the settings there
    fn ask(&self, args: &[OsString], person: bool) -> Option<String> {
        let mut git = Command::new("timeout");
        git.args(["60", "git", "--no-optional-locks", "--literal-pathspecs"])
            .args(args)
            // Not in the folder: nothing is looked for there
            .current_dir(&self.dir)
            .env_clear()
            .envs(
                ["PATH", "HOME", "XDG_CONFIG_HOME"]
                    .iter()
                    .filter_map(|name| Some((name, std::env::var_os(name)?))),
            )
            .envs(self.env.iter().map(|(name, value)| (name, value)))
            .env("GIT_WORK_TREE", &self.top)
            .env("GIT_NO_LAZY_FETCH", "1")
            .env("GIT_ALLOW_PROTOCOL", "")
            .env("GIT_TERMINAL_PROMPT", "0")
            .env("LC_ALL", "C.UTF-8")
            .stdin(Stdio::null());
        if !person {
            git.env("GIT_CONFIG_GLOBAL", "/dev/null")
                .env("GIT_CONFIG_NOSYSTEM", "1");
        }
        let out = git.output().ok()?;
        out.status
            .success()
            .then(|| String::from_utf8_lossy(&out.stdout).into_owned())
    }
}

/// The branch a HEAD stands on, nothing where it stands on a commit
fn branch(head: &str) -> &str {
    head.trim().strip_prefix("ref: refs/heads/").unwrap_or("")
}

pub fn git(path: &Path) -> Answer {
    let Some(repo) = Repo::around(path) else {
        return Ok(Value::Null);
    };
    let head = small(&repo.tree.join("HEAD")).unwrap_or_default();
    let Ok(lent) = Lent::of(&repo, &head) else {
        return Ok(json!({ "branch": branch(&head), "marks": {} }));
    };
    let mut on = branch(&head).to_owned();
    if repo.common.join("reftable").is_dir() {
        // There the HEAD says nothing
        let args = ["branch", "--show-current"].map(OsString::from);
        on = lent
            .ask(&args, false)
            .map_or_else(String::new, |o| o.trim().to_owned());
    }
    Ok(json!({ "branch": on, "marks": lent.marks(path) }))
}

impl Lent {
    /// What is new or changed in a folder. What lies deeper marks the folder it lies in
    fn marks(&self, path: &Path) -> Map<String, Value> {
        let mut marks = Map::new();
        let inner = fs::canonicalize(path).unwrap_or_default();
        let inner = inner.strip_prefix(&self.top).unwrap_or(Path::new(""));
        let mut args: Vec<OsString> = ["status", "--porcelain=v1", "-z", "--no-renames"]
            .map(Into::into)
            .to_vec();
        // To know whether a submodule has changed git would go into it, and by its settings
        args.extend(["--ignore-submodules=all".into(), "--".into()]);
        args.push(if inner.as_os_str().is_empty() {
            ".".into()
        } else {
            inner.into()
        });
        let prefix = match inner.to_string_lossy() {
            inner if inner.is_empty() => String::new(),
            inner => format!("{inner}/"),
        };
        for line in self
            .ask(&args, false)
            .unwrap_or_default()
            .split('\0')
            .filter(|l| l.len() > 3)
        {
            let Some((state, file)) = line.split_at_checked(3) else {
                continue;
            };
            let rest = file.strip_prefix(&prefix).unwrap_or(file);
            let name = rest.split('/').next().unwrap_or(rest);
            let word = if state.starts_with("??") {
                "new"
            } else {
                "changed"
            };
            // A folder with both is a changed one
            if word == "changed" || !marks.contains_key(name) {
                marks.insert(name.to_owned(), json!(word));
            }
        }
        marks
    }
}

#[cfg(test)]
mod tests;
