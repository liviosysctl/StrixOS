# Graphical boot with Plymouth instead of lines of text: the owl, whose line between whole and
# points shows how far the start is, the word, and a styled field for the LUKS passphrase.
#
# The look comes from the theme: modules/desktop/theme.nix builds a Plymouth theme
# per theme variant and picks the one of the selected theme at every boot.
# Pressing Esc during boot shows the text messages behind it.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.boot.splash;
in
{
  options.${branding.id}.boot.splash = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Graphical boot splash with Plymouth and a quiet boot without text messages.";
    };
  };

  config = lib.mkIf cfg.enable {
    boot.plymouth = {
      enable = true;
      # One font file for all text in the initrd: the typeface of the shell
      font = "${pkgs.barlow}/share/fonts/truetype/Barlow-Regular.ttf";
    };

    # Quiet boot: no kernel or udev messages on top of the splash.
    # (boot.initrd.verbose is gone, the systemd initrd is quiet with "quiet".)
    boot.consoleLogLevel = 3;
    boot.kernelParams = [
      "quiet"
      "rd.udev.log_level=3"
      "udev.log_priority=3"
    ];
  };
}
