# Power on a machine of its own: little when idle, a good ratio of work to power under load, and
# never asleep. Settings of the firmware (ASPM, the charge limit of a laptop's battery) stay in
# the firmware.
{ config, lib, ... }:

let
  wireless = config.networking.wireless.enable || config.networking.wireless.iwd.enable;
in
{
  # The energy preference of the CPU, where its driver has one (intel_pstate, amd-pstate): a
  # build still runs at full speed, the light load of most of the day costs less
  systemd.tmpfiles.rules = [
    "w /sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference - - - - balance_power"
  ];

  # A server never sleeps: not when idle, not when the lid of a laptop is closed
  services.logind.settings.Login = {
    HandleLidSwitch = "ignore";
    HandleLidSwitchExternalPower = "ignore";
    HandleLidSwitchDocked = "ignore";
  };
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  # No radios: a server is on a cable, WLAN carries no VLAN trunk. Every WLAN, Bluetooth or other
  # radio is blocked as it appears, unless the machine sets up a wireless network itself.
  services.udev.extraRules = lib.mkIf (!wireless) ''
    ACTION=="add", SUBSYSTEM=="rfkill", ATTR{soft}="1"
  '';

  # Sound chips sleep after a second without sound; nothing plays here
  boot.extraModprobeConfig = "options snd_hda_intel power_save=1";

  boot.kernel.sysctl = {
    # The watchdog of the board (RuntimeWatchdogSec) restarts a hung machine; the NMI watchdog on
    # top keeps a counter interrupting every CPU
    "kernel.nmi_watchdog" = lib.mkDefault 0;
    # Dirty pages are written every 15 seconds instead of every 5: fewer wakeups of the disk
    "vm.dirty_writeback_centisecs" = lib.mkDefault 1500;
  };
}
