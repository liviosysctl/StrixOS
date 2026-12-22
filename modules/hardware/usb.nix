# A USB device that hangs must not hold up the keyboard.
#
# The kernel sets up the ports of a USB controller one after the other. A device that is plugged in
# but does not answer (an audio adapter whose firmware hangs keeps its power, and so hangs, across
# every reboot) costs it 55 seconds: four tries, made of requests that wait for five seconds each.
# The keyboard on a port behind it comes only after that, long after the login.
#
# The start therefore goes round the ports twice:
# 1. Quick. A request waits for 0.6 seconds; the USB specification gives a device 0.5 (9.2.6.4).
#    That holds in the initrd too, where all four tries stay, so a keyboard that needs one of the
#    later ones still types the passphrase. Once the system itself runs, a port gets two tries.
# 2. Patient, when every device that answers is there. The kernel's own waiting time is back, also
#    for whatever is plugged in from then on, and a port that was given up gets the two tries it
#    missed. What needs long to answer comes up here.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.hardware.usb;

  usbStart = pkgs.writeShellApplication {
    name = "${id}-usb-start";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      shopt -s nullglob
      devices=/sys/bus/usb/devices

      # A device can go at any moment, and its files with it
      put() { echo "$1" 2>/dev/null >"$2" || true; }

      # A hub is locked while the kernel goes round its ports, and "disable" is read under that lock
      wait_for_round() {
        local first
        for first in "$devices"/*:1.0/*-port1/disable; do cat "$first" >/dev/null 2>&1 || true; done
      }

      # What ignorePorts calls a port of the machine itself; nothing for one of a hub plugged into it
      port_name() {
        local root controller side
        root=$(realpath "$1/../..")
        controller=$(cat "$root/serial" 2>/dev/null || true)
        side=$(cat "$root/idProduct" 2>/dev/null || true)
        case $1:$controller in
          */*-0:1.0/*:*:*:*.*) echo "pci-$controller-usbv''${side#000}-0:''${1##*-port}" ;;
        esac
      }

      try_again() {
        local port=$1 name
        put 1 "$port/disable"
        # The first round asked for the descriptor first; the tries left give the address first
        put 1 "$port/quirks"
        put 0 "$port/disable"
        # The kernel notices the device in that time and starts; two tries, not four
        sleep 2
        put 1 "$port/early_stop"
        cat "$port/disable" >/dev/null 2>&1 || true
        put 0 "$port/early_stop"
        put 0 "$port/quirks"
        if [ -e "$port/device" ]; then
          echo "''${port##*/}: the device answered in the second round."
          return
        fi
        echo "<4>''${port##*/}: a device is plugged in that does not answer. Unplug it and plug it in again."
        name=$(port_name "$port")
        if [ -n "$name" ]; then
          echo "<4>To keep the port switched off: ${id}.hardware.usb.ignorePorts = [ \"$name\" ];"
        fi
      }

      for port in "$devices"/*:1.0/*-port*; do put 1 "$port/early_stop"; done
      wait_for_round
      # What is plugged into a hub comes after the hub
      sleep 5
      wait_for_round

      put 5000 /sys/module/usbcore/parameters/initial_descriptor_timeout
      for port in "$devices"/*:1.0/*-port*; do put 0 "$port/early_stop"; done
      for port in "$devices"/*:1.0/*-port*; do
        # Fine, or a USB 3 socket whose device came up as USB 2 (or the other way round), or empty
        if [ -e "$port/device" ] || [ -e "$port/peer/device" ]; then continue; fi
        if [ "$(cat "$port/state" 2>/dev/null || true)" = "not attached" ]; then continue; fi
        try_again "$port"
      done
    '';
  };

  # "pci-0000:80:14.0-usbv2-0:1": the controller, its USB 2 or USB 3 side, the port
  portPattern = "pci-([0-9a-f:.]+)-usbv([23])-0:([0-9]+)";

  # Runs when the driver has the root hub, a fifth of a second before the kernel looks at the first
  # port. Should it be at the port already, "disable" would wait for the end of the round and udev
  # with it: then the port is left alone.
  ignoreRule =
    port:
    let
      part = builtins.elemAt (builtins.match portPattern port);
    in
    lib.concatStringsSep ", " [
      ''ACTION=="bind", SUBSYSTEM=="usb", DRIVER=="hub", KERNEL=="*-0:1.0", KERNELS=="usb*"''
      ''ATTRS{serial}=="${part 0}", ATTRS{idVendor}=="1d6b", ATTRS{idProduct}=="000${part 1}"''
      ''RUN+="/bin/sh -c 'cd $sys$devpath/$id-port${part 2} && read -r state < state && [ \"$$state\" = \"not attached\" ] && echo 1 > disable'"''
    ];
  ignoreRules = lib.concatMapStrings (port: ignoreRule port + "\n") cfg.ignorePorts;
in
{
  options.${id}.hardware.usb = {
    quickStart = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether a USB device that does not answer is given up quickly at the start and tried again
        later, so that it does not hold up the keyboard. Off, the kernel waits as long as it does
        by itself, up to a minute for each such device.
      '';
    };

    ignorePorts = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching portPattern);
      default = [ ];
      example = [ "pci-0000:80:14.0-usbv2-0:1" ];
      description = ''
        USB ports of the machine that stay switched off, for a port that is broken or has a device
        in it that hangs. Written as in /dev/input/by-path: the controller, its USB 2 or USB 3
        side, the port. `journalctl -b -u ${id}-usb-start` names the port of a device that does
        not answer.
      '';
    };
  };

  config = lib.mkIf (!config.boot.isContainer) (
    lib.mkMerge [
      (lib.mkIf cfg.quickStart {
        boot.kernelParams = [ "usbcore.initial_descriptor_timeout=600" ];

        systemd.services."${id}-usb-start" = {
          description = "Keep USB devices that do not answer from holding up the others";
          wantedBy = [ "sysinit.target" ];
          # From the first moment of the system, and nothing waits for it
          unitConfig.DefaultDependencies = false;
          conflicts = [ "shutdown.target" ];
          before = [ "shutdown.target" ];
          restartIfChanged = false;
          serviceConfig = {
            Type = "exec";
            RemainAfterExit = true;
            ExecStart = lib.getExe usbStart;
            # It may be waiting for the kernel, and no signal ends that
            TimeoutStopSec = 2;
          };
        };
      })

      (lib.mkIf (cfg.ignorePorts != [ ]) {
        # The controller is found in the initrd, one that needs a driver of the system after it
        boot.initrd.services.udev.rules = ignoreRules;
        services.udev.extraRules = ignoreRules;
      })
    ]
  );
}
