# The tools around /etc/nixos: rebuild, update (with the theme repositories), apps, generations,
# and doctor, which looks the system over: one program in Rust (packages/tools) under five names.
# The names come from branding.nix (e.g. strix-rebuild).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;

  env = {
    DEFAULT_CONFIG_DIR = "/etc/nixos";
    CONFIG_ATTR = branding.id;
    LOCK_FILE = "/run/${branding.id}/rebuild.lock";
  };

  # Where an update that runs as a service tells how it goes, for its interface in the terminal
  eventsFile = "/run/${branding.id}/update.events";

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
      EVENTS_FILE = eventsFile;
      UPDATE_CHECK_UNIT = "${branding.id}-update-check.service";
      # What an update brought, for the desktop (shell/qml/News.qml)
      NEWS_FILE = "/var/lib/${branding.id}/news.json";
    }
    # The shell of the desktop is restarted and asked whether it works; if not, the update goes back.
    # A server has no desktop module, so no such option.
    // lib.optionalAttrs (config.${branding.id}.desktop.enable or false) {
      SHELL_UNIT = "${branding.id}-shell.service";
      SHELL_QS = lib.getExe' pkgs.quickshell "qs";
      SHELL_CONFIG = branding.id;
    }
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
    ];
  };

  doctor = tool {
    name = "doctor";
    runtimeInputs = [
      pkgs.systemd
      pkgs.gitMinimal
      pkgs.curl
      pkgs.gnutar
      pkgs.gzip
    ];
  };

  apps = tool {
    name = "apps";
    runtimeInputs = [ config.nix.package ];
    extraEnv.REBUILD = lib.getExe rebuild;
  };
in
{
  options.${branding.id}.tools.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "The tools around /etc/nixos (rebuild, update, apps, generations, doctor).";
  };

  config = {
    environment.systemPackages = lib.mkIf config.${branding.id}.tools.enable [
      rebuild
      update
      apps
      generations
      doctor
    ];

    # The update as a service: what the interface of `<id>-update` and the shell (the bar,
    # Settings) start, after polkit asked for the password. It runs as root and tells how it
    # goes in ${eventsFile}, which the interface follows. The switch it does never restarts
    # it, and closing the terminal or the restart of the shell at its end does not stop it.
    # <id>-update@<commit> goes to that commit instead of the newest.
    systemd.services =
      let
        service = target: {
          description = "Update ${branding.name}";
          restartIfChanged = false;
          environment = config.nix.envVars // config.networking.proxy.envVars // { HOME = "/root"; };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe update} --service${target}";
          };
        };
      in
      lib.mkIf config.${branding.id}.tools.enable {
        "${branding.id}-update" = service "";
        "${branding.id}-update@" = service " %i";
      };

    # Reachable for tests: nix build .#nixosConfigurations.<name>.config.system.build.distroTools.apps
    system.build.distroTools = {
      inherit
        rebuild
        update
        apps
        generations
        doctor
        ;
    };
  };
}
