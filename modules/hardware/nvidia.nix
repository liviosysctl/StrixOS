# NVIDIA's driver. On by itself when nixos-facter found a card of NVIDIA's (detect.nix); a machine
# without a report turns it on with  <id>.hardware.nvidia.enable = true;
#
# - Cards from Turing on (RTX 20, GTX 16 and every newer one) get the newest driver with the open
#   kernel modules: what NVIDIA recommends for them, and the only way Blackwell (RTX 50) runs. The
#   modules come built from cache.nixos.org. The rest of the driver is NVIDIA's binaries, which
#   nobody may hand out changed, so the machine adapts them itself at each new driver.
# - Older cards get the 580 series with the closed modules, the last that supports them.
# - A laptop draws its desktop with the processor's graphics and wakes the NVIDIA card only for
#   what is started with nvidia-offload (PRIME offload).
# - Elsewhere the NVIDIA card draws the desktop, and VA-API and GLX are told to use it.
# - Sleep keeps what is in the card's memory, so windows come back whole.
# - The driver stays out of the initrd, which would otherwise carry its firmware of several tens
#   of megabytes; until it loads, the splash is drawn on what the firmware set up.
{
  config,
  lib,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.hardware.nvidia;
  desktop = config.${branding.id}.desktop.enable or false;
  inherit (config.hardware.facter) report;

  vendor = card: card.vendor.value or 0;
  isNvidia = card: vendor card == 4318; # 0x10de

  cards = report.hardware.graphics_card or [ ];
  nvidiaCards = lib.filter isNvidia cards;
  otherCards = lib.filter (card: !isNvidia card) cards;

  # NVIDIA numbers its chips by generation: every card from Turing on has a PCI device id of
  # 0x1e00 or more, every older one less. Without a report, the newest driver.
  modern = lib.all (card: (card.device.value or 0) >= 7680) nvidiaCards;

  # "0000:01:00.0" as the driver wants it, "PCI:1@0:0:0"
  busId =
    card:
    let
      parts = builtins.match "([0-9a-f]+):([0-9a-f]+):([0-9a-f]+)\\.([0-7])" (card.sysfs_bus_id or "");
      number = i: toString (lib.fromHexString (builtins.elemAt parts i));
    in
    if parts == null then "" else "PCI:${number 1}@${number 0}:${number 2}:${number 3}";

  # Portable, laptop, notebook, hand held, sub notebook, tablet, convertible, detachable
  portable = lib.elem (report.smbios.chassis.chassis_type.value or 0) [
    8
    9
    10
    11
    14
    30
    31
    32
  ];
  firstOf = id: lib.findFirst (card: vendor card == id) null otherCards;
  intel = firstOf 32902; # 0x8086
  amd = firstOf 4098; # 0x1002
  offload = portable && nvidiaCards != [ ] && (intel != null || amd != null);
in
{
  options.${branding.id}.hardware.nvidia.enable = lib.mkOption {
    type = lib.types.bool;
    default = nvidiaCards != [ ];
    defaultText = lib.literalMD "whether nixos-facter found a card of NVIDIA's";
    description = "NVIDIA's driver.";
  };

  config = lib.mkMerge [
    # The early graphics of detect.nix without NVIDIA's cards
    {
      hardware.facter.detected.boot.graphics.kernelModules = lib.mkDefault (
        lib.uniqueStrings (lib.concatMap (card: card.driver_modules or [ ]) otherCards)
      );
    }

    (lib.mkIf cfg.enable {
      # How NixOS turns the driver on, also without X
      services.xserver.videoDrivers = [ "nvidia" ];
      hardware.graphics.enable = lib.mkDefault true;

      hardware.nvidia = {
        open = lib.mkDefault modern;
        branch = lib.mkIf (!modern) (lib.mkDefault "legacy_580");
        # What is in the card's memory survives sleep; the kernel tells the open modules when
        powerManagement.enable = lib.mkDefault modern;
        nvidiaSettings = lib.mkDefault desktop;
        # A server without a screen keeps its cards ready for the next job
        nvidiaPersistenced = lib.mkDefault (!desktop);
        prime = lib.mkIf offload {
          offload = {
            # Above the mkDefault of nixpkgs, below a value set in machine.nix
            enable = lib.mkOverride 900 true;
            enableOffloadCmd = lib.mkDefault true;
          };
          nvidiaBusId = lib.mkDefault (busId (builtins.head nvidiaCards));
          intelBusId = lib.mkIf (intel != null) (lib.mkDefault (busId intel));
          amdgpuBusId = lib.mkIf (intel == null) (lib.mkDefault (busId amd));
        };
      };

      nixpkgs.config.allowUnfreePackages = [
        "nvidia-x11"
        "nvidia-settings"
        "nvidia-kernel-modules"
      ];

      environment.sessionVariables = lib.mkIf (desktop && !config.hardware.nvidia.prime.offload.enable) {
        LIBVA_DRIVER_NAME = "nvidia";
        __GLX_VENDOR_LIBRARY_NAME = "nvidia";
      };
    })
  ];
}
