# Whether there is a newer version of the distribution: the mark in the bar, and what the Strix
# app, Settings and the phone say about it. `<id>-update check` asks where the machine gets its
# updates from and writes $XDG_RUNTIME_DIR/<id>/update.json (packages/tools/src/check.rs).
{
  config,
  lib,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.desktop;
in
{
  config = lib.mkIf cfg.enable {
    # Looks for a newer version two minutes after the login and then every hour
    systemd.user.services."${id}-update-check" = lib.mkIf (!cfg.live) {
      description = "Look for a newer version of ${branding.name}";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe config.system.build.distroTools.update} check";
        # Without the network it says so in the file; that is no failed service
        SuccessExitStatus = 5;
      };
    };
    systemd.user.timers."${id}-update-check" = lib.mkIf (!cfg.live) {
      wantedBy = [ "timers.target" ];
      timerConfig = {
        OnStartupSec = "2min";
        OnUnitActiveSec = "1h";
      };
    };
  };
}
