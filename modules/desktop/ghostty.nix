# Ghostty, the terminal: the look of the distribution and the colors of the session's theme.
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

  # Written once into a new user's ~/.config/ghostty/config, then theirs to change
  ghosttyUser = ''
    # Made by ${branding.name} for you; change it as you like.
    # The look of ${branding.name} first, then the colors of the current theme, which follow every
    # switch (strix-theme is a link to the session's colors). Remove a line to keep your own.
    config-file = ?/etc/xdg/${id}/ghostty/defaults
    config-file = ?${id}-theme
  '';

  ghosttyDefaults = pkgs.writeText "ghostty-defaults" ''
    # The look of ${branding.name} (modules/desktop/ghostty.nix)
    # IBM Plex Mono, with room between the lines as the code in the Strix app has it
    font-family = BlexMono Nerd Font Mono
    font-style = Medium
    font-style-bold = Bold
    font-style-italic = Medium
    font-style-bold-italic = Bold
    font-size = 13
    adjust-cell-height = 18%
    # The Mono font has its signs squeezed into one cell; in the bar of the prompt they may take two
    font-codepoint-map = U+E000-U+F8FF,U+F0000-U+FFFFD=BlexMono Nerd Font
    # The dark ground of the shell. A little of the picture shows through, soft: the compositor blurs
    # what lies behind the terminal, but only for a window that asks for it
    background-opacity = 0.88
    background-blur = true
    window-padding-x = 22
    window-padding-y = 16
    window-padding-balance = true
    window-decoration = none
    gtk-titlebar = false
    # Tabs as wide as their names ask for; their look is ghostty.css of the theme
    gtk-wide-tabs = false
    unfocused-split-opacity = 0.62
    confirm-close-surface = false
    # A thin line in the light, still while one types
    cursor-style = bar
    adjust-cursor-thickness = 2
    mouse-hide-while-typing = true
    # The colors are read again with every picture of the album, which needs no note
    app-notifications = no-config-reload
    # The terminal waits in the background from the login on (its service, below) and stays
    # there when its last window is closed: a new window is there at once
    quit-after-last-window-closed = false
  '';

  # `ghostty` asks the one that runs for a window and leaves without waiting for the answer, so
  # about every second time it is gone before the request is sent, and no window opens.
  # `ghostty +new-window` waits. Its entry in the menu of apps starts it that way, as does its key.
  ghosttyEntry = lib.hiPrio (
    pkgs.runCommand "ghostty-entry" { } ''
      entry=share/applications/com.mitchellh.ghostty.desktop
      mkdir -p "$out/share/applications"
      substitute "${pkgs.ghostty}/$entry" "$out/$entry" \
        --replace-fail "ghostty --gtk-single-instance=true" "ghostty +new-window"
    ''
  );
in
{
  config = lib.mkIf cfg.enable {
    environment.etc."xdg/${id}/ghostty/defaults".source = ghosttyDefaults;
    environment.etc."xdg/${id}/ghostty/user".text = ghosttyUser;

    environment.systemPackages = [
      pkgs.ghostty
      ghosttyEntry
    ];

    # Starting the terminal takes about a second: its toolkit, the fonts, the graphics card.
    # Ghostty brings a service that pays that once, at the login, with no window; after it a
    # start only asks the one that runs for a new window.
    systemd.packages = [ pkgs.ghostty ];
    systemd.user.services."app-com.mitchellh.ghostty" = {
      wantedBy = [ "graphical-session.target" ];
      # Every window is a child of this service, and NixOS gives a user service only a handful
      # of tools on PATH: without the session's own, no command is found in the terminal
      environment.PATH = lib.mkForce (
        lib.concatStringsSep ":" [
          "%h/.nix-profile/bin"
          "/etc/profiles/per-user/%u/bin"
          "/run/wrappers/bin"
          "/run/current-system/sw/bin"
        ]
      );
    };

    # A new user gets the Ghostty config that follows the theme, written once and then theirs to
    # change. Not copied (C): a file in /etc is a link and would be copied as one, and the copy
    # fails for a user who may not give it the owner of the original. The link to the session's
    # colors is made again at every login.
    systemd.user.tmpfiles.rules = [
      "f %h/.config/ghostty/config 0644 - - - ${
        lib.replaceStrings [ "\\" "%" "\n" ] [ "\\\\" "%%" "\\n" ] ghosttyUser
      }"
      "L+ %h/.config/ghostty/${id}-theme - - - - %t/${id}/theme/ghostty"
    ];
  };
}
