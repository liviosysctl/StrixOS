# ONLYOFFICE for sheets, slides and papers: it opens .xlsx, .pptx and .docx, and the chat of Strix
# sends its files there (chat.nix). What it starts with stands in /etc/xdg; what the user chooses in
# its settings comes first.
{
  config,
  lib,
  pkgs,
  distroFlake,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.desktop;
  office = pkgs.callPackage ../../packages/office {
    # Only this folder: a new picture in the design system does not build the program anew
    fonts = builtins.path {
      name = "${id}-fonts";
      path = "${distroFlake.inputs.strixui}/design-system/fonts";
    };
  };
in
{
  options.${id}.desktop.office.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "ONLYOFFICE for sheets, slides and papers. It takes about 2 GB.";
  };

  config = lib.mkIf (cfg.enable && !cfg.live && cfg.office.enable) {
    environment.systemPackages = [ office ];

    xdg.mime.defaultApplications = lib.genAttrs [
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
      "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
      "application/vnd.openxmlformats-officedocument.presentationml.presentation"
    ] (_: "onlyoffice-desktopeditors.desktop");

    # The darkest of its own looks. And the one address it asks for by itself, with every file that is
    # opened: that of its help pages, which it does not bring along. A folder that is not there
    # takes the place of it, so Help inside the program stays empty.
    environment.etc."xdg/onlyoffice/DesktopEditors.conf".text = ''
      [General]
      UITheme=theme-night
      helpUrl=file:///run/current-system/sw/share/onlyoffice-help
    '';

    # It speaks X11 only (shell/hypr/hyprland.lua turns Xwayland off)
    ${id}.desktop.extraConfig = ''
      -- ONLYOFFICE (modules/desktop/office.nix) speaks X11 only
      hl.config({ xwayland = { enabled = true } })
    '';
  };
}
