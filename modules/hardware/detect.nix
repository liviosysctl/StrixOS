# What nixos-facter found in the machine: /etc/nixos/facter.json, written by the installer and by
# `sudo <id>-hardware scan`, read through hardware.nix (hardware.facter.reportPath). NixOS turns
# on from it what the machine has: firmware and microcode, the modules for its disks and keyboard
# in the initrd, the graphics, Bluetooth, the guest tools in a VM. NVIDIA's driver is in
# nvidia.nix.
#
# Off here, although the report would turn them on, until they work without trouble:
# - DHCP per interface: NetworkManager (desktop) or systemd-networkd (server) does it already,
#   and dhcpcd would run next to them
# - fprintd: every login and every sudo would wait for a finger before the password, and nothing
#   in Settings enrolls one
# - the IPU6 cameras of Intel laptops: their driver, outside the kernel, keeps machines with a
#   kernel from 6.16 on from sleeping or shutting down
# Each can be turned on in machine.nix, e.g.  hardware.facter.detected.fingerprint.enable = true;
{ lib, ... }:

{
  hardware.facter.detected = {
    dhcp.enable = lib.mkDefault false;
    fingerprint.enable = lib.mkDefault false;
    camera.ipu6.enable = lib.mkDefault false;
  };
}
