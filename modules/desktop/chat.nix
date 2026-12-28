# Strix on the PC, among the apps as "Strix": Home and the chat with GLaDOS, the files she makes and
# the documents in Git, against the homelab StrixLAB. The window and its core come from the
# repository of the phone app (StrixAPK, pc/), which shares the core with it.
#
# Off unless a machine asks for it. That repository is private: whoever builds the machine needs a
# key that may read it (flake.nix), and without the homelab the window has nobody to talk to.
#
# The core is started by the window and ends a minute after it, so there is no service here. The key
# that seals its sign-in lies in the keyring of the session (passwords.nix), the rest in
# ~/.local/state/strix-desktop. A file goes to ONLYOFFICE (office.nix) and comes back when it is saved.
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
in
{
  options.${id}.desktop.chat = {
    enable = lib.mkEnableOption "the window of Strix with Home and the chat, which needs the homelab StrixLAB and a key for its private source";
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = pkgs.callPackage "${distroFlake.inputs.strixapk}/pc" {
        qml = "${config.${id}.ui.package}/share/${id}-ui/qml";
      };
      defaultText = lib.literalExpression "the window of StrixAPK";
      description = "The window with its core.";
    };
  };

  config = lib.mkIf (cfg.enable && !cfg.live && cfg.chat.enable) {
    environment.systemPackages = [ cfg.chat.package ];
  };
}
