# The apps of the last session open again after logging in (packages/desk, session.rs):
# <id>-session watch follows Hyprland while the session runs and keeps which apps are on which
# workspace; <id>-session restore opens them again once the shell is up. Settings › Power
# switches it off (~/.config/<id>/desktop.json, "restore").
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.desktop;

  desk = pkgs.callPackage ../../packages/desk { };
  sessionCommand = desk.command "session" [
    config.programs.hyprland.package
    pkgs.uwsm
  ];
  session = lib.getExe sessionCommand;
in
{
  config = lib.mkIf (cfg.enable && !cfg.live) {
    environment.systemPackages = [ sessionCommand ];

    systemd.user.services."${id}-session" = {
      description = "Keep which apps are open on which workspace";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        ExecStart = "${session} watch";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };

    systemd.user.services."${id}-session-restore" = {
      description = "Open the apps of the last session again";
      partOf = [ "graphical-session.target" ];
      # After the shell: the apps come up over the desktop, not before it
      after = [
        "graphical-session.target"
        "${id}-shell.service"
      ];
      wantedBy = [ "graphical-session.target" ];
      # Programs that the apps of the session start come from the session's PATH
      environment.PATH = lib.mkForce (
        lib.concatStringsSep ":" [
          "%h/.nix-profile/bin"
          "/etc/profiles/per-user/%u/bin"
          "/run/wrappers/bin"
          "/run/current-system/sw/bin"
        ]
      );
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${session} restore";
      };
    };
  };
}
