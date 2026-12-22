# Memory that does not run out at once, what happens when it does, and the shell giving back what
# it no longer uses.
{ config, lib, ... }:

let
  inherit (import ../../branding.nix) id;
in
{
  # Compressed swap in memory, used before the swap file on disk: a full memory slows the machine
  # down instead of freezing it. The swap file stays for hibernation. The kernel's own settings
  # for swap stay too: from zram it reads one page at a time by itself, and vm.page-cluster = 0,
  # often advised for zram, would only slow down the swap file behind it.
  zramSwap = {
    enable = lib.mkDefault true;
    memoryPercent = 50;
    priority = 100;
  };

  # When memory and swap stay full anyway, systemd-oomd ends the app that takes the most (a
  # browser with many tabs, a build) before the whole machine stops answering. NixOS turns oomd
  # on, but watches only the system slices; the apps of a session live in the user slices.
  systemd.oomd = {
    enable = lib.mkDefault true;
    enableUserSlices = lib.mkDefault true;
  };

  # The shell opens and closes windows all day, each drawn by a thread of its own. What such a
  # thread leaves behind stays with the allocator of Quickshell (jemalloc) until somebody clears
  # up; its background thread does that within seconds. At rest that is 15 MB less after some
  # panels, and up to 50 after the lock screen. What the shell starts inherits the setting; a
  # program without jemalloc does not read it.
  systemd.user.services = lib.mkIf (config.${id}.desktop.enable or false) {
    "${id}-shell".environment.MALLOC_CONF = "background_thread:true";
  };
}
