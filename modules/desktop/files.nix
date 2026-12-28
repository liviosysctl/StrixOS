# Files: the file window (<id>-files, Super E, packages/files), the dialogs of other programs to open
# and to save, which are the same window, and what it needs: other drives, phones and network
# shares, the folders of the home.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.files;
  inherit (config.${id}) desktop;

  # Drives that are plugged in are mounted by themselves (packages/desk); a locked one asks for
  # its passphrase in a terminal (udisksctl)
  automountCommand = (pkgs.callPackage ../../packages/desk { }).command "automount" [
    pkgs.libnotify
    pkgs.udisks
    pkgs.uwsm
  ];

  # The terminal, the editor and whatever opens a file come from the system: the session's PATH,
  # not the handful of tools NixOS gives a user service
  sessionPath = lib.mkForce (
    lib.concatStringsSep ":" [
      "%h/.nix-profile/bin"
      "/etc/profiles/per-user/%u/bin"
      "/run/wrappers/bin"
      "/run/current-system/sw/bin"
    ]
  );
in
{
  options.${id}.files = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = desktop.enable && !desktop.live;
      description = "The file window of the desktop, also for the dialogs of other programs to open and to save.";
    };

    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = pkgs.callPackage ../../packages/files { };
      defaultText = lib.literalExpression "the file window with the shell of this system";
      description = "The file window. Its `archives` are the kinds of files it opens beside folders.";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      # Said outright: the editor and Amberol open folders too
      xdg.mime.defaultApplications = lib.genAttrs ([ "inode/directory" ] ++ cfg.package.archives) (
        _: "${id}-files.desktop"
      );

      # The dialogs of the portal, and "show in folder" of browsers and others
      # (org.freedesktop.FileManager1, which only one program can have). This puts the package among
      # the programs of the system and its services on the session bus. The first file that says which
      # portal does what is the only one that is read, so this one repeats what Hyprland's says.
      xdg.portal = {
        extraPortals = [ cfg.package ];
        config.hyprland = {
          default = [
            "hyprland"
            "gtk"
          ];
          "org.freedesktop.impl.portal.FileChooser" = [ id ];
        };
      };

      # Started by the session bus, for the first program that needs it
      systemd.user.services."${id}-files-portal" = {
        description = "Files for other programs: open, save and show in folder";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        environment.PATH = sessionPath;
        serviceConfig = {
          Type = "dbus";
          BusName = "org.freedesktop.impl.portal.desktop.${id}";
          ExecStart = "${cfg.package}/libexec/${id}-files-portal";
          # A window that shows a folder stays when the service is started anew. The ones that ask
          # are closed by the service itself.
          KillMode = "process";
        };
      };
    })

    (lib.mkIf desktop.enable {
      # Phones, network shares and the trash of GTK apps (gvfs), other drives (udisks2, mounted
      # without a password by the admins, see the polkit rule below)
      services.gvfs.enable = true;
      services.udisks2.enable = true;

      # Documents, Downloads, Pictures, Videos and the others exist from the first login on: Files
      # has them at its left, screenshots and recordings have their place
      systemd.user.services."${id}-folders" = lib.mkIf (!desktop.live) {
        description = "Make the folders of the home";
        wantedBy = [ "default.target" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${lib.getExe' pkgs.xdg-user-dirs "xdg-user-dirs-update"}";
        };
      };

      # A stick or a card that is plugged in is mounted by itself; the notification opens it in
      # the file manager that is chosen. A small program that waits on the system bus
      systemd.user.services."${id}-automount" = lib.mkIf (!desktop.live) {
        description = "Mount drives that are plugged in";
        partOf = [ "graphical-session.target" ];
        after = [ "graphical-session.target" ];
        wantedBy = [ "graphical-session.target" ];
        environment.PATH = sessionPath;
        serviceConfig = {
          ExecStart = lib.getExe automountCommand;
          Restart = "on-failure";
          RestartSec = 2;
        };
      };

      security.polkit.extraConfig = ''
        // Files mounts other drives for the admins without a password, as on the desktop of most
        // distributions; everyone else is asked
        polkit.addRule(function (action, subject) {
          if ((action.id == "org.freedesktop.udisks2.filesystem-mount" ||
               action.id == "org.freedesktop.udisks2.filesystem-mount-system") &&
              subject.isInGroup("wheel")) {
            return polkit.Result.YES;
          }
        });
      '';
    })
  ];
}
