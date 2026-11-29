# Opening the encrypted disk of a bare-metal server (<id>.storage.encrypt) with nobody at it.
#   tpm  The TPM opens it at boot when the boot chain is the expected one. lanzaboote measures
#        the boot (PCR 4: boot loader and image, PCR 7: Secure Boot and its keys) and keeps the
#        policy of the TPM (systemd-pcrlock) in step with every new generation. Needs Secure
#        Boot. Whenever the policy does not match (the first boot, a changed firmware), the
#        passphrase is asked for instead. It protects a disk taken out of the machine, not one
#        left in it for someone with time.
#   ssh  The passphrase over SSH into the initrd, from another machine: the keys of
#        <id>.server.authorizedKeys, a host key of its own, the driver of the network port.
{ config, lib, ... }:

let
  branding = import ../../../branding.nix;
  inherit (branding) id;
  server = config.${id}.server;
  cfg = server.unlock;
  # The volume of the disk layout (modules/storage/btrfs.nix), when it is encrypted
  luks = config.boot.initrd.luks.devices.cryptsystem;
in
{
  options.${id}.server.unlock = {
    tpm.enable = lib.mkEnableOption "opening the disk with the TPM at boot";

    ssh = {
      enable = lib.mkEnableOption "typing the passphrase over SSH into the initrd";

      port = lib.mkOption {
        type = lib.types.port;
        default = 2222;
        description = "The port of SSH in the initrd, another than the system's, so the host keys do not clash.";
      };

      hostKey = lib.mkOption {
        type = lib.types.str;
        default = "/etc/secrets/initrd/ssh_host_ed25519_key";
        description = ''
          The host key of SSH in the initrd, a file on the machine (not in the store). The
          install puts it there; it lies unencrypted in the initrd on the ESP, so it is a key of
          its own, never the system's.
        '';
      };

      networkModules = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        example = [ "r8169" ];
        description = "The driver of the network port, so the initrd finds it (lspci -k shows it).";
      };
    };
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = (cfg.tpm.enable || cfg.ssh.enable) -> config.${id}.storage.encrypt;
          message = "${id}.server.unlock: only an encrypted disk is opened, set ${id}.storage.encrypt.";
        }
        {
          assertion = cfg.tpm.enable -> server.secureBoot.enable;
          message = "${id}.server.unlock.tpm needs ${id}.server.secureBoot: the TPM trusts only a measured boot.";
        }
      ];
    }

    (lib.mkIf cfg.tpm.enable {
      security.tpm2.enable = true;
      boot.initrd.systemd.tpm2.enable = true;
      # The key of the volume goes into PCR 15 once it is open
      boot.initrd.luks.devices.cryptsystem.crypttabExtraOpts = [
        "tpm2-device=auto"
        "tpm2-measure-pcr=yes"
      ];
      boot.lanzaboote = {
        # systemd-pcrlock predicts at most four generations
        configurationLimit = 4;
        measuredBoot = {
          enable = true;
          pcrs = [
            4
            7
          ];
          autoCryptenroll = {
            enable = true;
            inherit (luks) device;
          };
        };
      };
    })

    (lib.mkIf cfg.ssh.enable {
      boot.initrd.availableKernelModules = cfg.ssh.networkModules;
      boot.initrd.network = {
        enable = true;
        ssh = {
          enable = true;
          inherit (cfg.ssh) port;
          inherit (server) authorizedKeys;
          hostKeys = [ cfg.ssh.hostKey ];
        };
      };
      boot.initrd.systemd.network.networks."10-ether" = {
        matchConfig.Type = "ether";
        networkConfig.DHCP = "yes";
      };
      # Who logs in is asked for the passphrase and nothing else
      boot.initrd.systemd.users.root.shell = "/bin/systemd-tty-ask-password-agent";
    })
  ];
}
