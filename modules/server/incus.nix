# A bare-metal server as the host of Incus (DEG-HV-01 in the homelab): Incus LTS with its web UI,
# a ZFS pool on the partition the disk layout leaves free, one macvlan network per VLAN and a
# profile of the same name for the instances in it. Instances, volumes and snapshots are made at
# runtime, not here. The preseed only creates and changes, it never deletes.
{
  config,
  lib,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.server.incus;
  storage = config.${id}.storage;
  poolLabel = "${id}-incus";
  # The name of the ZFS pool Incus makes
  pool = "incus";
  # The pool on the partition of the disk layout, not on a disk of its own
  onLayout = cfg.poolDevice == "/dev/disk/by-partlabel/${poolLabel}";
in
{
  options.${id}.server.incus = {
    enable = lib.mkEnableOption "Incus on this server";

    address = lib.mkOption {
      type = lib.types.str;
      example = "192.168.1.10:8443";
      description = "Where the API and the web UI listen (core.https_address).";
    };

    interface = lib.mkOption {
      type = lib.types.str;
      example = "enp1s0";
      description = "The network port the VLANs of the instances arrive on, as a trunk.";
    };

    networks = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule {
          options.vlan = lib.mkOption {
            type = lib.types.ints.between 1 4094;
            description = "The VLAN of the network.";
          };
        }
      );
      default = { };
      example = {
        development.vlan = 20;
        core.vlan = 50;
      };
      description = ''
        One macvlan network per VLAN, and a profile of the same name: eth0 in that network, the
        root disk in the pool, nesting, start with the host and the daily snapshots. The host
        and its instances do not talk to each other directly, their traffic goes through the
        gateway.
      '';
    };

    snapshots = {
      schedule = lib.mkOption {
        type = lib.types.str;
        default = "0 3 * * *";
        description = "When every instance gets its snapshot, as cron. No deploys around this time.";
      };
      expiry = lib.mkOption {
        type = lib.types.str;
        default = "7d";
        description = "How long a snapshot is kept.";
      };
    };

    poolDevice = lib.mkOption {
      type = lib.types.str;
      default = "/dev/disk/by-partlabel/${poolLabel}";
      defaultText = lib.literalExpression ''"/dev/disk/by-partlabel/''${id}-incus"'';
      description = ''
        The block device of the ZFS pool. By default the partition the disk layout leaves free
        (${id}.storage.systemSize); another one is a disk of its own.
      '';
    };

    zfsCacheSize = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2 * 1024 * 1024 * 1024;
      defaultText = lib.literalExpression "2 * 1024 * 1024 * 1024";
      description = "Most memory the cache of ZFS takes, in bytes (zfs_arc_max).";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion = config.${id}.server.target == "bare-metal";
        message = "${id}.server.incus: Incus runs on a bare-metal server.";
      }
      {
        assertion = onLayout -> storage.enable && storage.wholeDisk && storage.systemSize != null;
        message = "${id}.server.incus: the pool takes the rest of the disk, so ${id}.storage.systemSize must leave some.";
      }
      {
        assertion = config.networking.hostId != null;
        message = "${id}.server.incus: ZFS needs networking.hostId (eight hex digits).";
      }
    ];

    # The rest of the disk, without a file system: Incus makes the pool on it
    disko.devices = lib.mkIf onLayout {
      disk.main.content.partitions.incus = {
        size = "100%";
        label = poolLabel;
      };
    };

    boot.supportedFilesystems.zfs = true;
    boot.zfs.forceImportRoot = false;
    boot.kernelParams = [ "zfs.zfs_arc_max=${toString cfg.zfsCacheSize}" ];

    virtualisation.incus = {
      enable = true;
      ui.enable = true;
      preseed = {
        config."core.https_address" = cfg.address;
        networks = lib.mapAttrsToList (name: network: {
          inherit name;
          type = "macvlan";
          config = {
            parent = cfg.interface;
            vlan = toString network.vlan;
          };
        }) cfg.networks;
        profiles = lib.mapAttrsToList (name: _: {
          inherit name;
          config = {
            "security.nesting" = "true";
            "boot.autostart" = "true";
            "snapshots.schedule" = cfg.snapshots.schedule;
            "snapshots.expiry" = cfg.snapshots.expiry;
          };
          devices = {
            eth0 = {
              name = "eth0";
              type = "nic";
              network = name;
            };
            root = {
              path = "/";
              pool = "default";
              type = "disk";
            };
          };
        }) cfg.networks;
      };
    };

    # The pool is made once, by a unit of its own and not by the preseed: after making it, Incus
    # keeps the name of the pool as its source and refuses the device from then on, and the
    # preseed is applied at every start. The profiles of the preseed put their root disk in it.
    systemd.services.incus-pool = {
      description = "ZFS pool of Incus on ${cfg.poolDevice}";
      wantedBy = [ "incus.service" ];
      after = [ "incus.service" ];
      bindsTo = [ "incus.service" ];
      partOf = [ "incus.service" ];
      before = [ "incus-preseed.service" ];
      requiredBy = [ "incus-preseed.service" ];
      path = [ config.virtualisation.incus.package ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        if ! incus storage list --format csv --columns n | grep -qx default; then
          incus storage create default zfs source=${cfg.poolDevice} zfs.pool_name=${pool}
        fi
      '';
    };

    # The pool compresses with zstd, which gives up early on data that does not shrink, and writes
    # no access times. Set on its top dataset at every start; every dataset of Incus inherits it.
    systemd.services.incus-pool-properties = {
      description = "Compression and no access times for the pool of Incus";
      wantedBy = [ "multi-user.target" ];
      after = [ "incus-preseed.service" ];
      wants = [ "incus-preseed.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${config.boot.zfs.package}/bin/zfs set compression=zstd atime=off ${pool}";
      };
    };

    # Pages that several VMs hold the same (the same system, the same libraries) are kept once.
    # Containers share the kernel of the host and need none of it; without VMs ksmd has nothing
    # to scan.
    hardware.ksm.enable = true;

    # The user may work with Incus without sudo
    users.users.${config.${id}.user.name}.extraGroups = [ "incus-admin" ];
  };
}
