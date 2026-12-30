# Workshop: the tests of a repository as one sees them run, the sessions of Claude Code, what is left
# of the subscription, and the cards that wait for a yes (<id>-workshop, packages/workshop). For a
# machine that software is made on, so it is off until one asks for it.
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
  options.${id}.desktop.workshop.enable =
    lib.mkEnableOption "Workshop, the window for tests and for the sessions of Claude Code";

  # The program brings its polkit action with it (<id>.workshop.yes): NixOS links those of every
  # package of the system
  config = lib.mkIf (cfg.enable && !cfg.live && cfg.workshop.enable) {
    environment.systemPackages = [ (pkgs.callPackage ../../packages/workshop { }) ];
  };
}
