//! The disks of this machine: the file systems that stand on a device of its own, from the table of
//! the mounts. A disk mounted at several places (the subvolumes of btrfs) is one, at the shortest of
//! them. What comes over the network, what a program pretends to be a disk (FUSE), what the machine
//! starts from and images that only can be read are none.
//!
//! A drive that is gone may keep whoever asks it waiting for good. So each one is measured in a
//! process of its own, all at once, and what has not answered in time is left out.

use std::ffi::CString;
use std::fs::File;
use std::io::{Read, Seek, Write};
use std::os::fd::AsRawFd;
use std::os::unix::process::CommandExt;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::mpsc;
use std::thread;
use std::time::{Duration, Instant};

const TABLE: &str = "/proc/self/mountinfo";
/// How long the disks have for an answer, together
const WAIT: Duration = Duration::from_secs(2);
/// Images, never disks one saves to
const IMAGES: [&str; 6] = ["squashfs", "erofs", "iso9660", "udf", "cramfs", "romfs"];
/// Where the machine starts from
const BOOT: [&str; 2] = ["/boot", "/efi"];

struct Mount {
    /// major:minor, the same for every subvolume of a btrfs
    device: String,
    path: String,
    kind: String,
    source: String,
}

impl Mount {
    /// It stands on a device of this machine, and one saves files to it
    fn is_disk(&self) -> bool {
        let boot = BOOT.iter().any(|b| {
            self.path
                .strip_prefix(b)
                .is_some_and(|rest| rest.is_empty() || rest.starts_with('/'))
        });
        // fuseblk is a real one: NTFS on a device, where the kernel has no driver of its own
        let pretended = self.kind == "fuse" || self.kind.starts_with("fuse.");
        self.source.starts_with("/dev/")
            && !pretended
            && !boot
            && !IMAGES.contains(&self.kind.as_str())
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct Disk {
    pub path: String,
    pub name: String,
}

/// In bytes; free is what one can still save, without what is kept for the administrator
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Space {
    pub size: u64,
    pub used: u64,
    pub free: u64,
}

/// The kernel writes space, tab, newline and backslash in a path as \040, \011, \012 and \134
fn unescape(field: &str) -> String {
    let bytes = field.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut at = 0;
    while at < bytes.len() {
        let code = (bytes[at] == b'\\')
            .then(|| field.get(at + 1..at + 4))
            .flatten()
            .and_then(|digits| u8::from_str_radix(digits, 8).ok());
        out.push(code.unwrap_or(bytes[at]));
        at += if code.is_some() { 4 } else { 1 };
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Every mount one can reach: of two at the same place the later one covers the other
fn mounts(table: &str) -> Vec<Mount> {
    let mut found: Vec<Mount> = Vec::new();
    for line in table.lines() {
        // ID PARENT MAJOR:MINOR ROOT PATH OPTIONS [TAG...] - KIND SOURCE OPTIONS
        let Some((place, what)) = line.split_once(" - ") else {
            continue;
        };
        let place: Vec<&str> = place.split(' ').collect();
        let what: Vec<&str> = what.split(' ').collect();
        let (Some(device), Some(path), [kind, source, ..]) =
            (place.get(2), place.get(4), what.as_slice())
        else {
            continue;
        };
        let path = unescape(path);
        found.retain(|m| m.path != path);
        found.push(Mount {
            device: device.to_string(),
            path,
            kind: kind.to_string(),
            source: unescape(source),
        });
    }
    found
}

/// "/run/media/x/stick" is called "Stick"
fn called(path: &str) -> String {
    let last = path.rsplit('/').next().unwrap_or_default();
    let mut letters = last.chars();
    match letters.next() {
        None => "System".into(),
        Some(first) => first.to_uppercase().chain(letters).collect(),
    }
}

/// The disks of a table of mounts, that of the system first and then by path. The system is always
/// there, whatever it stands on
fn list(table: &str) -> Vec<Disk> {
    let mut found: Vec<(String, String)> = vec![(String::new(), "/".into())];
    for mount in mounts(table) {
        if mount.path == "/" {
            found[0].0 = mount.device;
        } else if mount.is_disk() {
            match found.iter_mut().find(|(device, _)| *device == mount.device) {
                Some((_, path)) if path.len() <= mount.path.len() => {}
                Some((_, path)) => *path = mount.path,
                None => found.push((mount.device, mount.path)),
            }
        }
    }
    // The system may stand after its other places in the table
    let system = found[0].0.clone();
    found.retain(|(device, path)| path == "/" || *device != system);
    found[1..].sort_by(|a, b| a.1.cmp(&b.1));
    let names: Vec<String> = found.iter().map(|(_, path)| called(path)).collect();
    found
        .into_iter()
        .enumerate()
        .map(|(at, (_, path))| {
            // Two of the same name: the place tells them apart
            let twin = at > 0 && names.iter().filter(|n| **n == names[at]).count() > 1;
            let name = if twin {
                path.clone()
            } else {
                names[at].clone()
            };
            Disk { path, name }
        })
        .collect()
}

/// Where something is mounted below `path`
pub fn below(path: &str) -> Vec<PathBuf> {
    let table = std::fs::read_to_string(TABLE).unwrap_or_default();
    inside(&table, path)
}

fn inside(table: &str, path: &str) -> Vec<PathBuf> {
    mounts(table)
        .into_iter()
        .map(|m| PathBuf::from(m.path))
        .filter(|p| p.starts_with(path) && p.as_os_str() != path)
        .collect()
}

/// The space of the file system of `path`, asked here and now
pub fn space(path: &str) -> Option<Space> {
    let c = CString::new(path).ok()?;
    // SAFETY: statvfs is plain data, all zero is a valid value of it
    let mut stat: libc::statvfs = unsafe { std::mem::zeroed() };
    // SAFETY: c is a valid NUL-terminated path and stat a valid, writable statvfs
    if unsafe { libc::statvfs(c.as_ptr(), &mut stat) } != 0 || stat.f_blocks == 0 {
        return None;
    }
    let block = stat.f_frsize as u64;
    let size = stat.f_blocks as u64 * block;
    Some(Space {
        size,
        used: size.saturating_sub(stat.f_bfree as u64 * block),
        free: stat.f_bavail as u64 * block,
    })
}

/// `<id>-storage measure PATH`: the space of one disk as three numbers, for `ask`. It ends by itself
/// when nobody waits for it any more
pub fn answer(path: &str) -> Result<(), String> {
    // SAFETY: alarm has no preconditions; its signal ends the process
    unsafe { libc::alarm(2 * WAIT.as_secs() as u32) };
    let space = space(path).ok_or_else(|| format!("cannot measure {path}"))?;
    println!("{} {} {}", space.size, space.used, space.free);
    Ok(())
}

/// The space of a disk, asked in a process of its own: one that hangs in a dead drive cannot be
/// ended, and must not be this one. Without the disk of the system nothing would run, so that one is
/// asked directly and is there on the busiest machine too
fn ask(path: &str) -> Option<Space> {
    if path == "/" {
        return space(path);
    }
    let output = Command::new(std::env::current_exe().ok()?)
        .arg0(std::env::args_os().next()?)
        .args(["measure", path])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        .ok()?;
    read(&String::from_utf8_lossy(&output.stdout))
}

fn read(text: &str) -> Option<Space> {
    let numbers: Vec<u64> = text
        .split_whitespace()
        .map_while(|n| n.parse().ok())
        .collect();
    match numbers.as_slice() {
        &[size, used, free] if size > 0 => Some(Space { size, used, free }),
        _ => None,
    }
}

/// Each disk with its space, all asked at once; without those that have none or do not answer in time
fn measured(
    disks: Vec<Disk>,
    ask: impl Fn(&str) -> Option<Space> + Clone + Send + 'static,
    wait: Duration,
) -> Vec<(Disk, Space)> {
    let (send, answers) = mpsc::channel();
    for (at, disk) in disks.iter().enumerate() {
        let (send, ask, path) = (send.clone(), ask.clone(), disk.path.clone());
        thread::spawn(move || send.send((at, ask(&path))));
    }
    drop(send);
    let end = Instant::now() + wait;
    let mut spaces = vec![None; disks.len()];
    while let Ok((at, space)) = answers.recv_timeout(end.saturating_duration_since(Instant::now()))
    {
        spaces[at] = space;
    }
    disks
        .into_iter()
        .zip(spaces)
        .filter_map(|(disk, space)| Some((disk, space?)))
        .collect()
}

/// The disks that are there now, that of the system first
pub fn now() -> Vec<(Disk, Space)> {
    let table = std::fs::read_to_string(TABLE).unwrap_or_default();
    measured(list(&table), ask, WAIT)
}

/// Prints a line whenever a disk came or went, for as long as somebody reads them
pub fn watch() -> Result<(), String> {
    let failed = |e: std::io::Error| format!("{TABLE}: {e}");
    let mut file = File::open(TABLE).map_err(failed)?;
    let mut known = None;
    loop {
        let mut table = String::new();
        file.rewind().map_err(failed)?;
        file.read_to_string(&mut table).map_err(failed)?;
        let now = list(&table);
        if known.as_ref().is_some_and(|k| *k != now)
            && writeln!(std::io::stdout(), "changed").is_err()
        {
            return Ok(());
        }
        known = Some(now);
        let mut wait = [
            // The kernel wakes who waits on the table when a mount comes or goes
            libc::pollfd {
                fd: file.as_raw_fd(),
                events: libc::POLLPRI,
                revents: 0,
            },
            // Nobody reads any more: told without being asked for
            libc::pollfd {
                fd: libc::STDOUT_FILENO,
                events: 0,
                revents: 0,
            },
        ];
        // SAFETY: wait is an array of two valid pollfd, and its length is given
        if unsafe { libc::poll(wait.as_mut_ptr(), wait.len() as libc::nfds_t, -1) } < 0 {
            let e = std::io::Error::last_os_error();
            if e.kind() != std::io::ErrorKind::Interrupted {
                return Err(format!("poll: {e}"));
            }
        }
        if wait[1].revents != 0 {
            return Ok(());
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The table of a machine of its own btrfs, as the kernel writes it
    const SYSTEM: &str = "\
41 1 0:34 /@root / rw,noatime shared:1 - btrfs /dev/nvme0n1p2 rw,subvol=/@root
43 41 0:29 / /run rw,nosuid,nodev shared:2 - tmpfs tmpfs rw,mode=755
49 41 0:34 /@nix /nix rw,noatime shared:7 - btrfs /dev/nvme0n1p2 rw,subvol=/@nix
53 49 0:34 /@nix/store /nix/store ro,noatime shared:8 - btrfs /dev/nvme0n1p2 rw,subvol=/@nix
46 41 0:43 / /proc rw,relatime shared:13 - proc proc rw
69 41 259:1 / /boot rw,relatime shared:66 - vfat /dev/nvme0n1p1 rw,fmask=0077
70 41 0:34 /@home /home rw,noatime shared:67 - btrfs /dev/nvme0n1p2 rw,subvol=/@home
71 70 0:34 /@home-snapshots /home/.snapshots rw,noatime shared:68 - btrfs /dev/nvme0n1p2 rw
";
    const DATA: &str =
        "80 41 0:51 /@data /data rw,noatime shared:70 - btrfs /dev/nvme1n1p1 rw,subvol=/@data\n";
    const STICK: &str =
        "90 43 8:17 / /run/media/x/stick rw,nosuid,nodev shared:90 - vfat /dev/sdb1 rw,uid=1000\n";

    fn found(table: &str) -> Vec<(String, String)> {
        list(table).into_iter().map(|d| (d.path, d.name)).collect()
    }
    fn named(pairs: &[(&str, &str)]) -> Vec<(String, String)> {
        pairs
            .iter()
            .map(|(path, name)| (path.to_string(), name.to_string()))
            .collect()
    }

    #[test]
    fn many_subvolumes_are_one_disk() {
        assert_eq!(found(SYSTEM), named(&[("/", "System")]));
        assert_eq!(
            found(&format!("{SYSTEM}{DATA}")),
            named(&[("/", "System"), ("/data", "Data")])
        );
        // Of a second one the shortest place counts, in whatever order they come
        let games = "81 80 0:51 /@games /data/games rw shared:71 - btrfs /dev/nvme1n1p1 rw\n";
        assert_eq!(found(&format!("{SYSTEM}{games}{DATA}")).len(), 2);
        assert_eq!(found(&format!("{SYSTEM}{games}{DATA}"))[1].0, "/data");
        // The system is first and one, also where its other places stand before it
        let late =
            "99 1 0:51 / /home rw - btrfs /dev/sda2 rw\n99 1 0:51 / / rw - btrfs /dev/sda2 rw\n";
        assert_eq!(found(late), named(&[("/", "System")]));
    }

    #[test]
    fn a_stick_is_a_disk_and_what_the_machine_starts_from_is_not() {
        assert_eq!(
            found(&format!("{SYSTEM}{STICK}")),
            named(&[("/", "System"), ("/run/media/x/stick", "Stick")])
        );
        for boot in ["/boot", "/boot/efi", "/efi"] {
            let line = format!("91 41 8:1 / {boot} rw - ext4 /dev/sda1 rw\n");
            assert_eq!(found(&format!("{SYSTEM}{line}")).len(), 1, "{boot}");
        }
        let near = "91 41 8:1 / /bootcamp rw - ntfs3 /dev/sda3 rw\n";
        assert_eq!(found(&format!("{SYSTEM}{near}"))[1].1, "Bootcamp");
    }

    #[test]
    fn network_programs_and_images_are_no_disks() {
        let others = "\
100 41 0:60 / /mnt/nas rw - nfs4 nas:/files rw,addr=192.0.2.1
101 41 0:61 / /mnt/share rw - cifs //nas/share rw
102 41 0:62 / /mnt/far rw - fuse.sshfs x@far:/ rw,user_id=1000
103 41 0:63 / /mnt/cloud rw - fuse.rclone cloud: rw
104 43 0:64 / /run/user/1000/doc rw - fuse.portal portal rw
105 43 0:65 / /tmp/.mount_app ro - fuse /dev/fuse ro
106 41 7:0 / /snap/core ro - squashfs /dev/loop0 ro
107 43 11:0 / /run/media/x/disc ro - iso9660 /dev/sr0 ro
108 41 0:66 / /mnt/later rw - autofs systemd-1 rw,fd=92
109 41 0:67 / /var/lib/x/merged rw - overlay overlay rw
";
        assert_eq!(
            found(&format!("{SYSTEM}{others}")),
            named(&[("/", "System")])
        );
        // NTFS through FUSE stands on a device all the same
        let windows = "110 41 8:3 / /mnt/windows rw - fuseblk /dev/sda3 rw\n";
        assert_eq!(found(&format!("{SYSTEM}{windows}"))[1].1, "Windows");
    }

    #[test]
    fn a_path_with_a_space_and_other_odd_ones() {
        let table = r"41 1 0:34 / / rw - btrfs /dev/sda2 rw
90 43 8:17 / /run/media/x/My\040old\040stick rw - exfat /dev/sdb1 rw
91 43 8:33 / /run/media/x/tab\011back\134slash rw - exfat /dev/sdc1 rw
92 43 8:49 / /run/media/x/über rw - exfat /dev/sdd1 rw
";
        assert_eq!(
            found(table)[1..],
            named(&[
                ("/run/media/x/My old stick", "My old stick"),
                ("/run/media/x/tab\tback\\slash", "Tab\tback\\slash"),
                ("/run/media/x/über", "Über"),
            ])
        );
        assert_eq!(unescape(r"end\04"), r"end\04");
        assert_eq!(unescape("\\é"), "\\é");
    }

    #[test]
    fn two_of_the_same_name_are_told_apart_by_their_place() {
        let table = format!(
            "{SYSTEM}{STICK}95 41 8:33 / /mnt/stick rw - ext4 /dev/sdc1 rw\n96 41 8:49 / /mnt/system rw - ext4 /dev/sdd1 rw\n"
        );
        assert_eq!(
            found(&table),
            named(&[
                ("/", "System"),
                ("/mnt/stick", "/mnt/stick"),
                ("/mnt/system", "/mnt/system"),
                ("/run/media/x/stick", "/run/media/x/stick"),
            ])
        );
    }

    #[test]
    fn what_is_covered_is_not_there() {
        let covered = "97 41 0:70 / /data rw - tmpfs tmpfs rw\n";
        assert_eq!(found(&format!("{SYSTEM}{DATA}{covered}")).len(), 1);
    }

    #[test]
    fn the_system_is_there_without_a_device_and_without_a_table() {
        let live = "30 1 0:28 / / rw - overlay overlay rw\n31 30 7:1 / /nix/.ro-store ro - squashfs /dev/loop1 ro\n";
        assert_eq!(found(live), named(&[("/", "System")]));
        assert_eq!(found(""), named(&[("/", "System")]));
        assert_eq!(
            found("half a line - \n\n1 2 3 - x"),
            named(&[("/", "System")])
        );
    }

    #[test]
    fn one_that_does_not_answer_holds_nobody_up() {
        let disks = list(&format!("{SYSTEM}{DATA}{STICK}"));
        let space = Space {
            size: 10,
            used: 4,
            free: 5,
        };
        let begin = Instant::now();
        let got = measured(
            disks,
            move |path| match path {
                "/data" => {
                    thread::sleep(Duration::from_secs(30));
                    None
                }
                "/" => Some(space),
                _ => None,
            },
            Duration::from_millis(200),
        );
        assert!(begin.elapsed() < Duration::from_secs(5));
        assert_eq!(got.len(), 1);
        assert_eq!((got[0].0.path.as_str(), got[0].1), ("/", space));
    }

    #[test]
    fn the_answer_of_a_measurement() {
        let space = space("/").unwrap();
        assert!(space.size > 0 && space.used <= space.size && space.free <= space.size);
        assert_eq!(super::space("/nowhere/at/all"), None);
        assert_eq!(
            read("10 4 5\n"),
            Some(Space {
                size: 10,
                used: 4,
                free: 5
            })
        );
        for bad in ["", "0 0 0\n", "10 4", "10 four 5"] {
            assert_eq!(read(bad), None, "{bad}");
        }
    }

    #[test]
    fn what_is_mounted_inside() {
        let table = format!(
            "{SYSTEM}{DATA}98 80 0:71 / /data/far rw - nfs4 nas:/ rw\n99 41 0:72 / /database rw - tmpfs tmpfs rw\n"
        );
        assert_eq!(inside(&table, "/data"), [PathBuf::from("/data/far")]);
        assert!(inside(&table, "/").contains(&PathBuf::from("/data")));
    }
}
