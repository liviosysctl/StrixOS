# A host of Incus in a VM: the pool on a disk of its own, the macvlan network and the profile of a
# VLAN, and a container of the distribution started from its own image.
#
#   nix build .#tests.incus -L
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  # The container that is imported and started
  container = self.nixosConfigurations."${id}-container-reference".config;
in
pkgs.testers.runNixOSTest {
  name = "${id}-incus";

  node.pkgsReadOnly = false;
  node.specialArgs = {
    distroFlake = self;
    inherit (self.lib) version;
  };

  nodes.machine =
    { lib, ... }:
    {
      imports = [
        self.nixosModules.server
      ]
      ++ (import ../modules/server/targets { nixpkgs = pkgs.path; }).bare-metal;

      ${id} = {
        server = {
          target = "bare-metal";
          authorizedKeys = [ keys.snakeOilPublicKey ];
          incus = {
            enable = true;
            address = "[::]:8443";
            interface = "eth1";
            networks.development.vlan = 20;
            # A disk of its own in the VM, the layout is not used
            poolDevice = "/dev/vdb";
          };
        };
        user.name = "alice";
        storage.enable = false;
      };

      networking.hostId = "8425e349";
      virtualisation = {
        memorySize = 2048;
        diskSize = 8192;
        emptyDiskImages = [ 4096 ];
      };

      system.stateVersion = lib.trivial.release;
    };

  testScript = ''
    # Without stdin, or incus exec waits on the stdin of the test driver
    def in_container(command):
        return "incus exec c1 --disable-stdin --force-interactive -- " + command

    machine.wait_for_unit("incus.service")
    machine.wait_for_unit("incus-preseed.service")

    with subtest("the pool of its unit, the network and the profile of the preseed"):
        machine.succeed("zpool list incus")
        machine.succeed("incus storage show default | grep -q 'driver: zfs'")
        machine.succeed("incus network show development | grep -q 'type: macvlan'")
        machine.succeed("incus profile show development | grep -q 'snapshots.schedule'")
        machine.succeed("id -nG alice | grep -qw incus-admin")
        machine.wait_for_unit("incus-pool-properties.service")
        machine.succeed("zfs get -H -o value compression incus | grep -x zstd")
        machine.succeed("zfs get -H -o value atime incus | grep -x off")

    with subtest("a container of the distribution from its own image"):
        machine.succeed("incus image import ${container.system.build.incusImage}/metadata.tar.xz ${container.system.build.incusImage}/rootfs.squashfs --alias ${id}/server")
        machine.succeed("incus launch ${id}/server c1 --storage default")
        # Up when the boot is through, degraded or not; what failed is printed
        machine.wait_until_succeeds(in_container("systemctl is-system-running --wait") + " | grep -Eqx 'running|degraded'", timeout=900)
        print(machine.succeed(in_container("systemctl --failed --no-legend")))
        machine.succeed(in_container("systemctl is-active systemd-networkd sshd.socket"))
        machine.fail(in_container("systemctl cat ${id}-theme.service"))
        print(machine.succeed(in_container("free -m")))
        print(machine.succeed(in_container("ps -eo rss=,comm= --sort=-rss")))
        print(machine.succeed("zfs get -H -o name,property,value compression,atime,xattr,acltype -r incus | grep -v @"))
        print(machine.succeed("incus list"))

    with subtest("after a restart the pool is there and the preseed is applied again"):
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("incus.service")
        machine.wait_for_unit("incus-pool.service")
        machine.wait_for_unit("incus-preseed.service")
        machine.succeed("zpool list incus")
        machine.succeed("incus storage show default | grep -q 'driver: zfs'")
        machine.succeed("incus profile show development | grep -q 'snapshots.schedule'")
        machine.succeed("incus list --format csv --columns n | grep -qx c1")
        print(machine.succeed("systemctl --failed --no-legend"))
        machine.fail("systemctl is-failed incus-pool.service incus-preseed.service incus-pool-properties.service")
  '';
}
