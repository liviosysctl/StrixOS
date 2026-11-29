# The options of the disk layout (btrfs.nix).
{ lib, ... }:

let
  branding = import ../../branding.nix;
in
{
  options.${branding.id}.storage = {
    enable = lib.mkEnableOption "the disk layout (GPT, ESP, btrfs)";

    device = lib.mkOption {
      type = lib.types.str;
      example = "/dev/disk/by-id/nvme-Samsung_SSD_980_1TB_S64ANS0T123456";
      description = ''
        Whole disk that is overwritten during installation.
        A path under /dev/disk/by-id is more stable than /dev/nvme0n1.
        With wholeDisk = false only the disk the two partitions are on.
      '';
    };

    wholeDisk = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        The ESP and the system partition take the whole disk. false: they are
        two partitions among others on it (next to Windows), made by the
        installer and found by their labels, so labelSuffix must be set.
        Formatting then only touches those two.
      '';
    };

    encrypt = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Encrypt the system partition with LUKS2.";
    };

    swapSize = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = "8G";
      example = "16G";
      description = "Size of the swap file in @swap, null for no swap.";
    };

    labelSuffix = lib.mkOption {
      type = lib.types.strMatching "[a-z0-9]{0,8}";
      default = "";
      example = "4f2a";
      description = ''
        Ends the partition labels, so two disks of ${branding.name} in one machine do not carry
        the same ones and the boot cannot pick the wrong disk: ${branding.id}-esp-4f2a and
        ${branding.id}-system-4f2a instead of disk-main-ESP and disk-main-system. The installer
        chooses one at random. Empty keeps the labels of machines installed before; changing it
        later means relabelling the partitions by hand.
      '';
    };

    systemSize = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "80G";
      description = ''
        Size of the system partition on a whole disk, null for the rest of it. A server leaves
        the rest to the storage pool of Incus (modules/server/incus.nix).
      '';
    };

    homeSnapshots = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Hourly Snapper snapshots of /home with automatic cleanup.";
    };

    hibernation = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Allow hibernation (suspend to disk) into the swap file.
        swapSize must be at least as large as the RAM for that.

        No resume_offset is needed: when hibernating, systemd writes the
        location of the swap file into an EFI variable (HibernateLocation), and
        the initrd reads it on the next boot. NixOS always uses the systemd
        initrd, so nothing else needs to be set. This also works with LUKS,
        because the initrd unlocks first and resumes after.
      '';
    };
  };
}
