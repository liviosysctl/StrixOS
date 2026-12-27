# The homelab on the desktop: <id>-lab on PATH and a user service that is signed in to it, keeps a
# line open to it and tells the shell and the app what changes there, such as a bill that was paid
# on the phone. Which homelab it is stands in ~/.config/<id>/lab.toml (packages/lab/src/pc/config.rs);
# without that file the service ends at once and nothing is asked of any network.
#
# Only this one unit may run it: the sign-in is good for one holder, a second one ends it.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  desktop = config.${id}.desktop;
  lab = pkgs.callPackage ../../packages/lab { };
in
{
  config = lib.mkIf (desktop.enable && !desktop.live) {
    environment.systemPackages = [ lab ];

    systemd.user.services."${id}-lab" = {
      description = "Homelab: documents and bills";
      partOf = [ "graphical-session.target" ];
      # its sign-in is sealed with a key in the keyring (passwords.nix)
      after = [
        "graphical-session.target"
        "oo7-daemon.service"
      ];
      wantedBy = [ "graphical-session.target" ];
      serviceConfig = {
        ExecStart = "${lib.getExe lab} serve";
        Restart = "on-failure";
        RestartSec = 5;
        # its memory holds the tokens of the sign-in
        LimitCORE = 0;
      };
    };
  };
}
