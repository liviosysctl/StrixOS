# A server on a machine of its own. systemd-boot, because no other system shares the disk and
# nobody watches the boot, with Secure Boot as an option (secure-boot.nix); the disk layout of the
# desktop without swap and without snapshots of /home, encrypted as an option, with the ways to
# open it unattended (unlock.nix); the kernel of nixpkgs, which ZFS and Incus follow; the care of
# the disks; little power when idle (power.nix).
{
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../../branding.nix;
in
{
  imports = [
    ./secure-boot.nix
    ./unlock.nix
    ./power.nix
  ];

  boot.loader.systemd-boot = {
    enable = true;
    editor = false;
    configurationLimit = 10;
  };
  boot.loader.efi.canTouchEfiVariables = true;

  # The long-term kernel instead of the newest one of the desktop
  boot.kernelPackages = pkgs.linuxPackages;

  ${branding.id}.storage = {
    enable = lib.mkDefault true;
    swapSize = lib.mkDefault null;
    homeSnapshots = lib.mkDefault false;
  };

  services.fstrim.enable = true;
  services.smartd = {
    enable = true;
    # A disk without SMART (a VM, some USB enclosures) is no reason to stop watching the others
    extraOptions = [
      "-q"
      "never"
    ];
  };

  # A machine that hangs starts again after 30 seconds, where the board has a watchdog
  systemd.settings.Manager.RuntimeWatchdogSec = "30s";
}
