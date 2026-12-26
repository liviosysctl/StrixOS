# The server (lib.mkServer): a machine without a screen, reached over SSH, with the terminal of the
# desktop. No theme engine: the prompt (shell/terminal) takes its colors by number from the terminal
# one connects with. Where it runs is the target, chosen by mkServer (targets/):
#   bare-metal       a machine of its own: boot loader, disk layout, the care of disks
#   incus-container  a system container in Incus: no boot loader, no disks, no hardware
#   incus-vm         a virtual machine in Incus, where a kernel of its own is needed
#   base        what every server has: SSH with keys only, systemd-networkd, nftables, a small journal
#   efficiency  cheap when idle, fair under load
#   incus       a bare-metal server as the host of Incus
{ lib, ... }:

let
  branding = import ../../branding.nix;
in
{
  imports = [
    ./base.nix
    ./efficiency.nix
    ./incus.nix
  ];

  options.${branding.id}.server = {
    target = lib.mkOption {
      type = lib.types.enum [
        "bare-metal"
        "incus-container"
        "incus-vm"
      ];
      readOnly = true;
      description = "Where the server runs. Set by lib.mkServer, which brings the modules of that target.";
    };

    authorizedKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      example = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA... user@desktop" ];
      description = ''
        SSH keys that may log in as the user and as root. Deploys from another machine come as
        root. A server takes no passwords over SSH.
      '';
    };
  };
}
