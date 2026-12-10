//! The parts of `<id>-backup` that ask in the terminal: setting up where the backups go,
//! bringing files back, and stopping the backups. Settings runs them in Ghostty with sudo.

use crate::backup::{Config, Status, snapshots};
use crate::machine::require_root;
use crate::{Failure, Outcome, run};
use std::fs;
use std::io::{BufRead, Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::path::Path;
use std::process::Command;

/// A line typed in answer; `default` when it is left empty
fn ask(question: &str, default: &str) -> Result<String, Failure> {
    if default.is_empty() {
        print!("{question}: ");
    } else {
        print!("{question} [{default}]: ");
    }
    std::io::stdout().flush()?;
    let mut line = String::new();
    if std::io::stdin().lock().read_line(&mut line)? == 0 {
        return Err(Failure::new(130, "Stopped."));
    }
    let line = line.trim();
    Ok(if line.is_empty() { default } else { line }.to_string())
}

fn yes(question: &str, default: bool) -> Result<bool, Failure> {
    let answer = ask(question, if default { "Y/n" } else { "y/N" })?;
    Ok(match answer.to_lowercase().as_str() {
        "y" | "yes" | "j" | "ja" => true,
        "n" | "no" | "nein" => false,
        _ => default,
    })
}

/// A secret typed without showing it
fn secret(question: &str) -> Result<String, Failure> {
    print!("{question}: ");
    std::io::stdout().flush()?;
    // SAFETY: termios is a plain struct that tcgetattr fills; fd 0 is the terminal or fails
    let saved = unsafe {
        let mut term: libc::termios = std::mem::zeroed();
        (libc::tcgetattr(0, &mut term) == 0).then_some(term)
    };
    if let Some(mut quiet) = saved {
        quiet.c_lflag &= !libc::ECHO;
        // SAFETY: the struct came from tcgetattr
        unsafe { libc::tcsetattr(0, libc::TCSANOW, &quiet) };
    }
    let mut line = String::new();
    let read = std::io::stdin().lock().read_line(&mut line);
    if let Some(term) = saved {
        // SAFETY: as above, the terminal as it was
        unsafe { libc::tcsetattr(0, libc::TCSANOW, &term) };
    }
    println!();
    read?;
    Ok(line.trim_end_matches(['\n', '\r']).to_string())
}

/// 32 random bytes as 64 hex digits: the key restic encrypts the backups with
fn new_key() -> Result<String, Failure> {
    let mut bytes = [0u8; 32];
    fs::File::open("/dev/urandom")?.read_exact(&mut bytes)?;
    Ok(bytes.iter().map(|b| format!("{b:02x}")).collect())
}

/// A file only root reads
fn private(path: &Path, content: &str) -> Result<(), Failure> {
    fs::write(path, content)?;
    fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
    Ok(())
}

pub fn setup(config: &Config) -> Outcome {
    require_root()?;
    fs::create_dir_all(&config.dir)?;
    fs::set_permissions(&config.dir, fs::Permissions::from_mode(0o755))?;
    if config.repository().is_some() {
        println!("Backups go to {} now.", config.place());
        if !yes("Set up another place for them", false)? {
            return Ok(0);
        }
    }
    println!("Where should the backups go?");
    println!("  1  A server, over SSH (a machine of your homelab)");
    println!("  2  Proton Drive");
    println!("  3  A disk that is plugged in");
    println!("  4  Another restic repository (an address restic knows)");
    let (repository, place) = match ask("Choice", "1")?.as_str() {
        "1" => server(config)?,
        "2" => proton(config)?,
        "3" => disk(config)?,
        "4" => {
            let address = ask("Repository (rest:https://..., s3:..., /path)", "")?;
            (address.clone(), address)
        }
        _ => return Err(Failure::new(64, "Choose 1, 2, 3 or 4.")),
    };
    if repository.is_empty() {
        return Err(Failure::new(64, "No repository given."));
    }
    fs::write(config.file("repository"), format!("{repository}\n"))?;
    fs::write(config.file("where"), format!("{place}\n"))?;

    let key = new_key()?;
    private(&config.file("key"), &key)?;
    let init = config.restic(&repository).arg("init").output()?;
    let shown_key = if init.status.success() {
        key
    } else {
        let said = String::from_utf8_lossy(&init.stderr).to_lowercase();
        if !said.contains("already") {
            print!("{}", String::from_utf8_lossy(&init.stderr));
            return Err(Failure::new(1, "The repository could not be made."));
        }
        println!("There are backups there already. They open with the key they were made with.");
        let old = secret("Their key")?;
        private(&config.file("key"), &old)?;
        let check = config
            .restic(&repository)
            .args(["cat", "config"])
            .output()?;
        if !check.status.success() {
            return Err(Failure::new(1, "That key does not open them."));
        }
        old
    };
    println!();
    println!("The key of the backups:");
    println!();
    println!("    {shown_key}");
    println!();
    println!("Keep it in your password manager. Without it nobody can read the backups,");
    println!("you neither: on a new machine, after this disk broke, it is all you need.");
    println!();
    Status::read(config).set(config, "ok", "")?;
    if yes("Make the first backup now", true)? {
        run::must("systemctl", &["start", "--no-block", &config.unit])?;
        println!("It runs in the background; Settings › Backup shows when it is done.");
    }
    Ok(0)
}

/// sftp:user@host:folder, with a key of its own for root
fn server(config: &Config) -> Result<(String, String), Failure> {
    let login = ask("The server, as user@host", "")?;
    let Some((_, host)) = login.split_once('@') else {
        return Err(Failure::new(64, "Give it as user@host."));
    };
    let folder = ask("Folder on the server", &format!("backups/{}", config.host))?;
    let ssh = config.file("ssh");
    fs::create_dir_all(&ssh)?;
    fs::set_permissions(&ssh, fs::Permissions::from_mode(0o700))?;
    let key = ssh.join("id_ed25519");
    if !key.exists() {
        let comment = format!("backup@{}", config.host);
        let path = key.to_string_lossy();
        run::must(
            "ssh-keygen",
            &["-q", "-t", "ed25519", "-N", "", "-C", &comment, "-f", &path],
        )?;
    }
    let public = fs::read_to_string(key.with_extension("pub"))?;
    println!();
    println!("Add this line to ~/.ssh/authorized_keys of {login}:");
    println!();
    println!("{}", public.trim());
    println!();
    ask("Press Return when it is there", "")?;
    Ok((format!("sftp:{login}:{folder}"), format!("{host} over SSH")))
}

/// rclone:proton:<id>-backups/<host>, signed in once with the Proton account
fn proton(config: &Config) -> Result<(String, String), Failure> {
    let user = ask("Proton account (the e-mail address)", "")?;
    let password = secret("Its password")?;
    let code = ask("The code of two-factor authentication, if you use it", "")?;
    let conf = config.file("rclone.conf");
    let conf_text = conf.to_string_lossy().into_owned();
    let mut command = Command::new("rclone");
    command.args(["config", "create", "proton", "protondrive"]);
    command
        .arg(format!("username={user}"))
        .arg(format!("password={password}"));
    if !code.is_empty() {
        command.arg(format!("2fa={code}"));
    }
    command.args(["--obscure", "--non-interactive", "--config", &conf_text]);
    if !command.status()?.success() {
        return Err(Failure::new(1, "Proton Drive did not let rclone in."));
    }
    fs::set_permissions(&conf, fs::Permissions::from_mode(0o600))?;
    let folder = format!("backups/{}", config.host);
    Ok((
        format!("rclone:proton:{folder}"),
        "Proton Drive".to_string(),
    ))
}

/// A folder on a disk that udisks mounted under /run/media/<user>
fn disk(config: &Config) -> Result<(String, String), Failure> {
    let media = Path::new("/run/media").join(&config.user);
    let disks: Vec<String> = fs::read_dir(&media)
        .map(|list| {
            list.flatten()
                .map(|e| e.file_name().to_string_lossy().into_owned())
                .collect()
        })
        .unwrap_or_default();
    if disks.is_empty() {
        return Err(Failure::new(
            1,
            "No disk is plugged in. Plug it in, then try again.",
        ));
    }
    for (number, name) in disks.iter().enumerate() {
        println!("  {}  {name}", number + 1);
    }
    let choice: usize = ask("Which disk", "1")?.parse().unwrap_or(0);
    let name = disks
        .get(choice.wrapping_sub(1))
        .ok_or_else(|| Failure::new(64, "No such disk."))?;
    let folder = media.join(name).join("backups").join(&config.host);
    Ok((
        folder.to_string_lossy().into_owned(),
        format!("the disk {name}"),
    ))
}

/// Files of one backup into ~/Restored/<its time>, as they were then
pub fn restore(config: &Config) -> Outcome {
    require_root()?;
    let Some(repository) = config.repository() else {
        return Err(Failure::new(1, "No backup is set up."));
    };
    println!("Reading the backups on {} ...", config.place());
    let list = snapshots(config, &repository);
    if list.is_empty() {
        return Err(Failure::new(
            1,
            "There is no backup of this machine there yet.",
        ));
    }
    for (number, (_, time)) in list.iter().take(20).enumerate() {
        println!(
            "  {:>2}  {}",
            number + 1,
            time.get(..16).unwrap_or(time).replace('T', " ")
        );
    }
    let choice: usize = ask("Which one", "1")?.parse().unwrap_or(0);
    let (id, time) = list
        .get(choice.wrapping_sub(1))
        .ok_or_else(|| Failure::new(64, "No such backup."))?;
    let home = format!("/home/{}", config.user);
    let path = ask("What to bring back, a file or a folder", &home)?;
    let stamp = time
        .get(..16)
        .unwrap_or(time)
        .replace('T', " ")
        .replace(':', ".");
    let target = format!("{home}/Restored/{stamp}");
    let status = config
        .restic(&repository)
        .args(["restore", id, "--target", &target, "--include", &path])
        .status()?;
    if !status.success() {
        return Err(Failure::quiet(run::code(status.code())));
    }
    run::must(
        "chown",
        &[
            "-R",
            &format!("{}:", config.user),
            &format!("{home}/Restored"),
        ],
    )?;
    println!("Back in {target}{path}");
    Ok(0)
}

/// The backups stop; repository and key stay, the settings move aside into old/
pub fn off(config: &Config) -> Outcome {
    require_root()?;
    if config.repository().is_none() {
        println!("No backup is set up.");
        return Ok(0);
    }
    if !yes(
        &format!(
            "Stop the backups to {}? Those made stay there",
            config.place()
        ),
        false,
    )? {
        return Ok(0);
    }
    let old = config.file("old");
    fs::create_dir_all(&old)?;
    for name in ["repository", "where", "key", "rclone.conf", "ssh", "pruned"] {
        let from = config.file(name);
        if from.exists() {
            fs::rename(&from, old.join(name))?;
        }
    }
    Status::read(config).set(config, "off", "")?;
    println!(
        "No more backups. The key is kept in {}.",
        old.join("key").display()
    );
    Ok(0)
}
