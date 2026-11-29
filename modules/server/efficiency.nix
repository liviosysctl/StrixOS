# What keeps a server cheap when idle and fair under load, on every target. What needs the
# hardware (the energy preference of the CPU, the radios, the lid) is in targets/power.nix.
{ config, lib, ... }:

let
  inherit (import ../../branding.nix) id;
in
{
  # No systemd-oomd: it watches the slices of systemd, but the instances of Incus live outside
  # them under limits of their own, and a server has no session apps for it to end. zram and the
  # OOM killer of the kernel stay. One daemon less that keeps polling the memory pressure, in
  # every container too.
  systemd.oomd.enable = false;

  # Deploys and the garbage collection run behind the services: the scheduler treats them as
  # background work, and the disk serves them only when nothing else waits for it
  nix = {
    daemonCPUSchedPolicy = lib.mkDefault "batch";
    daemonIOSchedClass = lib.mkDefault "idle";
  };

  # A server is installed and deployed from another machine, and <id>-activate goes back; the
  # tools of NixOS for doing that on the machine itself stay out (nixos-rebuild brings Python,
  # nixos-generate-config Perl, nixos-option man-db). nixos-version stays.
  system.tools = {
    nixos-rebuild.enable = false;
    nixos-generate-config.enable = false;
    nixos-install.enable = false;
    nixos-enter.enable = false;
    nixos-build-vms.enable = false;
    nixos-option.enable = false;
  };

  # Its configuration lives in a repository on the machine that deploys, not in /etc/nixos: the
  # tools of the desktop around it (rebuild, update, apps) and the language servers of Neovim
  # (nixd reads /etc/nixos) have nothing to work with here
  ${id} = {
    tools.enable = lib.mkDefault false;
    neovim.languageServers = lib.mkDefault false;
  };

  # Not in a container: these belong to the kernel of the host
  boot.kernelModules = lib.mkIf (!config.boot.isContainer) [ "tcp_bbr" ];
  boot.kernel.sysctl = lib.mkIf (!config.boot.isContainer) {
    # Fair queueing and BBR keep the latency low and the links full under load (Tailscale, the
    # tunnel, deploys)
    "net.core.default_qdisc" = lib.mkDefault "fq";
    "net.ipv4.tcp_congestion_control" = lib.mkDefault "bbr";
    # Swap is zram: one page at a time, reading ahead in compressed memory only costs
    "vm.page-cluster" = lib.mkDefault 0;
  };
}
