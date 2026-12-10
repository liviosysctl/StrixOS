# Backups away from the machine: the home folders and what Clean Root keeps (or the
# configuration and the state of the distro without it), with restic, to a server over SSH,
# Proton Drive, a disk or any repository restic knows. `sudo <id>-backup setup` (or
# Settings › Backup) asks where; until then nothing runs. Every hour the timer asks
# `<id>-backup run --auto`, which backs up when the last good backup is older than
# `interval` hours and the machine is on power, and waits quietly while the place cannot be
# reached. Once a week what is past `keep` goes. The tool: packages/tools/src/backup.rs.
{
  config,
  lib,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.backup;
  cleanRoot = config.${id}.impermanence.enable;
  tool = config.system.build.distroTools.backup;
in
{
  options.${id}.backup = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = config.${id}.desktop.enable or false;
      defaultText = lib.literalExpression "config.${id}.desktop.enable";
      description = "Backups with <id>-backup and the timer that makes them once set up.";
    };

    paths = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "/home"
      ]
      ++ (
        if cleanRoot then
          [ "/persist" ]
        else
          [
            "/etc/nixos"
            "/var/lib/${id}"
          ]
      );
      defaultText = lib.literalExpression ''[ "/home" "/persist" ] with Clean Root, else /etc/nixos and /var/lib/${id} for /persist'';
      description = "What is backed up. Each path stays on its own file system: snapshots and mounted disks inside it are left out.";
    };

    exclude = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "/home/*/.cache"
        "/home/*/.local/share/Trash"
        "/home/*/.local/share/Steam"
        "/home/*/Restored"
        "**/node_modules"
        # The key and the settings of the backups themselves
        "/var/lib/${id}/backup"
        "/persist/var/lib/${id}/backup"
      ];
      description = "Patterns restic leaves out. Folders with a CACHEDIR.TAG (Cargo's target, among others) are left out anyway.";
    };

    interval = lib.mkOption {
      type = lib.types.ints.positive;
      default = 20;
      description = "Hours after a good backup until the timer makes the next one.";
    };

    keep = lib.mkOption {
      type = lib.types.attrsOf lib.types.ints.positive;
      default = {
        daily = 7;
        weekly = 4;
        monthly = 12;
      };
      description = "How many backups stay, the last one of each day, week, month (and year, if named).";
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services."${id}-backup" = {
      description = "Back up the home folders and what the machine keeps";
      restartIfChanged = false;
      # Network for a server or Proton Drive; a disk does not need it but loses nothing by it
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe tool} run";
        CacheDirectory = "${id}-backup";
        # Out of the way of whatever the person does meanwhile
        Nice = 19;
        CPUSchedulingPolicy = "idle";
        IOSchedulingClass = "idle";
      };
    };

    # The timer starts the same tool with --auto, which decides whether a backup is due and waits
    # quietly while the place cannot be reached, so it never holds up anything for the network
    systemd.services."${id}-backup-auto" = {
      description = "Back up when it is due";
      restartIfChanged = false;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe tool} run --auto";
        CacheDirectory = "${id}-backup";
        Nice = 19;
        CPUSchedulingPolicy = "idle";
        IOSchedulingClass = "idle";
      };
    };
    systemd.timers."${id}-backup-auto" = {
      description = "Ask every hour whether a backup is due";
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnBootSec = "15min";
        OnUnitActiveSec = "1h";
        RandomizedDelaySec = "5min";
      };
    };

    # The main user starts a backup from Settings without the password
    security.polkit.extraConfig = ''
      polkit.addRule(function (action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("unit") == "${id}-backup.service" &&
            action.lookup("verb") == "start" &&
            subject.user == "${config.${id}.user.name}") {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
