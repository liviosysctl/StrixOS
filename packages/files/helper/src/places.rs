//! Where one can go: the folders of the home, the drives, phones and shares of the network. Those last ones are mounted
//! by GVfs, which shows them as folders below $XDG_RUNTIME_DIR/gvfs.

use crate::{home, names::as_text, run, trash};
use serde_json::{Value, json};
use std::{
    ffi::CString,
    fs,
    io::{Read, Write},
    os::unix::ffi::OsStrExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    time::Duration,
};

type Answer = Result<Value, String>;

pub struct Mount {
    pub device: String,
    pub at: PathBuf,
}

/// A space in a name is written as \040
fn read_name(text: &str) -> String {
    [
        ("\\040", " "),
        ("\\011", "\t"),
        ("\\012", "\n"),
        ("\\134", "\\"),
    ]
    .iter()
    .fold(text.to_owned(), |t, (a, b)| t.replace(a, b))
}

fn all_mounts() -> Vec<Mount> {
    let text = fs::read_to_string("/proc/mounts").unwrap_or_default();
    let two = |line: &str| {
        let mut parts = line.split(' ');
        Some(Mount {
            device: parts.next()?.to_owned(),
            at: PathBuf::from(read_name(parts.next()?)),
        })
    };
    text.lines().filter_map(two).collect()
}

/// Every place where something is mounted, of whatever kind
pub fn mount_points() -> Vec<PathBuf> {
    all_mounts().into_iter().map(|m| m.at).collect()
}

/// The drives of this machine, each place once
pub fn mounts() -> Vec<Mount> {
    let mut found: Vec<Mount> = Vec::new();
    for mount in all_mounts() {
        if mount.device.starts_with("/dev/") && !found.iter().any(|m| m.at == mount.at) {
            found.push(mount);
        }
    }
    found
}

/// What is free and what there is at all
pub fn room(path: &Path) -> Option<(u64, u64)> {
    let name = CString::new(path.as_os_str().as_bytes()).ok()?;
    // SAFETY: a struct of numbers, for which zero is a value like any other
    let mut found = unsafe { std::mem::zeroed::<libc::statvfs>() };
    // SAFETY: `name` ends in a zero byte and `found` is a place of the right size
    (unsafe { libc::statvfs(name.as_ptr(), &raw mut found) } == 0).then(|| {
        (
            found.f_bavail * found.f_frsize,
            found.f_blocks * found.f_frsize,
        )
    })
}

pub fn net_root() -> PathBuf {
    std::env::var_os("XDG_RUNTIME_DIR")
        .map_or_else(|| PathBuf::from("/nowhere"), PathBuf::from)
        .join("gvfs")
}

/// GVfs names a folder by what it leads to: `smb-share:server=nas,share=films`, `mtp:host=Nothing_Phone`
fn net_name(name: &str) -> (String, &'static str) {
    let (kind, rest) = name.split_once(':').unwrap_or(("", name));
    let of = |key: &str| {
        rest.split(',')
            .find_map(|p| p.strip_prefix(key)?.strip_prefix('='))
            .map(trash::unescaped)
    };
    let host = of("server")
        .or_else(|| of("host"))
        .unwrap_or_else(|| rest.to_owned());
    match (kind, of("share")) {
        ("mtp" | "gphoto2", _) => (host.replace('_', " "), "smartphone"),
        (_, Some(share)) => (format!("{share} on {host}"), "server"),
        _ => (host, "server"),
    }
}

/// What a drive is called in the list, None for those of the system itself
fn drive_name(at: &Path) -> Option<String> {
    let text = at.to_string_lossy();
    if text == "/home" {
        return Some("This PC".to_owned());
    }
    let name = at.file_name()?.to_string_lossy().into_owned();
    if text.starts_with("/run/media/") || text.starts_with("/mnt/") || text.starts_with("/media/") {
        return Some(name);
    }
    // A folder at the top that somebody made for a drive: /data is shown as Data
    let system = [
        "boot", "efi", "nix", "swap", "persist", "tmp", "var", "etc", "root", "usr",
    ]
    .contains(&&*name);
    let mut letters = name.chars();
    let first = letters
        .next()
        .filter(|_| !system && at.parent() == Some(Path::new("/")))?;
    Some(first.to_uppercase().chain(letters).collect())
}

pub fn places() -> Answer {
    let home = home();
    let mut folders = vec![json!({ "name": "Home", "path": home, "icon": "house" })];
    for (key, name, icon) in [
        ("DOCUMENTS", "Documents", "file-text"),
        ("DOWNLOAD", "Downloads", "download"),
        ("PICTURES", "Pictures", "image"),
        ("VIDEOS", "Videos", "video"),
        ("MUSIC", "Music", "music"),
    ] {
        let path = user_dir(&home, key).unwrap_or_else(|| home.join(name));
        if path.is_dir() && path != home {
            folders.push(json!({ "name": name, "path": path, "icon": icon }));
        }
    }
    let mut drives = Vec::new();
    for Mount { at, .. } in mounts() {
        let (Some(name), Some((free, all))) = (drive_name(&at), room(&at)) else {
            continue;
        };
        let loose = at.starts_with("/run/media");
        let path = if at == Path::new("/home") {
            Path::new("/")
        } else {
            &at
        };
        let icon = if loose { "usb" } else { "hard-drive" };
        drives.push(json!({ "name": name, "path": path, "free": free, "all": all, "loose": loose, "icon": icon }));
    }
    for item in fs::read_dir(net_root()).into_iter().flatten().flatten() {
        let (name, icon) = net_name(&item.file_name().to_string_lossy());
        drives.push(
            json!({ "name": name, "path": as_text(item.path()), "net": true, "loose": true, "icon": icon }),
        );
    }
    // Phones that are plugged in and not opened yet
    for (name, uri) in phones() {
        drives.push(
            json!({ "name": name, "path": "", "uri": uri, "net": true, "icon": "smartphone" }),
        );
    }
    Ok(json!({ "home": home, "folders": folders, "drives": drives, "trash": trash::count() }))
}

/// A folder of the home as the desktop names it (user-dirs.dirs)
fn user_dir(home: &Path, key: &str) -> Option<PathBuf> {
    let config =
        std::env::var_os("XDG_CONFIG_HOME").map_or_else(|| home.join(".config"), PathBuf::from);
    let text = fs::read_to_string(config.join("user-dirs.dirs")).ok()?;
    let begin = format!("XDG_{key}_DIR=\"");
    let line = text
        .lines()
        .find_map(|l| l.trim().strip_prefix(&begin)?.strip_suffix('"'))?;
    Some(
        line.strip_prefix("$HOME/")
            .map_or_else(|| PathBuf::from(line), |rest| home.join(rest)),
    )
}

/// `gio mount -li` tells a volume over several lines; its address stands in `activation_root`
fn read_volumes(text: &str) -> Vec<(String, String)> {
    let mut found: Vec<(String, Option<String>, bool)> = Vec::new();
    for line in text.lines().map(str::trim) {
        if line.starts_with("Volume(") {
            found.push((
                line.split_once("): ")
                    .map_or("Phone", |(_, n)| n)
                    .to_owned(),
                None,
                false,
            ));
        } else if let Some(last) = found.last_mut() {
            if line.starts_with("Mount(") {
                last.2 = true;
            } else if let Some(uri) = line.strip_prefix("activation_root=") {
                last.1 = Some(uri.to_owned())
                    .filter(|a| a.starts_with("mtp://") || a.starts_with("gphoto2://"));
            }
        }
    }
    found
        .into_iter()
        .filter(|v| !v.2)
        .filter_map(|(name, uri, _)| Some((name, uri?)))
        .collect()
}

fn phones() -> Vec<(String, String)> {
    run("gio", &["mount", "-li"], 3)
        .map(|text| read_volumes(&text))
        .unwrap_or_default()
}

const KNOWN: [&str; 10] = [
    "smb://",
    "sftp://",
    "ssh://",
    "ftp://",
    "ftps://",
    "dav://",
    "davs://",
    "nfs://",
    "mtp://",
    "gphoto2://",
];

/// Opens a phone or a share of the network. gio asks on its output for what it needs, one question after the other
pub fn mount(uri: &str, user: &str, password: &str) -> Answer {
    if !KNOWN.iter().any(|k| uri.starts_with(k)) {
        return Err("An address begins with smb://, sftp://, dav:// or ftp://".to_owned());
    }
    let before = open_ones();
    let mut child = Command::new("timeout")
        .args(["40", "gio", "mount", uri])
        .env("LC_ALL", "C.UTF-8")
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .map_err(|e| format!("gio could not be started: {e}"))?;
    let (Some(to), Some(from)) = (child.stdin.take(), child.stdout.take()) else {
        return Err("gio cannot be spoken to".to_owned());
    };
    if let Err(text) = talk(from, to, user, password) {
        let _ = child.kill();
        let _ = child.wait();
        return Err(text.to_owned());
    }
    let mut said = String::new();
    if let Some(mut errors) = child.stderr.take() {
        let _ = errors.read_to_string(&mut said);
    }
    let known_already = said.contains("already mounted");
    if !child.wait().is_ok_and(|s| s.success()) && !known_already {
        let text = said.trim().rsplit(": ").next().unwrap_or_default();
        return Err(if text.is_empty() {
            "It did not answer".to_owned()
        } else {
            text.to_owned()
        });
    }
    // Its folder is there a moment later
    for _ in 0..if known_already { 0 } else { 20 } {
        if let Some(new) = open_ones().iter().find(|p| !before.contains(p)) {
            return Ok(json!(as_text(new)));
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    // It was open before
    let told = run("gio", &["info", "-a", "standard::name", uri], 5).unwrap_or_default();
    Ok(json!(
        told.lines().find_map(|l| l.strip_prefix("local path: "))
    ))
}

/// Answers what gio asks. What only a person can decide ends it with a word on why
fn talk(
    mut from: impl Read,
    mut to: impl Write,
    user: &str,
    password: &str,
) -> Result<(), &'static str> {
    let (mut heard, mut piece, mut asked) = (String::new(), [0u8; 512], false);
    while let Ok(n @ 1..) = from.read(&mut piece) {
        heard.push_str(&String::from_utf8_lossy(&piece[..n]));
        let last = heard
            .rsplit('\n')
            .next()
            .unwrap_or_default()
            .trim_end()
            .to_owned();
        if !last.ends_with(':') {
            continue;
        }
        let word = match last.split([' ', ':']).next().unwrap_or_default() {
            "User" => user,
            "Password" if password.is_empty() => return Err("It wants a name and a password"),
            "Password" if asked => return Err("The name or the password is wrong"),
            "Password" => {
                asked = true;
                password
            }
            // A key that is not known yet, or not the one from before: that is for a person to look at
            "Choice" => {
                return Err(
                    "This machine does not know the server yet. Connect to it once in the terminal with ssh, to look at its key",
                );
            }
            _ => "",
        };
        heard.clear();
        if writeln!(to, "{word}").is_err() {
            break;
        }
    }
    Ok(())
}

fn open_ones() -> Vec<PathBuf> {
    fs::read_dir(net_root())
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .collect()
}

/// Lets go of a stick, a phone or a share, so that it can be pulled out. True where the drive is off as well
pub fn eject(path: &Path) -> Answer {
    if path.starts_with(net_root()) {
        run(
            "gio",
            &["mount".as_ref(), "-u".as_ref(), path.as_os_str()],
            20,
        )
        // It says its address first
        .map_err(|e| e.rsplit(": ").next().unwrap_or_default().to_owned())?;
        return Ok(json!(false));
    }
    if !path.starts_with("/run/media") {
        return Err("That drive belongs to this machine".to_owned());
    }
    let device = mounts()
        .into_iter()
        .find(|m| m.at == path)
        .map(|m| m.device)
        .ok_or("That is not open any more")?;
    run(
        "udisksctl",
        &["unmount", "--no-user-interaction", "-b", &device],
        60,
    )
    .map_err(|e| {
        if e.contains("busy") {
            "Something still uses it. Close what is open from there".to_owned()
        } else {
            e
        }
    })?;
    // Not every drive can be switched off; it is let go of either way
    Ok(json!(
        run(
            "udisksctl",
            &["power-off", "--no-user-interaction", "-b", &device],
            20
        )
        .is_ok()
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_share_has_a_name_one_can_read() {
        assert_eq!(
            net_name("smb-share:server=nas,share=films"),
            ("films on nas".to_owned(), "server")
        );
        assert_eq!(
            net_name("mtp:host=Nothing_A142_0001"),
            ("Nothing A142 0001".to_owned(), "smartphone")
        );
        assert_eq!(
            net_name("dav:host=cloud.example,ssl=true,prefix=%2Fdav"),
            ("cloud.example".to_owned(), "server")
        );
    }

    #[test]
    fn only_drives_of_the_person_are_in_the_list() {
        let name = |p: &str| drive_name(Path::new(p));
        assert_eq!(name("/home").as_deref(), Some("This PC"));
        assert_eq!(name("/data").as_deref(), Some("Data"));
        assert_eq!(name("/run/media/me/STICK").as_deref(), Some("STICK"));
        for path in [
            "/",
            "/boot",
            "/nix",
            "/var/lib/cups",
            "/home/.snapshots",
            "/etc/nixos",
        ] {
            assert_eq!(name(path), None, "{path}");
        }
    }

    #[test]
    fn a_phone_that_is_not_open_is_found() {
        let text = "Drive(0): SSD\n  Volume(0): Data\n    activation_root=file:///data\nVolume(0): A142\n  Type: GProxyVolume\n  activation_root=mtp://Nothing_A142/\n  can_mount=1\nVolume(1): Camera\n  activation_root=gphoto2://Canon/\n  Mount(0): Camera -> gphoto2://Canon/\n";
        assert_eq!(
            read_volumes(text),
            [("A142".to_owned(), "mtp://Nothing_A142/".to_owned())]
        );
    }

    #[test]
    fn an_address_has_to_be_one() {
        assert!(mount("--help", "", "").is_err());
        assert!(mount("file:///etc", "", "").is_err());
    }

    #[test]
    fn the_questions_of_gio_are_answered() {
        let mut said = Vec::new();
        assert!(
            talk(
                "Authentication Required\nUser [me]: ".as_bytes(),
                &mut said,
                "ada",
                "secret"
            )
            .is_ok()
        );
        assert!(talk("Password: ".as_bytes(), &mut said, "ada", "secret").is_ok());
        assert_eq!(String::from_utf8(said).unwrap(), "ada\nsecret\n");
        assert!(talk("Password: ".as_bytes(), Vec::new(), "ada", "").is_err());
        assert!(
            talk(
                "[1] Log In Anyway\n[2] Cancel Login\nChoice: ".as_bytes(),
                Vec::new(),
                "ada",
                "x"
            )
            .is_err()
        );
    }
}
