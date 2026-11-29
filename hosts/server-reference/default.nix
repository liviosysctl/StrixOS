# Made-up server: bare metal and host of Incus, built like DEG-HV-01 of the homelab, with everything
# a bare-metal server can have on. CI builds it, so the binary cache holds what a real server would
# otherwise compile (lanzaboote among it).
{ lib, ... }:

let
  branding = import ../../branding.nix;
in
{
  nixpkgs.hostPlatform = "x86_64-linux";

  boot.initrd.availableKernelModules = [
    "nvme"
    "ahci"
    "xhci_pci"
    "sd_mod"
    "virtio_pci"
    "virtio_blk"
  ];

  networking.hostName = "reference-server";
  networking.hostId = "8425e349";

  ${branding.id} = {
    user = {
      name = branding.id;
      description = "Reference";
    };
    server = {
      authorizedKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl reference"
      ];
      # Secure Boot with the machine's keys, the disk opened by the TPM or over SSH
      secureBoot.enable = true;
      unlock = {
        tpm.enable = true;
        ssh = {
          enable = true;
          networkModules = [ "r8169" ];
        };
      };
      incus = {
        enable = true;
        address = "192.168.1.10:8443";
        interface = "enp1s0";
        networks = {
          development.vlan = 20;
          core.vlan = 50;
        };
      };
    };
    storage = {
      device = "/dev/vda";
      encrypt = true;
      systemSize = "80G";
    };
  };

  system.stateVersion = lib.trivial.release;
}
