# The assistant of the desktop as one sees him: the module that draws him (packages/butler), beside those of the design
# system, his name for every program, and the small display on the desk. What he does comes from the shell (Butler.qml), and
# he is there without any chat, service or network. The chat is a window of its own (chat.nix).
#
# The display (a board with an ESP32-S3 and his firmware) is spoken to by <id>-taby, which the shell starts once Settings ›
# Assistant says so. Its port belongs to whoever sits at the desktop: the rule below, in place of a group.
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
in
{
  options.${id}.desktop.butler = {
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = pkgs.callPackage ../../packages/butler { };
      defaultText = lib.literalExpression "packages/butler";
      description = "The assistant: the module for QML and the program for the display on the desk.";
    };
    desk = lib.mkOption {
      type = lib.types.bool;
      default = !cfg.live;
      description = "Whoever sits at the desktop may speak to a small display with the assistant on it, at a USB port.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.butler.package ];
    environment.sessionVariables.STRIX_ASSISTANT = branding.assistant;

    # Before 73-seat-late.rules, which gives the port to the seat
    services.udev.packages = lib.optional cfg.butler.desk (
      pkgs.writeTextDir "lib/udev/rules.d/70-${id}-taby.rules" ''
        SUBSYSTEM=="tty", ATTRS{idVendor}=="303a", ATTRS{idProduct}=="1001", TAG+="uaccess", ENV{ID_MM_DEVICE_IGNORE}="1"
      ''
    );
  };
}
