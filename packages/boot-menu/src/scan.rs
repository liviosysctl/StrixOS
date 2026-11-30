//! Finding the other ESPs and what can be started from them. Partitions come from sysfs, their
//! type and file system from blkid, which reads the disk itself: the udev database is not there
//! in the chroot of the installer. Each other ESP is mounted read-only for a moment.

use crate::menu::{Entry, Scheme};
use std::collections::HashMap;
use std::ffi::CString;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

const BLKID: &str = match option_env!("BLKID") {
    Some(path) => path,
    None => "blkid",
};
const ESP_GPT: &str = "c12a7328-f81f-11d2-ba4b-00a0c93ec93b";
const ESP_DOS: &str = "0xef";

/// The entries of every other system, and what could not be looked at
pub fn others(own_esp: &Path, id: &str, distro: &str) -> Result<(Vec<Entry>, Vec<String>), String> {
    let mountinfo = fs::read_to_string("/proc/self/mountinfo")
        .map_err(|e| format!("cannot read /proc/self/mountinfo: {e}"))?;
    let own = mounted_device(&mountinfo, own_esp)
        .ok_or_else(|| format!("{} is not mounted", own_esp.display()))?;

    let partitions = partitions();
    let own_disk = partitions
        .iter()
        .find(|p| p.dev == own)
        .map(|p| p.disk.clone())
        .ok_or_else(|| format!("the ESP at {} is not a partition", own_esp.display()))?;

    let mut entries = Vec::new();
    let mut warnings = Vec::new();
    for part in partitions
        .iter()
        .filter(|p| p.dev != own && internal(&p.disk))
    {
        let node = PathBuf::from("/dev").join(&part.name);
        let Some(esp) = probe(&node) else { continue };
        let at =
            std::env::temp_dir().join(format!("boot-menu-{}-{}", std::process::id(), part.name));
        let mounted = match Mounted::new(&node, &at) {
            Ok(m) => m,
            Err(e) => {
                warnings.push(format!("{} left out: {e}", node.display()));
                continue;
            }
        };
        for system in systems(&mounted.0, &esp.label, id, distro) {
            entries.push(Entry {
                title: system.title,
                class: system.class,
                path: system.path,
                uuid: esp.uuid.clone(),
                scheme: esp.scheme,
                number: esp.number,
                same_disk: part.disk == own_disk,
            });
        }
    }
    Ok((entries, warnings))
}

/// The device ("major:minor") mounted at `point`, from /proc/self/mountinfo
fn mounted_device(mountinfo: &str, point: &Path) -> Option<String> {
    let point = point.to_str()?.trim_end_matches('/');
    let point = if point.is_empty() { "/" } else { point };
    mountinfo.lines().rev().find_map(|line| {
        let fields: Vec<&str> = line.split(' ').collect();
        (fields.len() > 4 && unescape(fields[4]) == point).then(|| fields[2].to_string())
    })
}

/// mountinfo writes space, tab, newline and backslash as octal escapes
fn unescape(field: &str) -> String {
    let bytes = field.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        let octal = bytes.get(i + 1..i + 4).and_then(|d| {
            std::str::from_utf8(d)
                .ok()
                .and_then(|d| u8::from_str_radix(d, 8).ok())
        });
        match (bytes[i], octal) {
            (b'\\', Some(byte)) => {
                out.push(byte);
                i += 4;
            }
            (byte, _) => {
                out.push(byte);
                i += 1;
            }
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

struct Partition {
    name: String,
    dev: String,
    disk: String,
}

fn partitions() -> Vec<Partition> {
    let Ok(dir) = fs::read_dir("/sys/class/block") else {
        return Vec::new();
    };
    let mut found: Vec<Partition> = dir
        .flatten()
        .filter(|e| e.path().join("partition").exists())
        .filter_map(|e| {
            let name = e.file_name().to_string_lossy().into_owned();
            let dev = fs::read_to_string(e.path().join("dev")).ok()?;
            let real = fs::canonicalize(e.path()).ok()?;
            let disk = real.parent()?.file_name()?.to_string_lossy().into_owned();
            Some(Partition {
                name,
                dev: dev.trim().to_string(),
                disk,
            })
        })
        .collect();
    found.sort_by(|a, b| a.name.cmp(&b.name));
    found
}

/// A disk built into the machine: not a stick (removable or on USB) and not a virtual device
fn internal(disk: &str) -> bool {
    let sys = Path::new("/sys/block").join(disk);
    let removable = fs::read_to_string(sys.join("removable")).is_ok_and(|r| r.trim() == "1");
    let usb = fs::canonicalize(&sys).is_ok_and(|p| p.to_string_lossy().contains("/usb"));
    sys.join("device").exists() && !removable && !usb
}

struct Esp {
    scheme: Scheme,
    number: u32,
    uuid: String,
    label: String,
}

/// An ESP with a FAT file system, from blkid's low-level probe
fn probe(node: &Path) -> Option<Esp> {
    let out = Command::new(BLKID)
        .args(["-p", "-o", "export"])
        .arg(node)
        .output()
        .ok()?;
    esp(&String::from_utf8_lossy(&out.stdout))
}

fn esp(export: &str) -> Option<Esp> {
    let values: HashMap<&str, &str> = export
        .lines()
        .filter_map(|line| line.split_once('='))
        .collect();
    let scheme = match (
        *values.get("PART_ENTRY_SCHEME")?,
        values.get("PART_ENTRY_TYPE")?.to_ascii_lowercase().as_str(),
    ) {
        ("gpt", ESP_GPT) => Scheme::Gpt,
        ("dos", ESP_DOS) => Scheme::Dos,
        _ => return None,
    };
    if *values.get("TYPE")? != "vfat" {
        return None;
    }
    Some(Esp {
        scheme,
        number: values.get("PART_ENTRY_NUMBER")?.parse().ok()?,
        uuid: values.get("UUID")?.to_string(),
        label: values
            .get("PART_ENTRY_NAME")
            .unwrap_or(&"")
            .replace("\\x20", " "),
    })
}

/// A file system mounted read-only until it is dropped
struct Mounted(PathBuf);

impl Mounted {
    fn new(node: &Path, at: &Path) -> Result<Self, String> {
        fs::create_dir_all(at).map_err(|e| format!("cannot make {}: {e}", at.display()))?;
        let c = |p: &Path| CString::new(p.as_os_str().as_encoded_bytes()).unwrap_or_default();
        let (source, target, kind) = (c(node), c(at), CString::new("vfat").unwrap_or_default());
        let flags = libc::MS_RDONLY | libc::MS_NOSUID | libc::MS_NODEV | libc::MS_NOEXEC;
        // SAFETY: the strings live until the call returns, no data is passed
        let rc = unsafe {
            libc::mount(
                source.as_ptr(),
                target.as_ptr(),
                kind.as_ptr(),
                flags,
                std::ptr::null(),
            )
        };
        if rc != 0 {
            let error = std::io::Error::last_os_error();
            let _ = fs::remove_dir(at);
            return Err(format!("cannot mount it: {error}"));
        }
        Ok(Self(at.to_path_buf()))
    }
}

impl Drop for Mounted {
    fn drop(&mut self) {
        if let Ok(target) = CString::new(self.0.as_os_str().as_encoded_bytes()) {
            // SAFETY: a valid C string for the duration of the call
            unsafe { libc::umount2(target.as_ptr(), 0) };
        }
        let _ = fs::remove_dir(&self.0);
    }
}

/// What can be started from one ESP
#[derive(Debug, PartialEq)]
pub struct System {
    pub title: String,
    pub class: String,
    pub path: String,
}

/// Windows, another install of the distro, and other systems with shim or GRUB of their own
fn systems(root: &Path, label: &str, id: &str, distro: &str) -> Vec<System> {
    let mut found = Vec::new();
    if let Some(path) = find(root, &["EFI", "Microsoft", "Boot", "bootmgfw.efi"]) {
        found.push(System {
            title: "Windows".into(),
            class: "windows".into(),
            path,
        });
    }

    let ours = find(root, &["grub", id]).is_some() || label.starts_with(&format!("{id}-esp-"));
    if ours && let Some(path) = find(root, &["EFI", "BOOT", "BOOTX64.EFI"]) {
        let named = fs::read_to_string(root.join("grub").join(id).join("name"))
            .ok()
            .map(|n| clean(&n))
            .filter(|n| !n.is_empty());
        found.push(System {
            title: named.unwrap_or_else(|| format!("{distro} (other install)")),
            class: id.to_string(),
            path,
        });
    }

    let mut vendors: Vec<String> = fs::read_dir(root.join("EFI"))
        .into_iter()
        .flatten()
        .flatten()
        .filter(|e| e.path().is_dir())
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .filter(|n| !n.eq_ignore_ascii_case("Microsoft") && !n.eq_ignore_ascii_case("BOOT"))
        .collect();
    vendors.sort();
    for vendor in vendors {
        let loader = ["shimx64.efi", "grubx64.efi"]
            .iter()
            .find_map(|file| find(root, &["EFI", &vendor, file]));
        if let Some(path) = loader {
            let title = clean(&capitalised(&vendor));
            if !title.is_empty() {
                found.push(System {
                    title,
                    class: "os".into(),
                    path,
                });
            }
        }
    }
    found
}

/// The path of a file under `root` with any letter case, as GRUB is to load it
fn find(root: &Path, parts: &[&str]) -> Option<String> {
    let mut at = root.to_path_buf();
    let mut path = String::new();
    for part in parts {
        let name = fs::read_dir(&at)
            .ok()?
            .flatten()
            .map(|e| e.file_name().to_string_lossy().into_owned())
            .find(|n| n.eq_ignore_ascii_case(part))?;
        at.push(&name);
        path.push('/');
        path.push_str(&name);
    }
    Some(path)
}

fn capitalised(word: &str) -> String {
    let mut chars = word.chars();
    chars
        .next()
        .map(|c| c.to_uppercase().chain(chars).collect())
        .unwrap_or_default()
}

/// A title that is safe inside single quotes in grub.cfg and short enough for the menu
fn clean(text: &str) -> String {
    let kept: String = text
        .chars()
        .map(|c| if c.is_whitespace() { ' ' } else { c })
        .filter(|c| c.is_alphanumeric() || " .,()+-_".contains(*c))
        .collect();
    kept.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(48)
        .collect::<String>()
        .trim()
        .to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tree(name: &str, files: &[&str]) -> PathBuf {
        let root = std::env::temp_dir().join(format!("boot-menu-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        for file in files {
            let path = root.join(file);
            fs::create_dir_all(path.parent().unwrap()).unwrap();
            fs::write(path, "").unwrap();
        }
        root
    }

    #[test]
    fn finds_the_device_mounted_at_the_esp() {
        let info = "\
22 1 0:21 / / rw,relatime - btrfs /dev/mapper/root rw
40 22 259:5 / /boot rw,relatime - vfat /dev/nvme0n1p5 rw
41 22 259:9 / /mnt/my\\040disk rw - ext4 /dev/sda1 rw";
        assert_eq!(
            mounted_device(info, Path::new("/boot")).as_deref(),
            Some("259:5")
        );
        assert_eq!(
            mounted_device(info, Path::new("/boot/")).as_deref(),
            Some("259:5")
        );
        assert_eq!(
            mounted_device(info, Path::new("/mnt/my disk")).as_deref(),
            Some("259:9")
        );
        assert_eq!(mounted_device(info, Path::new("/efi")), None);
    }

    #[test]
    fn knows_an_esp_by_its_type_and_file_system() {
        let windows = "DEVNAME=/dev/nvme0n1p1\nUUID=4A1B-2C3D\nTYPE=vfat\nPART_ENTRY_SCHEME=gpt\n\
            PART_ENTRY_NAME=EFI\\x20system\\x20partition\n\
            PART_ENTRY_TYPE=C12A7328-F81F-11D2-BA4B-00A0C93EC93B\nPART_ENTRY_NUMBER=1\n";
        let found = esp(windows).unwrap();
        assert_eq!((found.scheme, found.number), (Scheme::Gpt, 1));
        assert_eq!(
            (found.uuid.as_str(), found.label.as_str()),
            ("4A1B-2C3D", "EFI system partition")
        );

        let mbr = "UUID=1234-ABCD\nTYPE=vfat\nPART_ENTRY_SCHEME=dos\nPART_ENTRY_TYPE=0xef\nPART_ENTRY_NUMBER=2\n";
        assert_eq!(esp(mbr).unwrap().scheme, Scheme::Dos);

        let data = "UUID=x\nTYPE=ntfs\nPART_ENTRY_SCHEME=gpt\n\
            PART_ENTRY_TYPE=ebd0a0a2-b9e5-4433-87c0-68b6b72699c7\nPART_ENTRY_NUMBER=3\n";
        assert!(esp(data).is_none());
        let not_fat = "UUID=x\nTYPE=ext4\nPART_ENTRY_SCHEME=gpt\nPART_ENTRY_TYPE=c12a7328-f81f-11d2-ba4b-00a0c93ec93b\nPART_ENTRY_NUMBER=1\n";
        assert!(esp(not_fat).is_none());
    }

    #[test]
    fn finds_windows_on_its_esp_but_not_the_tools_of_the_maker() {
        let root = tree(
            "windows",
            &[
                "EFI/Microsoft/Boot/bootmgfw.efi",
                "EFI/HP/BIOSUpdate/HpBiosUpdate.efi",
                "EFI/Boot/bootx64.efi",
            ],
        );
        let found = systems(&root, "EFI system partition", "strix", "Strix");
        assert_eq!(
            found,
            vec![System {
                title: "Windows".into(),
                class: "windows".into(),
                path: "/EFI/Microsoft/Boot/bootmgfw.efi".into(),
            }]
        );
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn finds_another_install_by_its_name_or_else_by_its_label() {
        let root = tree(
            "named",
            &["EFI/BOOT/BOOTX64.EFI", "grub/strix/theme/theme.txt"],
        );
        fs::write(root.join("grub/strix/name"), "Strix 1.2.0\n").unwrap();
        let found = systems(&root, "", "strix", "Strix");
        assert_eq!(
            (found[0].title.as_str(), found[0].class.as_str()),
            ("Strix 1.2.0", "strix")
        );
        assert_eq!(found[0].path, "/EFI/BOOT/BOOTX64.EFI");
        fs::remove_dir_all(root).unwrap();

        let root = tree("unnamed", &["EFI/BOOT/BOOTX64.EFI"]);
        let found = systems(&root, "strix-esp-4f2a", "strix", "Strix");
        assert_eq!(found[0].title, "Strix (other install)");
        // Without either sign it is a stranger's fallback path, not a system
        assert!(systems(&root, "", "strix", "Strix").is_empty());
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn finds_other_systems_by_their_shim_or_grub() {
        let root = tree(
            "vendors",
            &[
                "EFI/ubuntu/shimx64.efi",
                "EFI/ubuntu/grubx64.efi",
                "EFI/fedora/grubx64.efi",
            ],
        );
        let found = systems(&root, "", "strix", "Strix");
        let got: Vec<(&str, &str)> = found
            .iter()
            .map(|s| (s.title.as_str(), s.path.as_str()))
            .collect();
        assert_eq!(
            got,
            vec![
                ("Fedora", "/EFI/fedora/grubx64.efi"),
                ("Ubuntu", "/EFI/ubuntu/shimx64.efi")
            ]
        );
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn titles_lose_quotes_and_stay_short() {
        assert_eq!(clean("Strix 'evil' \"x\"; reboot\n"), "Strix evil x reboot");
        assert_eq!(clean(&"a".repeat(80)).len(), 48);
        assert_eq!(clean("  \t "), "");
    }
}
