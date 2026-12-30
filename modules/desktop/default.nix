# The desktop (12-desktop in the plan): Hyprland with the shell of the distribution, the login,
# the theme of the session, sound, power, files and the apps of the cheat sheet. Every part is a
# file of its own; all of them are on while <id>.desktop.enable is.
{ config, lib, ... }:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
in
{
  imports = [
    ./ui.nix
    ./search.nix
    ./link.nix
    ./lab.nix
    ./theme.nix
    ./theme-session.nix
    ./hyprland.nix
    ./login.nix
    ./shell.nix
    ./look.nix
    ./audio.nix
    ./power.nix
    ./network.nix
    ./files.nix
    ./printing.nix
    ./passwords.nix
    ./proton.nix
    ./update-check.nix
    ./ghostty.nix
    ./claude-code.nix
    ./workshop.nix
    ./code.nix
    ./browser.nix
    ./default-apps.nix
    ./office.nix
    ./butler.nix
    ./chat.nix
    ./deploy.nix
    ./session.nix
    ./history.nix
    (lib.mkRemovedOptionModule [ id "assistant" ] ''
      The service of the Strix app is gone together with the backend it spoke to.
    '')
  ];

  options.${id}.desktop = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "The desktop: Hyprland, the login, sound and the apps of the cheat sheet.";
    };

    welcome = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        The welcome at the first login: Wi-Fi, the picture, the phone, Tailscale and the keys. Search
        ("Welcome") opens it again.
      '';
    };

    # The voices are gone; a machine that still asks for them builds all the same
    voice = lib.mkOption {
      type = lib.types.bool;
      default = false;
      visible = false;
      description = "Without effect.";
    };

    live = lib.mkOption {
      type = lib.types.bool;
      default = false;
      internal = true;
      description = ''
        The live session of the ISO (iso/live.nix): logged in at once as nixos, never locked,
        without the apps of an installed machine.
      '';
    };
  };

  config.warnings =
    lib.optional config.${id}.desktop.voice
      "${id}.desktop.voice does nothing any more: take it out of the configuration";
}
