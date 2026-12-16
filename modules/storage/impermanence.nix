# Clean Root: "/" starts empty on every boot, only what is listed here survives.
#
# In the initrd, <id>-wipe-root (packages/persist) moves the @root of the last boot into
# @old-roots, named by the time of this boot, and makes an empty @root before it is mounted.
# Old roots stay for keepDays, so yesterday's root can be looked into or brought back. What
# should survive lives in the @persist subvolume (btrfs.nix) and is bind-mounted into place by
# the impermanence module (flake input). /home, /nix, /var/log, /var/cache and /swap are
# subvolumes of their own and never part of @root.
#
# The password cannot live in /etc/shadow alone any more: users are fixed (mutableUsers off),
# and the hash of the main user is read from /persist/secrets at every boot. passwd works as
# everywhere; whenever /etc/shadow changes, <id>-keep-password copies the hash there.
#
# Links that programs replace at run time (/etc/localtime, changed by the time zone setting)
# cannot be bind mounts: <id>-keep-link saves each under /persist whenever its folder changes,
# and <id>-wipe-root makes it again in the new @root.
{
  config,
  lib,
  pkgs,
  utils,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.impermanence;
  persist = pkgs.callPackage ../../packages/persist { };
  # The device "/" is mounted from, the btrfs itself after LUKS is open
  device = config.fileSystems."/".device;
  deviceUnit = "${utils.escapeSystemdPath device}.device";
  secrets = "/persist/secrets";
  user = config.${id}.user.name;
  # One path and one service per kept link, named after it
  linkUnits = lib.listToAttrs (
    map (link: lib.nameValuePair link "${id}-keep-link-${utils.escapeSystemdPath link}") cfg.links
  );
in
{
  options.${id}.impermanence = {
    enable = lib.mkEnableOption "a root that is new on every boot (Clean Root)";

    keepDays = lib.mkOption {
      type = lib.types.ints.positive;
      default = 30;
      description = "How many days the roots of earlier boots stay in @old-roots.";
    };

    directories = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      example = [ "/var/lib/docker" ];
      description = "More directories to keep, on top of the list of the distribution.";
    };

    files = lib.mkOption {
      type = lib.types.listOf lib.types.anything;
      default = [ ];
      description = "More files to keep, on top of the list of the distribution.";
    };

    links = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ "/etc/localtime" ];
      description = ''
        Symbolic links that programs change at run time. Each is saved under /persist when it
        changes and put back into the new root at boot (a bind mount cannot be replaced by a
        new link, which is how timedated changes the time zone).
      '';
    };
  };

  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        assertions = [
          {
            assertion = config.${id}.storage.enable;
            message = "${id}.impermanence needs the disk layout: ${id}.storage.enable must be on.";
          }
        ];
      }
      # The rest reads the layout, so it waits for it
      (lib.mkIf config.${id}.storage.enable {
        fileSystems."/persist".neededForBoot = true;

        boot.initrd.systemd = {
          storePaths = [ (lib.getExe persist) ];
          initrdBin = [ pkgs.btrfs-progs ];
          services."${id}-wipe-root" = {
            description = "A new root subvolume for this boot";
            wantedBy = [ "initrd.target" ];
            requires = [ deviceUnit ];
            # After the resume from hibernation: a machine that wakes up never gets here, and its
            # saved system still has the root of before. After LUKS: the btrfs exists only then.
            after = [
              deviceUnit
              "systemd-hibernate-resume.service"
            ]
            ++ lib.optional config.${id}.storage.encrypt "systemd-cryptsetup@cryptsystem.service";
            before = [ "sysroot.mount" ];
            unitConfig.DefaultDependencies = false;
            serviceConfig = {
              Type = "oneshot";
              ExecStart = lib.concatStringsSep " " (
                [
                  (lib.getExe persist)
                  "wipe-root --device ${device} --keep-days ${toString cfg.keepDays}"
                ]
                ++ map (link: "--link ${link}") cfg.links
              );
            };
          };
        };

        environment.persistence."/persist" = {
          hideMounts = true;
          directories = [
            "/etc/nixos" # the machine's configuration
            "/var/lib/nixos" # the numbers of users and groups
            "/var/lib/systemd" # timers, random seed, backlight, rfkill
            "/var/lib/${id}" # theme, the store index
            "/var/lib/NetworkManager"
            "/etc/NetworkManager/system-connections" # Wi-Fi passwords
            "/var/lib/bluetooth" # paired devices
            "/var/lib/upower"
            "/var/lib/AccountsService" # the picture of the user
            {
              directory = "/var/lib/colord";
              user = "colord";
              group = "colord";
              mode = "u=rwx,g=rx,o=";
            }
          ]
          ++ lib.optional config.services.tailscale.enable "/var/lib/tailscale"
          ++ lib.optional config.services.printing.enable "/var/lib/cups"
          ++ lib.optional config.services.fwupd.enable "/var/lib/fwupd"
          ++ lib.optional config.services.power-profiles-daemon.enable "/var/lib/power-profiles-daemon"
          ++ cfg.directories;
          files = [
            "/etc/machine-id" # journald finds the logs of earlier boots by it
          ]
          ++ cfg.files;
        };

        # The host keys stay, or every client warns after a reboot
        services.openssh.hostKeys = [
          {
            type = "ed25519";
            path = "/persist/etc/ssh/ssh_host_ed25519_key";
          }
          {
            type = "rsa";
            bits = 4096;
            path = "/persist/etc/ssh/ssh_host_rsa_key";
          }
        ];

        users.mutableUsers = false;
        users.users.${user}.hashedPasswordFile = "${secrets}/passwd-${user}";
        users.users.root.hashedPassword = "!";
        systemd.tmpfiles.rules = [ "d ${secrets} 0700 root root -" ];
        # The password and the kept links are saved again whenever they change
        systemd.paths = {
          "${id}-keep-password" = {
            wantedBy = [ "multi-user.target" ];
            pathConfig.PathChanged = "/etc/shadow";
          };
        }
        # A link is watched through its folder: on a symbolic link, systemd only acts on events of
        # the file it points to, so a new link put over the old one went unnoticed. The folder
        # also changes for other files; keep-link then finds the link as kept and does nothing,
        # which is why the limit on triggers is off.
        // lib.mapAttrs' (
          link: name:
          lib.nameValuePair name {
            wantedBy = [ "multi-user.target" ];
            pathConfig = {
              PathChanged = dirOf link;
              TriggerLimitIntervalSec = 0;
            };
          }
        ) linkUnits;
        systemd.services = {
          "${id}-keep-password" = {
            description = "Keep the password of ${user} for the next boot";
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${lib.getExe persist} keep-password --user ${user} --dir ${secrets}";
            };
          };
        }
        // lib.mapAttrs' (
          link: name:
          lib.nameValuePair name {
            description = "Keep ${link} for the next boot";
            serviceConfig = {
              Type = "oneshot";
              ExecStart = "${lib.getExe persist} keep-link --path ${link}";
            };
          }
        ) linkUnits;

        # sudo explains itself once per user; without this, after every boot
        security.sudo.extraConfig = "Defaults lecture = never";

        # What is kept, for `<id>-persist keep-all`: the installer copies it into /persist before
        # the first boot, a running machine before it switches
        environment.etc."${id}/persist.list".text = lib.concatLines (
          map (d: "dir ${d.directory}") config.environment.persistence."/persist".directories
          ++ map (f: "file ${f.file}") config.environment.persistence."/persist".files
          ++ map (link: "link ${link}") cfg.links
          ++ [ "user ${user}" ]
        );

        environment.systemPackages = [ persist.command ];
      })
    ]
  );
}
