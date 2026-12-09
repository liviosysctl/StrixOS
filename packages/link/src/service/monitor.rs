//! How busy the desktop is, read from /proc and /sys: the processor, the memory, the disks, the
//! temperature, and the processes that take the most. Nothing is read unless a phone watches,
//! except the look at disk and temperature once a minute for the warnings.

use std::collections::{HashMap, HashSet};
use std::os::unix::fs::MetadataExt;
use std::time::Instant;

use link::{Disk, Process, Stats};

/// How many of the busiest processes, and of the largest, the phone gets.
const TOP: usize = 6;
/// A disk this full is worth a warning; the next one comes after it was below `DISK_CALM` again.
const DISK_FULL: f64 = 0.90;
const DISK_CALM: f64 = 0.85;
/// The processor this hot at two looks in a row is worth a warning (degrees Celsius).
const HOT: f32 = 90.0;
const COOL: f32 = 80.0;

fn read(path: &str) -> Option<String> {
    std::fs::read_to_string(path).ok()
}

/// The busy and the whole time of all cores from the first line of /proc/stat, in ticks, and
/// the number of cores.
fn processor(stat: &str) -> (u64, u64, u32) {
    let times: Vec<u64> = stat
        .lines()
        .next()
        .unwrap_or_default()
        .split_whitespace()
        .skip(1)
        .take(8)
        .filter_map(|t| t.parse().ok())
        .collect();
    let total: u64 = times.iter().sum();
    // idle and waiting for the disk
    let idle = times.get(3).copied().unwrap_or(0) + times.get(4).copied().unwrap_or(0);
    let cores = stat
        .lines()
        .filter(|l| l.starts_with("cpu") && l.as_bytes().get(3).is_some_and(u8::is_ascii_digit))
        .count();
    (total - idle, total, cores as u32)
}

/// A value of /proc/meminfo in bytes.
fn memory(info: &str, name: &str) -> u64 {
    info.lines()
        .find_map(|line| line.strip_prefix(name)?.strip_prefix(':'))
        .and_then(|rest| rest.split_whitespace().next()?.parse::<u64>().ok())
        .map_or(0, |kib| kib * 1024)
}

/// Ticks of processor time, start time in ticks and pages in memory, from /proc/<pid>/stat. The
/// name stands in brackets before them and may hold spaces and brackets itself.
fn process_times(stat: &str) -> Option<(u64, u64, u64)> {
    let fields: Vec<&str> = stat[stat.rfind(')')? + 1..].split_whitespace().collect();
    let number = |i: usize| fields.get(i)?.parse::<u64>().ok();
    Some((number(11)? + number(12)?, number(19)?, number(21)?))
}

/// The name of a program from its command line: the file it was started as, without the dot and
/// the "-wrapped" Nix gives the real program behind a wrapper.
fn program(cmdline: &str) -> Option<String> {
    let first = cmdline.split('\0').next().filter(|a| !a.is_empty())?;
    let name = first.rsplit('/').next().unwrap_or(first);
    let name = name.strip_suffix("-wrapped").unwrap_or(name);
    Some(name.trim_start_matches('.').to_owned())
}

/// The temperature of the processor: the sensor of the processor itself where there is one,
/// else the warmest zone the firmware names.
pub fn temperature() -> Option<f32> {
    let milli = |path: std::path::PathBuf| {
        std::fs::read_to_string(path)
            .ok()?
            .trim()
            .parse::<f32>()
            .ok()
            .map(|t| t / 1000.0)
    };
    let sensors = std::fs::read_dir("/sys/class/hwmon").ok();
    let own = sensors.into_iter().flatten().flatten().find_map(|sensor| {
        let name = std::fs::read_to_string(sensor.path().join("name")).ok()?;
        ["coretemp", "k10temp", "zenpower", "cpu_thermal"]
            .contains(&name.trim())
            .then(|| milli(sensor.path().join("temp1_input")))?
    });
    own.or_else(|| {
        std::fs::read_dir("/sys/class/thermal")
            .ok()?
            .flatten()
            .filter_map(|zone| milli(zone.path().join("temp")))
            .reduce(f32::max)
    })
}

/// The disks of the machine, each once however many of its folders are mounted: the name of
/// the device decides, and the shortest place it is mounted at names it.
fn mounted(mounts: &str) -> Vec<String> {
    let mut places: HashMap<&str, &str> = HashMap::new();
    for line in mounts.lines() {
        let mut fields = line.split_whitespace();
        let (Some(device), Some(place), Some(kind)) = (fields.next(), fields.next(), fields.next())
        else {
            continue;
        };
        // the boot partition and read-only images are never what fills up
        if !device.starts_with("/dev/") || ["vfat", "squashfs", "iso9660", "erofs"].contains(&kind)
        {
            continue;
        }
        let known = places.entry(device).or_insert(place);
        if place.len() < known.len() {
            *known = place;
        }
    }
    let mut places: Vec<String> = places.into_values().map(str::to_owned).collect();
    places.sort();
    places
}

fn disk(mount: &str) -> Option<Disk> {
    let path = std::ffi::CString::new(mount).ok()?;
    let mut stat: libc::statvfs = unsafe { std::mem::zeroed() };
    // SAFETY: `path` is a C string and `stat` is a struct of the size statvfs fills
    if unsafe { libc::statvfs(path.as_ptr(), &mut stat) } != 0 || stat.f_blocks == 0 {
        return None;
    }
    let block = stat.f_frsize as u64;
    let total = stat.f_blocks as u64 * block;
    Some(Disk {
        mount: mount.to_owned(),
        // what the owner cannot use counts as used, as `df` shows it
        used: total.saturating_sub(stat.f_bavail as u64 * block),
        total,
    })
}

pub fn disks() -> Vec<Disk> {
    mounted(&read("/proc/mounts").unwrap_or_default())
        .iter()
        .filter_map(|mount| disk(mount))
        .collect()
}

/// Takes one look after another; the share of the processor is what happened in between.
pub struct Sampler {
    busy: u64,
    total: u64,
    at: Instant,
    /// Ticks of each process at the look before, with its start: a pid that was given again is
    /// another process.
    before: HashMap<u32, (u64, u64)>,
    uid: u32,
    ticks_per_second: f64,
    page: u64,
}

impl Sampler {
    pub fn new() -> Self {
        // SAFETY: both only read constants of the system
        let (ticks, page) = unsafe {
            (
                libc::sysconf(libc::_SC_CLK_TCK),
                libc::sysconf(libc::_SC_PAGESIZE),
            )
        };
        Self {
            busy: 0,
            total: 0,
            at: Instant::now(),
            before: HashMap::new(),
            uid: unsafe { libc::getuid() },
            ticks_per_second: if ticks > 0 { ticks as f64 } else { 100.0 },
            page: u64::try_from(page).unwrap_or(4096),
        }
    }

    /// The first look only sets the mark the second one measures from.
    pub fn sample(&mut self) -> Stats {
        let (busy, total, cores) = processor(&read("/proc/stat").unwrap_or_default());
        let whole = total.saturating_sub(self.total);
        let cpu = if whole > 0 && self.total > 0 {
            busy.saturating_sub(self.busy) as f32 / whole as f32 * 100.0
        } else {
            0.0
        };
        let seconds = self.at.elapsed().as_secs_f64().max(0.05);
        let processes = self.processes(seconds);
        (self.busy, self.total, self.at) = (busy, total, Instant::now());

        let info = read("/proc/meminfo").unwrap_or_default();
        let (memory_total, swap_total) = (memory(&info, "MemTotal"), memory(&info, "SwapTotal"));
        Stats {
            cpu,
            cores,
            memory_used: memory_total.saturating_sub(memory(&info, "MemAvailable")),
            memory_total,
            swap_used: swap_total.saturating_sub(memory(&info, "SwapFree")),
            swap_total,
            temperature: temperature(),
            disks: disks(),
            processes,
        }
    }

    /// Every process with a command line (the kernel's own have none), then the busiest and the
    /// largest of them.
    fn processes(&mut self, seconds: f64) -> Vec<Process> {
        let mut now = HashMap::new();
        let mut all = Vec::new();
        for entry in std::fs::read_dir("/proc").into_iter().flatten().flatten() {
            let Some(pid) = entry
                .file_name()
                .to_str()
                .and_then(|n| n.parse::<u32>().ok())
            else {
                continue;
            };
            let dir = entry.path();
            let Some((ticks, started, pages)) = std::fs::read_to_string(dir.join("stat"))
                .ok()
                .and_then(|stat| process_times(&stat))
            else {
                continue;
            };
            let Some(name) = std::fs::read_to_string(dir.join("cmdline"))
                .ok()
                .and_then(|cmdline| program(&cmdline))
            else {
                continue;
            };
            now.insert(pid, (started, ticks));
            let spent = match self.before.get(&pid) {
                Some((same, before)) if *same == started => ticks.saturating_sub(*before),
                _ => 0,
            };
            all.push(Process {
                pid,
                started,
                name,
                cpu: (spent as f64 / self.ticks_per_second / seconds * 100.0) as f32,
                memory: pages * self.page,
                own: entry.metadata().is_ok_and(|meta| meta.uid() == self.uid),
            });
        }
        self.before = now;

        let mut chosen = HashSet::new();
        all.sort_by_key(|process| std::cmp::Reverse(process.memory));
        chosen.extend(all.iter().take(TOP).map(|p| p.pid));
        all.sort_by(|a, b| b.cpu.total_cmp(&a.cpu));
        chosen.extend(all.iter().take(TOP).map(|p| p.pid));
        all.retain(|p| chosen.contains(&p.pid));
        all
    }
}

/// Asks a process of the owner to end (SIGTERM), if it still is the one the phone saw.
pub fn end(pid: u32, started: u64) -> bool {
    let same = std::fs::read_to_string(format!("/proc/{pid}/stat"))
        .ok()
        .and_then(|stat| process_times(&stat))
        .is_some_and(|(_, start, _)| start == started);
    let own = std::fs::metadata(format!("/proc/{pid}"))
        .is_ok_and(|meta| meta.uid() == unsafe { libc::getuid() });
    let Ok(pid) = libc::pid_t::try_from(pid) else {
        return false;
    };
    // SAFETY: a signal to one process, checked to be the owner's own and no group (pid > 1)
    same && own && pid > 1 && unsafe { libc::kill(pid, libc::SIGTERM) } == 0
}

/// Remembers what it warned of, so a full disk or a hot processor is told once, not every minute.
#[derive(Default)]
pub struct Watchdog {
    full: HashSet<String>,
    hot_looks: u8,
    hot_told: bool,
}

/// 12.4 GB, 870 MB.
pub fn size(bytes: u64) -> String {
    const GB: f64 = 1024.0 * 1024.0 * 1024.0;
    let gb = bytes as f64 / GB;
    if gb >= 1.0 {
        format!("{gb:.1} GB")
    } else {
        format!("{:.0} MB", gb * 1024.0)
    }
}

impl Watchdog {
    /// Title and text of every warning that is new at this look.
    pub fn look(&mut self) -> Vec<(String, String)> {
        self.judge(&disks(), temperature())
    }

    fn judge(&mut self, disks: &[Disk], temperature: Option<f32>) -> Vec<(String, String)> {
        let mut warnings = Vec::new();
        for disk in disks {
            let share = disk.used as f64 / disk.total.max(1) as f64;
            if share >= DISK_FULL && self.full.insert(disk.mount.clone()) {
                warnings.push((
                    "The disk is almost full".to_owned(),
                    format!(
                        "{} has {} left of {}",
                        disk.mount,
                        size(disk.total - disk.used),
                        size(disk.total)
                    ),
                ));
            } else if share < DISK_CALM {
                self.full.remove(&disk.mount);
            }
        }
        match temperature {
            Some(t) if t >= HOT => {
                self.hot_looks = self.hot_looks.saturating_add(1);
                if self.hot_looks >= 2 && !self.hot_told {
                    self.hot_told = true;
                    warnings.push((
                        "The processor runs hot".to_owned(),
                        format!("{t:.0} °C for more than a minute"),
                    ));
                }
            }
            Some(t) if t < COOL => (self.hot_looks, self.hot_told) = (0, false),
            _ => self.hot_looks = 0,
        }
        warnings
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_processor_line_gives_busy_whole_and_cores() {
        let stat = "cpu  100 0 50 800 50 0 0 0 0 0\ncpu0 50 0 25 400 25 0 0 0 0 0\ncpu1 50 0 25 400 25 0 0 0 0 0\nintr 1\n";
        assert_eq!(processor(stat), (150, 1000, 2));
    }

    #[test]
    fn memory_is_read_in_bytes() {
        let info = "MemTotal:       32000000 kB\nMemAvailable:   24000000 kB\nSwapTotal: 0 kB\n";
        assert_eq!(memory(info, "MemTotal"), 32_000_000 * 1024);
        assert_eq!(memory(info, "MemAvailable"), 24_000_000 * 1024);
        assert_eq!(memory(info, "Missing"), 0);
    }

    #[test]
    fn a_process_is_read_past_a_name_with_spaces() {
        let stat = "42 (Web Content) S 1 42 42 0 -1 4194560 100 0 0 0 700 300 0 0 20 0 30 0 123456 999 2500 18446744073709551615";
        assert_eq!(process_times(stat), Some((1000, 123_456, 2500)));
    }

    #[test]
    fn a_wrapped_program_gets_its_own_name() {
        assert_eq!(
            program("/nix/store/x-ghostty/bin/.ghostty-wrapped\0-e\0").as_deref(),
            Some("ghostty")
        );
        assert_eq!(program("zen\0").as_deref(), Some("zen"));
        assert_eq!(program(""), None);
    }

    #[test]
    fn a_disk_is_listed_once_under_its_shortest_place() {
        let mounts = "/dev/nvme0n1p2 /nix btrfs rw 0 0\n/dev/nvme0n1p2 / btrfs rw 0 0\n/dev/nvme0n1p2 /home btrfs rw 0 0\n/dev/nvme0n1p1 /boot vfat rw 0 0\ntmpfs /run tmpfs rw 0 0\n/dev/sda1 /data ext4 rw 0 0\n";
        assert_eq!(mounted(mounts), ["/", "/data"]);
    }

    #[test]
    fn a_full_disk_and_a_hot_processor_are_told_once() {
        let gb = 1024 * 1024 * 1024;
        let disk = |used: u64| {
            [Disk {
                mount: "/".into(),
                used: used * gb,
                total: 100 * gb,
            }]
        };
        let mut dog = Watchdog::default();
        assert!(dog.judge(&disk(50), Some(60.0)).is_empty());
        let told = dog.judge(&disk(93), Some(95.0));
        assert_eq!(
            told,
            [(
                "The disk is almost full".to_owned(),
                "/ has 7.0 GB left of 100.0 GB".to_owned()
            )]
        );
        let told = dog.judge(&disk(94), Some(96.0));
        assert_eq!(told.len(), 1);
        assert_eq!(told[0].0, "The processor runs hot");
        assert!(dog.judge(&disk(95), Some(97.0)).is_empty());
        // both calm down, then it is news again
        assert!(dog.judge(&disk(80), Some(60.0)).is_empty());
        assert_eq!(dog.judge(&disk(92), Some(60.0)).len(), 1);
    }

    #[test]
    fn this_machine_can_be_sampled() {
        let mut sampler = Sampler::new();
        sampler.sample();
        let stats = sampler.sample();
        assert!(stats.cores > 0 && stats.memory_total > 0);
        assert!(stats.processes.iter().any(|p| p.own));
    }
}
