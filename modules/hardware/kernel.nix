# The newest kernel, for hardware that is newer than the long-term kernel knows: a laptop of this
# year, its Wi-Fi, its graphics. The ISO keeps the kernel of the NixOS installer.
#
# On a desktop the processor is shared out by scx_lavd, a scheduler of sched_ext made for
# interactive machines: what the person looks at (the compositor, the shell, the window in front)
# gets the processor first when a build or an update keeps every core busy, so motion stays
# smooth. scx_loader runs it; should it ever stop or fail, the kernel's own scheduler takes over
# by itself. The frame times of the shell (Search "Frame times") show whether it helps.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.hardware;
in
{
  options.${branding.id}.hardware.scheduler = lib.mkOption {
    type = lib.types.nullOr lib.types.str;
    default = if config.${branding.id}.desktop.enable or false then "scx_lavd" else null;
    defaultText = lib.literalExpression ''"scx_lavd" on a desktop, else null'';
    example = "scx_bpfland";
    description = "The sched_ext scheduler that shares out the processor, or null for the kernel's own.";
  };

  config = {
    boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_latest;

    services.scx-loader = lib.mkIf (cfg.scheduler != null) {
      enable = true;
      config.default_sched = cfg.scheduler;
    };
  };
}
