//! The firmware's boot entry for the new system. GRUB lies at the path every firmware starts
//! without a boot entry (EFI/BOOT/BOOTX64.EFI), but a firmware that has an entry for Windows
//! starts that one first. So the new system gets an entry of its own, first in the boot order.

use std::fs;
use std::path::Path;
use std::process::{Command, Stdio};

/// Where GRUB is on the ESP, as the firmware writes paths
const LOADER: &str = "\\EFI\\BOOT\\BOOTX64.EFI";

/// The numbers of the boot entries with the label `name` in what efibootmgr lists:
/// `Boot0003* Strix` or `Boot0003* Strix<TAB>HD(1,GPT,...)`, without the star when switched off
fn entries(listing: &str, name: &str) -> Vec<String> {
    let number = |line: &str| -> Option<String> {
        let rest = line.strip_prefix("Boot")?;
        let (number, rest) = rest.split_at_checked(4)?;
        if !number.bytes().all(|byte| byte.is_ascii_hexdigit()) {
            return None;
        }
        let label = rest.strip_prefix('*').unwrap_or(rest).strip_prefix(' ')?;
        let label = label.trim_start_matches(' ').split('\t').next()?;
        (label == name).then(|| number.to_string())
    };
    listing.lines().filter_map(number).collect()
}

/// The disk a partition is on and the partition's number, from what the kernel says about it
fn disk_and_part(partition: &Path) -> Option<(String, String)> {
    let device = fs::canonicalize(partition).ok()?;
    let block = Path::new("/sys/class/block").join(device.file_name()?);
    let number = fs::read_to_string(block.join("partition")).ok()?;
    // /sys/devices/.../block/sda/sda1: the folder above is the disk
    let disk = fs::canonicalize(&block).ok()?;
    let disk = disk.parent()?.file_name()?.to_str()?;
    Some((format!("/dev/{disk}"), number.trim().to_string()))
}

/// The commands for efibootmgr: first the entries of this name from an earlier installation go,
/// then the new one is made, which efibootmgr puts first in the boot order
fn commands(listing: &str, name: &str, disk: &str, part: &str) -> Vec<Vec<String>> {
    let text = |words: &[&str]| words.iter().map(|word| word.to_string()).collect();
    let mut commands: Vec<Vec<String>> = entries(listing, name)
        .iter()
        .map(|number| text(&["--quiet", "--bootnum", number, "--delete-bootnum"]))
        .collect();
    let create = ["--quiet", "--create", "--disk", disk, "--part", part];
    commands.push(text(
        &[&create[..], &["--label", name, "--loader", LOADER]].concat(),
    ));
    commands
}

/// Makes the boot entry `name` for the ESP `partition`. An error says why there is none; the
/// system then starts from the fallback path all the same.
pub fn make(name: &str, partition: &Path) -> Result<(), String> {
    if !Path::new("/sys/firmware/efi/efivars").is_dir() {
        return Err("no EFI variables".to_string());
    }
    let (disk, part) = disk_and_part(partition)
        .ok_or_else(|| format!("{} is not a partition", partition.display()))?;
    let listing = Command::new("efibootmgr")
        .stderr(Stdio::null())
        .output()
        .map_err(|e| format!("efibootmgr: {e}"))?;
    let listing = String::from_utf8_lossy(&listing.stdout);
    for args in commands(&listing, name, &disk, &part) {
        let done = Command::new("efibootmgr").args(&args).status();
        if !done.is_ok_and(|status| status.success()) {
            return Err(format!("efibootmgr {} failed", args.join(" ")));
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    const LISTING: &str = "BootCurrent: 0003\nTimeout: 0 seconds\nBootOrder: 0003,0001,0000\n\
        Boot0000* Windows Boot Manager\tHD(1,GPT,a)/File(\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI)\n\
        Boot0001  Strix\n\
        Boot0003* Strix\tHD(1,GPT,b)/File(\\EFI\\BOOT\\BOOTX64.EFI)\n\
        Boot000A* Strix Server\tHD(2,GPT,c)\n\
        Boot0004* UEFI: Strix\n";

    #[test]
    fn the_entries_of_the_distribution_are_found_by_their_label() {
        assert_eq!(entries(LISTING, "Strix"), ["0001", "0003"]);
        assert_eq!(entries(LISTING, "Strix Server"), ["000A"]);
        assert!(entries(LISTING, "Other").is_empty());
        assert!(entries("BootZZZZ* Strix\nBoot1* Strix\n", "Strix").is_empty());
    }

    #[test]
    fn older_entries_go_before_the_new_one_is_made() {
        let commands = commands(LISTING, "Strix", "/dev/nvme0n1", "5");
        assert_eq!(commands.len(), 3);
        assert_eq!(
            commands[0].join(" "),
            "--quiet --bootnum 0001 --delete-bootnum"
        );
        assert_eq!(
            commands[2].join(" "),
            "--quiet --create --disk /dev/nvme0n1 --part 5 --label Strix --loader \\EFI\\BOOT\\BOOTX64.EFI"
        );
        assert_eq!(super::commands("", "Strix", "/dev/sda", "1").len(), 1);
    }
}
