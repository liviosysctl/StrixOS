# Strix on the PC, among the apps as "Strix": Home and the chat with GLaDOS against the homelab
# StrixLAB, and the store and the update of this machine, which need neither the homelab nor a
# sign-in. The window has a repository of its own (strix-app-pc), and its core comes from that of the
# phone app (StrixAPK). What it does to the machine it does with the tools of modules/core/tools.nix.
#
# Off unless a machine asks for it. Both repositories are private: whoever builds the machine needs a
# key that may read them (flake.nix). Without the window <id>-app opens the store and the update in a
# terminal (shell.nix).
#
# The core is started by the window and ends a minute after it, so there is no service here. The key
# that seals its sign-in lies in the keyring of the session (passwords.nix), the rest in
# ~/.local/state/strix-app-pc. A file goes to ONLYOFFICE (office.nix) and comes back when it is saved.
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
  window = distroFlake.inputs.strix-app-pc;
in
{
  options.${id}.desktop.chat = {
    enable = lib.mkEnableOption "the window of Strix with Home, the chat, the store and the update, which needs a key for its private source";
    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      # In the design system of this desktop, not in the one its repository is tested with
      default = window.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
        qml = "${config.${id}.ui.package}/share/${id}-ui/qml";
      };
      defaultText = lib.literalExpression "the package of strix-app-pc";
      description = "The window with its core.";
    };
  };

  config = lib.mkIf (cfg.enable && !cfg.live && cfg.chat.enable) {
    environment.systemPackages = [ cfg.chat.package ];

    # lib/sources.nix leaves the private ones out
    system.extraDependencies = lib.optionals config.${id}.offlineSources [
      window.outPath
      window.inputs.strixapk.outPath
    ];
  };
}
