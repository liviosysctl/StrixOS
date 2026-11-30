# The boot loader: GRUB on the ESP (mounted at /boot), as the firmware's
# fallback EFI/BOOT/BOOTX64.EFI (behind shim when Secure Boot is on, see
# secure-boot.nix).
#
# The menu stays hidden: GRUB waits a moment for Esc, F4 or Shift and starts
# the system. When there is another system on the machine, on an ESP of its
# own (Windows, another install of the distro, another Linux), the menu shows
# for a few seconds at every start instead, with an entry for each of them, so
# any can be picked without holding a key. packages/boot-menu finds them after
# every boot loader install; os-prober is not used (see there why).
#
# The menu is drawn in the look of StrixUI and follows the theme: theme.nix
# copies the GRUB theme of the selected theme to /boot/grub/<id>/theme.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.boot;
  # GRUB's own folder on the ESP, and ours in it
  grubDir = "${config.boot.loader.efi.efiSysMountPoint}/grub";
  ownDir = "${grubDir}/${branding.id}";

  # After every install: the other systems on their own ESPs, and the menu shown when there is one
  bootMenu = pkgs.callPackage ../../packages/boot-menu { };
  version = config.system.image.version;
  name = if version == null then branding.name else "${branding.name} ${version}";
  others = lib.escapeShellArgs [
    (lib.getExe bootMenu)
    "--esp"
    config.boot.loader.efi.efiSysMountPoint
    "--dir"
    ownDir
    "--id"
    branding.id
    "--distro"
    branding.name
    "--name"
    name
    "--timeout"
    (toString cfg.menuTimeout)
  ];
in
{
  options.${branding.id}.boot = {
    menuTimeout = lib.mkOption {
      type = lib.types.ints.positive;
      default = 5;
      description = "Seconds the boot menu shows when another system (Windows, another install) is on the machine.";
    };
  };

  config = {
    boot.loader.grub = {
      enable = true;
      efiSupport = true;
      device = "nodev";
      # EFI/BOOT/BOOTX64.EFI, the path every firmware starts without a boot entry.
      # The installer adds a boot entry for that path (<id>-secure-boot boot-entry).
      efiInstallAsRemovable = true;
      # The other systems come from packages/boot-menu, after the entries of this one
      useOSProber = false;
      extraEntries = ''
        if [ -f $prefix/${branding.id}/others.cfg ]; then
          source $prefix/${branding.id}/others.cfg
        fi
      '';
      configurationLimit = 10; # a 1 GiB ESP easily holds that many
      # Esc, F4 or Shift during that second shows the menu
      timeoutStyle = "hidden";
      # The theme brings its own fonts and its own background: the picture of NixOS would be set
      # before any video mode is ("no video mode activated")
      font = null;
      splashImage = null;
      # grub.cfg lies on the ESP GRUB was started from, and so do the kernels: no search by
      # UUID. A search probes every disk, and for each it cannot read GRUB tries to load a file
      # system module, which Secure Boot forbids ("prohibited by secure boot policy").
      fsIdentifier = "provided";
      gfxmodeEfi = "1920x1080,auto";
      extraConfig = ''
        if [ -f $prefix/${branding.id}/theme/theme.txt ]; then
          insmod all_video
          insmod gfxterm
          insmod gfxmenu
          insmod png
          loadfont $prefix/${branding.id}/theme/mono-16.pf2
          loadfont $prefix/${branding.id}/theme/mono-14.pf2
          set gfxmode=${config.boot.loader.grub.gfxmodeEfi}
          set gfxpayload=keep
          terminal_output gfxterm
          set theme=$prefix/${branding.id}/theme/theme.txt
          export theme
        fi
        if [ -z "''${boot_once}" -a -f $prefix/${branding.id}/menu.cfg ]; then
          source $prefix/${branding.id}/menu.cfg
        fi
      '';
      extraInstallCommands = lib.mkBefore ''
        ${others}
      '';
    };
    boot.loader.timeout = lib.mkDefault 1;
    # A removable install never writes boot entries
    boot.loader.efi.canTouchEfiVariables = false;
  };
}
