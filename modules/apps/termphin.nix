# Termphin, an SSH client for the servers, on this computer and (the same app) on a phone. It is
# not in nixpkgs, so the package of this repository is put into pkgs: `<id>-apps add termphin`
# finds it there like any other app, and so does <id>.apps.termphin.enable. Off until one of the
# two is used. What this build leaves out and what it keeps: packages/termphin/default.nix.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.apps.termphin;
in
{
  options.${branding.id}.apps.termphin.enable = lib.mkEnableOption "Termphin, the SSH client";

  config = {
    nixpkgs.overlays = [
      (final: _: {
        termphin = final.callPackage ../../packages/termphin { };
      })
    ];

    environment.systemPackages = lib.mkIf cfg.enable [ pkgs.termphin ];
  };
}
