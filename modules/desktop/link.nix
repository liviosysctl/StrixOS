# The link to the phone (the Strix app on Android): <id>-link on PATH and a user service that
# listens on UDP 47474 (QUIC) and announces the desktop on the home network (mDNS). The phone
# pairs once with the QR code of Settings › Phone; from then on the two know each other's key.
# Files gets "Send to phone" among its scripts.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.link;
  desktop = config.${id}.desktop;
  link = pkgs.callPackage ../../packages/link { };
in
{
  options.${id}.link = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = desktop.enable && !desktop.live;
      description = "The link to the phone: files, clipboard, links, media, touchpad, lock and wake.";
    };
    package = lib.mkOption {
      type = lib.types.package;
      default = link;
      readOnly = true;
      description = "The link service.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];

    # QUIC from the phone, and mDNS for finding the desktop at home; Tailscale needs nothing here
    networking.firewall.allowedUDPPorts = [
      47474
      5353
    ];

    systemd.user.services."${id}-link" = {
      description = "Link to the phone";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      # Links from the phone open with the session's browser: the session's PATH, not the handful
      # of tools NixOS gives a user service (the tools of the link come with its wrapper)
      environment.PATH = lib.mkForce (
        lib.concatStringsSep ":" [
          "%h/.nix-profile/bin"
          "/etc/profiles/per-user/%u/bin"
          "/run/wrappers/bin"
          "/run/current-system/sw/bin"
        ]
      );
      serviceConfig = {
        ExecStart = "${lib.getExe cfg.package} serve";
        Restart = "on-failure";
        RestartSec = 2;
      };
    };

    # "Send to phone" among the scripts of Files, as "Open in Ghostty" (files.nix)
    systemd.user.tmpfiles.rules = [
      "L \"%h/.local/share/nautilus/scripts/Send to phone\" - - - - ${lib.getExe cfg.package}"
    ];
  };
}
