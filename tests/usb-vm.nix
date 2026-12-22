# A USB device that hangs in front of the keyboard (modules/hardware/usb.nix), in virtual machines:
# QEMU plugs in devices that never answer, or answer late (fixtures/usb-hang.py), and the kernel
# log says when the keyboards come. And the login screen starts although other units still do
# (modules/boot/login.nix).
#
#   nix build .#tests.usb -L
#
# Not part of nix flake check: it boots four VMs, one of them waits for the kernel's own patience.
{ pkgs, ... }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  controller = "0000:00:10.0";

  # Port 1 hangs, 4 is a stick, 5 a hub with a keyboard and a device that answers after two seconds,
  # 10 a keyboard. The late one is behind the hub because the ports of the controller of QEMU stay
  # as they are when they are switched off and on.
  machine =
    number: extra:
    { lib, pkgs, ... }:
    {
      imports = [
        ../modules/hardware/usb.nix
        ../modules/boot/login.nix
        extra
      ];

      # The QEMU of the tests is built without usbredir
      virtualisation.qemu.package = lib.mkForce pkgs.qemu;
      virtualisation.qemu.options = [
        "-device qemu-xhci,id=usbtest,addr=0x10,p2=14,p3=2"
        "-chardev socket,id=hangs,host=127.0.0.1,port=${toString (4000 + number)},reconnect-ms=1000"
        "-device usb-redir,id=hangs,chardev=hangs,bus=usbtest.0,port=1"
        "-blockdev driver=null-co,node-name=stick,size=67108864,read-zeroes=on"
        "-device usb-storage,drive=stick,bus=usbtest.0,port=4"
        "-device usb-hub,bus=usbtest.0,port=5,port-power=on"
        "-device usb-kbd,bus=usbtest.0,port=5.2"
        "-chardev socket,id=late,host=127.0.0.1,port=${toString (4100 + number)},reconnect-ms=1000"
        "-device usb-redir,chardev=late,bus=usbtest.0,port=5.3"
        "-device usb-kbd,bus=usbtest.0,port=10"
      ];
      boot.initrd.availableKernelModules = [
        "xhci_pci"
        "usbhid"
        "hid_generic"
      ];
      boot.kernelPackages = pkgs.linuxPackages_latest;
      # The test reads the kernel's messages
      boot.consoleLogLevel = 7;
    };
in
pkgs.testers.runNixOSTest {
  name = "${id}-usb";

  nodes = {
    # As the kernel does it by itself
    plain = machine 1 { ${id}.hardware.usb.quickStart = false; };

    quick = machine 2 {
      services.greetd = {
        enable = true;
        settings.default_session = {
          user = "greeter";
          command = "${pkgs.coreutils}/bin/sleep infinity";
        };
      };
      # Something that is still starting when the login could be there
      systemd.services.dawdler = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "${pkgs.coreutils}/bin/sleep 20";
        };
      };
    };

    # Somebody has to type a passphrase: the initrd waits
    passphrase = machine 3 {
      boot.initrd.systemd.services.passphrase = {
        wantedBy = [ "initrd.target" ];
        before = [ "initrd.target" ];
        unitConfig.DefaultDependencies = false;
        serviceConfig = {
          Type = "oneshot";
          ExecStart = "/bin/sleep 40";
        };
      };
    };

    ignored = machine 4 {
      ${id}.hardware.usb.ignorePorts = [ "pci-${controller}-usbv2-0:1" ];
      # Says in the kernel log when that is done, to compare it with the kernel's first request
      boot.initrd.services.udev.rules = pkgs.lib.mkAfter ''
        ACTION=="bind", DRIVER=="hub", KERNEL=="*-0:1.0", KERNELS=="usb*", ATTRS{idProduct}=="0002", ATTRS{serial}=="${controller}", RUN+="/bin/sh -c 'echo ignored-port off=$$(cat $sys$devpath/$id-port1/disable) > /dev/kmsg'"
      '';
    };
  };

  skipTypeCheck = true;
  testScript = ''
    import re

    ${builtins.readFile ./fixtures/usb-hang.py}

    devices = []
    for number in range(1, 5):
        devices += [UsbDevice(4000 + number), UsbDevice(4100 + number, FULL_SPEED, answer_after=2)]


    def bus(machine):
        """The number the kernel gave the USB 2 side of the controller of the test"""
        path = machine.succeed("echo /sys/bus/pci/devices/${controller}/usb*")
        found = [p for p in path.split() if machine.succeed(f"cat {p}/speed").strip() == "480"]
        return found[0].rsplit("usb", 1)[1]


    def seconds(machine, message):
        """When the kernel said it, in seconds from its start"""
        log = machine.succeed("journalctl -k -b -o short-monotonic --no-pager")
        line = next((line for line in log.splitlines() if re.search(message, line)), None)
        return float(line.split("]")[0].strip("[ ")) if line else None


    def keyboards(machine, patience):
        """When both keyboards were there: on the controller, and behind the hub"""
        n = bus(machine)
        machine.wait_until_succeeds(f"test -e /sys/bus/usb/devices/{n}-5.2", timeout=patience)
        machine.wait_until_succeeds(f"test -e /sys/bus/usb/devices/{n}-10", timeout=patience)
        times = [seconds(machine, f"usb {n}-{port}: New USB device found") for port in ("10", "5.2")]
        print(machine.succeed(f"journalctl -k -b -o short-monotonic --no-pager | grep -E 'usb ({n}-|usb{n}-port)'"))
        print(f"{machine.name}: keyboards after {times} seconds")
        return times


    with subtest("quick: the keyboards do not wait for the device that hangs"):
        quick.start()
        assert max(keyboards(quick, 60)) < 12
        quick.succeed("grep -q usbcore.initial_descriptor_timeout=600 /proc/cmdline")

    with subtest("quick: the login screen does not wait for units that still start"):
        started = {}
        for unit in ("greetd", "systemd-user-sessions"):
            shown = quick.succeed(f"systemctl show -P ExecMainStartTimestampMonotonic {unit}")
            started[unit] = int(shown) / 1e6
        log = quick.succeed("journalctl -b -o short-monotonic --no-pager -u greetd")
        opened = float(re.search(r"\[ *([0-9.]+)\].*session opened for user greeter", log).group(1))
        print(f"greetd starts at {started['greetd']}, its greeter at {opened}")
        assert "activating" in quick.succeed("systemctl show -P ActiveState dawdler")
        assert opened - started["systemd-user-sessions"] < 3

    with subtest("quick: what is slow comes up in the second round, and the kernel is patient again"):
        n = bus(quick)
        quick.wait_until_succeeds(f"test -e /sys/bus/usb/devices/{n}-5.3", timeout=120)
        quick.succeed(f"test -e /sys/bus/usb/devices/{n}-4")
        quick.wait_until_succeeds("journalctl -b -u ${id}-usb-start | grep -F 'pci-${controller}-usbv2-0:1'", timeout=120)
        quick.wait_until_succeeds("systemctl show -P SubState ${id}-usb-start | grep -x exited", timeout=60)
        print(quick.succeed("journalctl -b -o short-monotonic --no-pager -u ${id}-usb-start"))
        assert quick.succeed("cat /sys/module/usbcore/parameters/initial_descriptor_timeout").strip() == "5000"
        quick.succeed("! grep -l yes /sys/bus/usb/devices/*/*-port*/early_stop")
        quick.succeed("! grep -Lx 00000000 /sys/bus/usb/devices/*/*-port*/quirks | grep .")

    with subtest("quick: a keyboard is taken where the device hung, once that is unplugged"):
        quick.send_monitor_command("device_del hangs")
        quick.sleep(2)
        quick.send_monitor_command("device_add usb-kbd,id=later,bus=usbtest.0,port=1")
        quick.wait_until_succeeds(f"grep -x 0627 /sys/bus/usb/devices/{n}-1/idVendor", timeout=30)
        quick.shutdown()

    with subtest("passphrase: in the initrd the keyboards come too, and all four tries stay"):
        passphrase.start()
        n = bus(passphrase)
        times = keyboards(passphrase, 60)
        begun = float(passphrase.succeed("systemctl show -P InitRDTimestampMonotonic").strip()) / 1e6
        switched = float(passphrase.succeed("systemctl show -P UserspaceTimestampMonotonic").strip()) / 1e6
        print(f"the initrd ran from {begun} to {switched}")
        assert max(times) < 30 < switched
        assert seconds(passphrase, f"usb usb{n}-port1: unable to enumerate USB device") < switched
        passphrase.shutdown()

    with subtest("ignored: the port is off before the kernel asks it anything"):
        ignored.start()
        assert max(keyboards(ignored, 60)) < 12
        off = seconds(ignored, "ignored-port off=1")
        asked = seconds(ignored, f"usb {bus(ignored)}-1:")
        print(f"ignored: off after {off} seconds, asked after {asked}")
        # The controller of QEMU goes on reporting the device; a real one does not
        assert off is not None and (asked is None or off < asked - 0.1)
        ignored.shutdown()

    with subtest("plain: without all this the keyboards come after a minute"):
        plain.start()
        assert min(keyboards(plain, 240)) > 40
  '';
}
