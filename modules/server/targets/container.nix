# A server as a system container in Incus. The LXC module of nixpkgs (from lib.mkServer) makes it
# a container and builds its image; this leaves out what a container has no use for.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (import ../../../branding.nix) id;
in
{
  # The image of nixpkgs would bring a channel and a copy of configuration.nix; the configuration
  # lives in a repository and is deployed from there
  system.installer.channel.enable = false;
  installer.cloneConfig = false;

  # The LXC module lets root in without a password; here root takes only the keys
  users.users.root.initialHashedPassword = lib.mkOverride 140 "!";

  # The host looks after the hardware and the memory
  services.fwupd.enable = false;
  services.thermald.enable = false;
  zramSwap.enable = false;

  # Names from the network, not from the host
  networking.useHostResolvConf = false;

  # A container does one thing; with 15 of them on one pool, 500 MB of journal each would be 7 GB
  services.journald.settings.Journal.SystemMaxUse = "100M";

  # Nobody works in here: instances are run through the app, and the AI comes over SSH with plain
  # commands. No terminal of the desktop, no editor, no login on the console (`incus exec`
  # reaches the container without one).
  ${id} = {
    apps.terminal.enable = lib.mkDefault false;
    neovim.enable = lib.mkDefault false;
  };
  systemd.services.console-getty.enable = false;

  # The image for `incus image import metadata.tar.xz rootfs.squashfs`, both in one folder
  system.build.incusImage = pkgs.runCommand "${config.networking.hostName}-incus-image" { } ''
    mkdir $out
    ln -s ${config.system.build.metadata}/tarball/*.tar.xz $out/metadata.tar.xz
    ln -s ${config.system.build.squashfs}/nixos-lxc-image-${pkgs.stdenv.hostPlatform.system}.squashfs $out/rootfs.squashfs
  '';
}
