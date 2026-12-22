# The history of Settings (packages/desk, history.rs): every change of the files Settings writes
# in ~/.config/<id> and of the default apps (~/.config/mimeapps.list) is noted in words by
# <id>-history record, which a path unit starts after each change, so nothing waits in memory.
# Settings › History lists the changes and undoes the newest of each page.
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
  historyCommand = desk.command "history" [
    config.programs.hyprland.package
    config.systemd.package
  ];
in
{
  config = lib.mkIf (cfg.enable && !cfg.live) {
    environment.systemPackages = [ historyCommand ];

    # Without MakeDirectory: it would make a folder of mimeapps.list too, and no default app could be
    # saved any more. What is not there yet, systemd waits for in the folder above.
    systemd.user.paths."${id}-history" = {
      description = "Watch the files of Settings";
      wantedBy = [ "graphical-session.target" ];
      pathConfig.PathChanged = [
        "%h/.config/${id}"
        "%h/.config/mimeapps.list"
      ];
    };

    # Also once at every login: the first time it takes the copies the changes are compared with,
    # later it notes what changed while nobody was logged in
    systemd.user.services."${id}-history" = {
      description = "Note what changed in Settings";
      wantedBy = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe historyCommand} record";
      };
    };
  };
}
