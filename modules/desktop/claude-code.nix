# Claude Code in the terminal, on Super Shift C (shell/menu.toml), for building the homelab from
# this machine. Temporary: it goes again, with its binding, once GLaDOS runs.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.desktop;
in
{
  config = lib.mkIf (cfg.enable && !cfg.live) {
    environment.systemPackages = [ pkgs.claude-code ];
    nixpkgs.config.allowUnfreePackages = [ "claude-code" ];
  };
}
