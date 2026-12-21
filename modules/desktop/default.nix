# The desktop (12-desktop in the plan): Hyprland with the shell of the distribution, the login,
# the theme of the session, sound, power, files and the apps of the cheat sheet. Every part is a
# file of its own; all of them are on while <id>.desktop.enable is.
{ lib, ... }:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
in
{
  imports = [
    ./ui.nix
    ./search.nix
    ./assistant.nix
    ./link.nix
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
    ./browser.nix
    ./default-apps.nix
    ./deploy.nix
    ./session.nix
    ./history.nix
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
        The welcome at the first login: Wi-Fi, the god, the phone, Tailscale and the keys. Search
        ("Welcome") opens it again.
      '';
    };

    voice = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Voices for Aperture: the lines of its stage (what GLaDOS and the staff announce) are read
        aloud after a gong, each in the voice of who speaks, made on this machine
        (packages/say). It brings Piper and its readers, about 160 MB of voices and a good
        gigabyte in all; without it the lines are only written.
      '';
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
}
