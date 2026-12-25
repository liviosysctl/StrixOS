# The tools around /etc/nixos: rebuild, update (with the theme repositories), apps, store, which
# finds an app in nixpkgs and installs it with apps, generations, doctor, which looks the system
# over, backup (modules/storage/backup.nix) and hardware, which has nixos-facter look at the
# machine again: one program in Rust (packages/tools) under eight names. The names come from
# branding.nix (e.g. strix-rebuild).
{
  config,
  lib,
  pkgs,
  distroFlake,
  ...
}:

let
  branding = import ../../branding.nix;

  env = {
    DEFAULT_CONFIG_DIR = "/etc/nixos";
    CONFIG_ATTR = branding.id;
    LOCK_FILE = "/run/${branding.id}/rebuild.lock";
  };

  # Where a job that runs as a service tells how it goes, for the Strix app and the interfaces in
  # the terminal; beside each lies <name>.json, how it stands. One pair for the version of the
  # system (the update, going back) and one for the apps.
  eventsOf = name: "/run/${branding.id}/${name}.events";

  # The distribution's commits come from here: over SSH nothing waits for a question nobody sees
  # (a passphrase, a host key), it fails within seconds and the mirror takes over
  # (by its path: a service has no ssh on its PATH)
  sourceEnv = {
    GIT_SSH_COMMAND = "${lib.getExe' pkgs.openssh "ssh"} -o BatchMode=yes -o ConnectTimeout=10";
  }
  // lib.optionalAttrs (config.${branding.id}.update.mirror != null) {
    MIRROR = config.${branding.id}.update.mirror;
  };

  # The shell of the desktop is started again with another version and asked whether it works. A
  # server has no desktop module, so no such option.
  desktopEnv = lib.optionalAttrs (config.${branding.id}.desktop.enable or false) {
    SHELL_UNIT = "${branding.id}-shell.service";
    # Restarted with the shell, which speaks to them: otherwise they stay at the old version
    SHELL_SERVICES = "${branding.id}-search.service";
    SHELL_QS = lib.getExe' pkgs.quickshell "qs";
    SHELL_CONFIG = branding.id;
    # Hyprland reads its configuration again after an update (machine.lua may have changed)
    SHELL_HYPRCTL = "${config.programs.hyprland.package}/bin/hyprctl";
  };

  tools = pkgs.callPackage ../../packages/tools { };

  # <id>-<name>: the program under the name of one tool, with what that tool reads from its
  # environment and the programs it starts in its PATH
  tool =
    {
      name,
      runtimeInputs,
      extraEnv ? { },
    }:
    pkgs.runCommand "${branding.id}-${name}"
      {
        nativeBuildInputs = [ pkgs.makeBinaryWrapper ];
        meta.mainProgram = "${branding.id}-${name}";
      }
      ''
        # The program reads its tool and the distribution's id from its name
        makeBinaryWrapper ${lib.getExe tools} $out/bin/${branding.id}-${name} \
          --inherit-argv0 \
          --prefix PATH : ${
            lib.makeBinPath (
              runtimeInputs
              ++ [
                pkgs.coreutils
                pkgs.util-linux
              ]
            )
          } \
          ${lib.concatStringsSep " " (
            lib.mapAttrsToList (variable: value: "--set ${variable} ${lib.escapeShellArg value}") (
              env // extraEnv
            )
          )}
      '';

  rebuild = tool {
    name = "rebuild";
    runtimeInputs = [
      config.system.build.nixos-rebuild
      config.nix.package
      # The build as a tree, and what changes package by package
      pkgs.nix-output-monitor
      pkgs.dix
    ];
  };

  update = tool {
    name = "update";
    runtimeInputs = [
      config.nix.package
      pkgs.systemd
      pkgs.gitMinimal
    ];
    extraEnv = {
      REBUILD = lib.getExe rebuild;
      GENERATIONS = lib.getExe generations;
      EVENTS_FILE = eventsOf "update";
      # What an update brought, for the desktop (shell/qml/News.qml)
      NEWS_FILE = "/var/lib/${branding.id}/news.json";
      UPDATE_CHECK_UNIT = "${branding.id}-update-check.service";
    }
    // sourceEnv
    // desktopEnv
    // lib.optionalAttrs config.services.fwupd.enable {
      FWUPDMGR = "${pkgs.fwupd}/bin/fwupdmgr";
    }
    # The theme repositories are fetched by the theme engine, which a server does not have
    // lib.optionalAttrs (config.${branding.id}.theme.enable or false) {
      THEME_COMMAND = lib.getExe config.${branding.id}.theme.package;
    };
  };

  generations = tool {
    name = "generations";
    runtimeInputs = [
      config.nix.package
      config.system.build.nixos-rebuild
      pkgs.dix
      pkgs.systemd
    ];
    extraEnv = {
      EVENTS_FILE = eventsOf "update";
    }
    // desktopEnv;
  };

  doctor = tool {
    name = "doctor";
    extraEnv = sourceEnv;
    runtimeInputs = [
      config.nix.package
      pkgs.systemd
      pkgs.gitMinimal
      pkgs.curl
      pkgs.gnutar
      pkgs.gzip
    ];
  };

  hardware = tool {
    name = "hardware";
    runtimeInputs = [ pkgs.nixos-facter ];
    extraEnv = {
      REBUILD = lib.getExe rebuild;
      # What replaces a hardware.nix of nixos-generate-config: the template's, which reads the report
      HARDWARE_TEMPLATE = "${
        distroFlake.packages.${pkgs.stdenv.hostPlatform.system}.machine-template
      }/hardware.nix";
    };
  };

  apps = tool {
    name = "apps";
    runtimeInputs = [
      config.nix.package
      pkgs.systemd
    ];
    extraEnv = {
      REBUILD = lib.getExe rebuild;
      EVENTS_FILE = eventsOf "store";
    };
  };

  # The list of packages the store searches: the machine's, kept fresh by the service below
  storeCfg = config.${branding.id}.store;
  storeIndex = "/var/cache/${branding.id}/store/index.json";
  store = tool {
    name = "store";
    runtimeInputs = [
      pkgs.curl
      pkgs.brotli
      config.nix.package
      pkgs.systemd
    ];
    extraEnv = {
      INDEX_FILE = storeIndex;
      # The unfree packages, which the channel's list lacks, from the machine's nixpkgs
      UNFREE_LIST = "${./store-unfree.nix}";
      PACKAGE_LIST = storeCfg.packageList;
      # The list is fetched again when the system moves to another nixpkgs
      NIXPKGS = builtins.unsafeDiscardStringContext "${pkgs.path}";
      EVENTS_FILE = eventsOf "store";
    };
  };

  # Declared by modules/storage/backup.nix, which a machine without the storage modules lacks
  backupCfg = config.${branding.id}.backup or { enable = false; };
  backup = tool {
    name = "backup";
    runtimeInputs = [
      pkgs.restic
      pkgs.rclone
      pkgs.openssh
      pkgs.systemd
    ];
    extraEnv = {
      BACKUP_DIR = "/var/lib/${branding.id}/backup";
      BACKUP_PATHS = lib.concatStringsSep ":" backupCfg.paths;
      BACKUP_EXCLUDES = "${pkgs.writeText "backup-excludes" (lib.concatLines backupCfg.exclude)}";
      BACKUP_KEEP = lib.concatStringsSep "," (
        lib.mapAttrsToList (every: n: "${every}=${toString n}") backupCfg.keep
      );
      BACKUP_INTERVAL = toString backupCfg.interval;
      BACKUP_USER = config.${branding.id}.user.name;
      BACKUP_UNIT = "${branding.id}-backup.service";
      # restic keeps what it knows of the repository here; /root is gone after a start with Clean Root
      RESTIC_CACHE_DIR = "/var/cache/${branding.id}-backup";
    };
  };
in
{
  options.${branding.id} = {
    tools.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "The tools around /etc/nixos (rebuild, update, apps, store, generations, doctor, backup, hardware).";
    };

    update.mirror = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "github:[^/?]+/[^/?]+");
      default = null;
      example = "github:liviosysctl/StrixOS";
      description = ''
        A copy of the distribution on GitHub, `github:<owner>/<repo>`, for a machine whose
        flake.nix takes it from a Git server of its own (`git+ssh://…?ref=main`). The update
        asks the mirror when that server cannot be reached and fetches the same commit there.
      '';
    };

    store.packageList = lib.mkOption {
      type = lib.types.str;
      default = "https://channels.nixos.org/nixos-unstable/packages.json.br";
      description = "Where the store fetches the package list of the channel (brotli JSON, as Hydra publishes it).";
    };
  };

  config = {
    environment.systemPackages = lib.mkIf config.${branding.id}.tools.enable (
      [
        rebuild
        update
        apps
        store
        generations
        doctor
        hardware
      ]
      ++ lib.optional backupCfg.enable backup
    );

    # What changes the system runs as a service, started by the Strix app, by the tools in the
    # terminal or by hand, after polkit asked for the password. As root, and it tells how it goes
    # in /run (eventsOf). The switch it does never restarts it, and neither closing the window or
    # the terminal nor the restart of the shell at its end stops it.
    #   <id>-update                  the update to the newest commit, @<commit> to that one
    #   <id>-generation@<N>          to an installed version, by its number
    #   <id>-store-install@<app>     adds the app, escaped as systemd wants it (%I)
    #   <id>-store-remove@<app>
    systemd.services =
      let
        job = description: tool: arguments: {
          inherit description;
          restartIfChanged = false;
          environment = config.nix.envVars // config.networking.proxy.envVars // { HOME = "/root"; };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe tool} ${arguments}";
            # One that was killed could not say how it ended
            ExecStopPost = "${lib.getExe tool} --ended";
          };
        };
      in
      lib.mkIf config.${branding.id}.tools.enable {
        "${branding.id}-update" = job "Update ${branding.name}" update "--service";
        "${branding.id}-update@" = job "Update ${branding.name}" update "--service %i";
        "${branding.id}-generation@" =
          job "Go to version %i of ${branding.name}" generations
            "switch --service %i";
        "${branding.id}-store-install@" = job "Install %I" apps "add --service %I";
        "${branding.id}-store-remove@" = job "Remove %I" apps "remove --service %I";

        # The list of the store, started by its timer only: a target that wanted it would wait
        # for the download at boot and at every switch. --if-stale fetches when the list is
        # missing, older than six days or of another nixpkgs.
        "${branding.id}-store-index" = {
          description = "Fetch the package list for ${branding.id}-store";
          wants = [ "network-online.target" ];
          after = [ "network-online.target" ];
          environment = config.networking.proxy.envVars;
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe store} index --if-stale";
            Nice = 19;
            IOSchedulingClass = "idle";
            TimeoutStartSec = 900;
          };
        };
      };

    systemd.timers."${branding.id}-store-index" = lib.mkIf config.${branding.id}.tools.enable {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        # Five minutes after each boot (a switch to another nixpkgs is caught at the next one),
        # and weekly
        OnBootSec = "5min";
        OnCalendar = "weekly";
        RandomizedDelaySec = "6h";
        Persistent = true;
      };
    };

    systemd.tmpfiles.rules = lib.mkIf config.${branding.id}.tools.enable [
      "d /var/cache/${branding.id}/store 0755 root root -"
      # There before the first job: the shell only notices a new file in a folder it has seen
      "d /run/${branding.id} 0755 root root -"
    ];
    # Reachable for tests: nix build .#nixosConfigurations.<name>.config.system.build.distroTools.apps
    system.build.distroTools = {
      inherit
        rebuild
        update
        apps
        store
        generations
        doctor
        backup
        hardware
        ;
    };
  };
}
