# A server as a virtual machine in Incus, for what needs a kernel of its own (Docker inside, a
# test of Secure Boot). The VM module of nixpkgs (from lib.mkServer) brings the disk image,
# systemd-boot and the Incus agent; this leaves out what a VM has no use for. Containers are
# the rule, they cost far less.
{ lib, pkgs, ... }:

{
  # As in a container: no channel, no copy of configuration.nix, root only with the keys
  system.installer.channel.enable = false;
  installer.cloneConfig = false;
  users.users.root.initialHashedPassword = lib.mkOverride 140 "!";

  boot.kernelPackages = pkgs.linuxPackages;
  boot.loader.systemd-boot.editor = false;

  # The host looks after the hardware
  services.fwupd.enable = false;
  services.thermald.enable = false;
}
