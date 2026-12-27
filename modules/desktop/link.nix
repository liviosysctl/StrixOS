# The link to the phone (the Strix app on Android): <id>-link on PATH and a user service that
# listens on UDP 47474 (QUIC) and announces the desktop on the home network (mDNS). The phone
# pairs once with the QR code of Settings › Phone; from then on the two know each other's key.
# Files gets "Send to phone" among its scripts.
#
# The phone also hears of the desktop: a command in a terminal that ran for a minute or longer
# and ended while nobody looked (zsh tells the link), a notification that came while the screen
# was locked (the shell tells it), a login over SSH (sshd tells it), and the update of the
# distribution and the way to another installed version, which the phone follows and, with
# `update`, starts.
#
# While one of its views is open, the phone watches how busy the desktop is, its desks with their
# windows, and the macro keys for the window in front (/etc/xdg/<id>/macros.toml, or the owner's
# in ~/.config/<id>/). It shuts the desktop down, restarts it and keeps it awake. While the desktop
# is locked it hands out no files, no clipboard and no windows (packages/link/src/service/locked.rs).
#
# Late, when nobody is at the desktop any more, the phone is asked once whether it should turn off,
# and after a yes it does when the backup, the update and the terminals are done
# (packages/link/src/service/evening.rs; Settings › Phone sets the hour or switches it off).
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
  tools = config.system.build.distroTools;
  job = import ../../lib/job.nix { inherit config lib; };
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
    update = lib.mkOption {
      type = lib.types.bool;
      default = config.${id}.tools.enable;
      description = ''
        Whether a paired phone starts the update to the newest commit and switches to another
        installed version. The phone asks for its owner's fingerprint; on the desktop, the admins
        (wheel) may then start these two units without the password, and so may every program
        that runs as one of them. An update to a chosen commit always asks at the desktop.
      '';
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

    # What the phone may start without the password at the desktop; it asks for the fingerprint
    # of its owner first. The same jobs as <id>-update and <id>-generation@, only under names of
    # their own, so the rule of polkit below lets in nothing else.
    systemd.services = lib.mkIf cfg.update {
      "${id}-link-update" =
        job "Update ${branding.name}, started from the phone" tools.update
          "--service";
      "${id}-link-generation@" =
        job "Go to version %i of ${branding.name}, started from the phone" tools.generations
          "switch --service %i";
    };

    security.polkit.extraConfig = lib.mkIf cfg.update ''
      // The link starts the phone's two units for the admins without a password: the update to
      // the newest commit and the switch to an installed version, by its number
      polkit.addRule(function (action, subject) {
        if (action.id == "org.freedesktop.systemd1.manage-units" &&
            action.lookup("verb") == "start" &&
            /^${id}-link-(update|generation@[0-9]+)\.service$/.test(action.lookup("unit") || "") &&
            subject.isInGroup("wheel")) {
          return polkit.Result.YES;
        }
      });
    '';

    # sshd tells the link when a session opens; "optional", so it never stands in the way of a login
    security.pam.services.sshd.rules.session."${id}-link" = lib.mkIf config.services.openssh.enable {
      order = config.security.pam.services.sshd.rules.session.unix.order + 50;
      control = "optional";
      modulePath = "${config.security.pam.package}/lib/security/pam_exec.so";
      args = [
        "quiet"
        (lib.getExe cfg.package)
        "ssh-login"
      ];
    };

    # A command that ran for a minute or longer tells the link how it ended; the link passes it
    # on to the phone unless its terminal is the window in front
    programs.zsh.interactiveShellInit = lib.mkAfter ''
      zmodload zsh/datetime
      autoload -Uz add-zsh-hook
      ${id}_link_started=0
      ${id}_link_preexec() {
        ${id}_link_started=$EPOCHSECONDS
        ${id}_link_command=$1
      }
      ${id}_link_precmd() {
        local code=$? took=$(( EPOCHSECONDS - ${id}_link_started ))
        (( ${id}_link_started )) || return 0
        ${id}_link_started=0
        (( took < 60 )) || ${id}-link done $code $took "''${${id}_link_command}" &!
      }
      add-zsh-hook preexec ${id}_link_preexec
      add-zsh-hook precmd ${id}_link_precmd
    '';

    # The macro keys the distro ships; a file of the same name in ~/.config/<id>/ replaces them
    environment.etc."xdg/${id}/macros.toml".source = ../../packages/link/macros.toml;

    # "Send to phone" among the scripts of Files, as "Open in Ghostty" (files.nix)
    systemd.user.tmpfiles.rules = [
      "L \"%h/.local/share/nautilus/scripts/Send to phone\" - - - - ${lib.getExe cfg.package}"
    ];
  };
}
