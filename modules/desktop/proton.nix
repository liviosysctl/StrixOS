# Proton's own tools for the terminal: pass-cli reads the vaults of Proton Pass (secrets into
# files and environment variables, SSH keys for the agent), proton-drive puts files on Proton
# Drive and gets them back. The backups do not use it: they go through restic and rclone
# (modules/storage/backup.nix). Each tool signs in on its own; until then they do nothing.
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
    environment.systemPackages = [
      pkgs.proton-pass-cli
      pkgs.proton-drive-cli
    ];
  };
}
