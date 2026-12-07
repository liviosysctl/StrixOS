//! The GRUB text for the other systems. Each entry finds its ESP without a search over every
//! disk where it can: on the disk GRUB was started from, the partition number is enough. A
//! search reads every partition, and for each one it cannot read GRUB tries to load a file
//! system module, which Secure Boot forbids (modules/boot-loader.nix). An ESP on another disk
//! is found by the UUID of its file system all the same.

/// How the disk of an ESP is partitioned, as GRUB names its partitions
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Scheme {
    Gpt,
    Dos,
}

/// A system on another ESP, and how GRUB finds and starts it
#[derive(Debug, Clone, PartialEq)]
pub struct Entry {
    pub title: String,
    pub class: String,
    pub path: String,
    pub uuid: String,
    pub scheme: Scheme,
    pub number: u32,
    pub same_disk: bool,
}

/// Two entries with the same title get the number of their partition
pub fn distinct_titles(mut entries: Vec<Entry>) -> Vec<Entry> {
    let titles: Vec<String> = entries.iter().map(|e| e.title.clone()).collect();
    for entry in &mut entries {
        if titles.iter().filter(|t| **t == entry.title).count() > 1 {
            entry.title = format!("{} (partition {})", entry.title, entry.number);
        }
    }
    entries
}

/// others.cfg: one menu entry per system, in the order found
pub fn others_cfg(entries: &[Entry]) -> String {
    let mut text = String::from("# The other systems on this machine, written by boot-menu\n");
    for entry in entries {
        text.push_str(&format!(
            "menuentry '{}' --class {} {{\n",
            entry.title, entry.class
        ));
        if entry.same_disk {
            let kind = match entry.scheme {
                Scheme::Gpt => "gpt",
                Scheme::Dos => "msdos",
            };
            text.push_str(&format!(
                "\tif regexp --set=1:other_disk '^\\(([^,]+),' \"$prefix\"; then\n\
                 \t\tset root=\"${{other_disk}},{kind}{}\"\n\
                 \tfi\n\
                 \tif [ ! -f {path} ]; then\n\
                 \t\tsearch --no-floppy --fs-uuid --set=root {uuid}\n\
                 \tfi\n",
                entry.number,
                path = entry.path,
                uuid = entry.uuid,
            ));
        } else {
            text.push_str(&format!(
                "\tsearch --no-floppy --fs-uuid --set=root {}\n",
                entry.uuid
            ));
        }
        text.push_str(&format!("\tchainloader {}\n}}\n", entry.path));
    }
    text
}

/// menu.cfg: the menu shows for `timeout` seconds instead of staying hidden
pub fn menu_cfg(timeout: u32) -> String {
    format!("set timeout={timeout}\nset timeout_style=menu\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(title: &str, number: u32, same_disk: bool) -> Entry {
        Entry {
            title: title.into(),
            class: "windows".into(),
            path: "/EFI/Microsoft/Boot/bootmgfw.efi".into(),
            uuid: "4A1B-2C3D".into(),
            scheme: Scheme::Gpt,
            number,
            same_disk,
        }
    }

    #[test]
    fn an_esp_on_the_same_disk_is_found_by_its_number() {
        let text = others_cfg(&[entry("Windows", 1, true)]);
        assert_eq!(
            text,
            "# The other systems on this machine, written by boot-menu\n\
             menuentry 'Windows' --class windows {\n\
             \tif regexp --set=1:other_disk '^\\(([^,]+),' \"$prefix\"; then\n\
             \t\tset root=\"${other_disk},gpt1\"\n\
             \tfi\n\
             \tif [ ! -f /EFI/Microsoft/Boot/bootmgfw.efi ]; then\n\
             \t\tsearch --no-floppy --fs-uuid --set=root 4A1B-2C3D\n\
             \tfi\n\
             \tchainloader /EFI/Microsoft/Boot/bootmgfw.efi\n\
             }\n"
        );
    }

    #[test]
    fn an_esp_on_another_disk_is_found_by_its_uuid() {
        let text = others_cfg(&[entry("Windows", 2, false)]);
        assert!(text.contains("\tsearch --no-floppy --fs-uuid --set=root 4A1B-2C3D\n"));
        assert!(!text.contains("regexp"));
    }

    #[test]
    fn the_same_title_twice_gets_the_partition() {
        let entries = distinct_titles(vec![
            entry("Strix (other install)", 5, true),
            entry("Strix (other install)", 7, true),
            entry("Windows", 1, true),
        ]);
        let titles: Vec<&str> = entries.iter().map(|e| e.title.as_str()).collect();
        assert_eq!(
            titles,
            vec![
                "Strix (other install) (partition 5)",
                "Strix (other install) (partition 7)",
                "Windows"
            ]
        );
    }

    #[test]
    fn the_menu_shows_for_the_timeout() {
        assert_eq!(menu_cfg(5), "set timeout=5\nset timeout_style=menu\n");
    }
}
