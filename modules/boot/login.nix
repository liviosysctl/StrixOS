# The login screen as soon as the machine can show it.
#
# greetd comes as a service of the type "idle", which systemd holds back while any other unit is
# still starting, for six seconds at most: a login in the console would otherwise have the messages
# of the boot written into it. Something is always still starting (the network going online,
# <id>-boot-good, which itself waits for the login), so every start lost the whole six seconds. The
# own login draws its screen itself and has no use for that.
#
# What it does need is the graphics driver. Started before that, it would open on the picture of the
# firmware and lose the screen when the driver takes over. So it waits until every graphics card has
# its driver, at most as long as it was held back before (a card without a driver never gets one).
# Not `udevadm settle`: that also waits for a USB device that hangs (modules/hardware/usb.nix).
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  # tuigreet is a login in the console
  console = (config.${branding.id}.desktop.greeter or "") == "tuigreet";

  waitForGraphics = pkgs.writeShellApplication {
    name = "${branding.id}-wait-for-graphics";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      shopt -s nullglob

      # Every graphics card has a screen device, and udev is done with it
      ready() {
        local card class cards
        for card in /sys/bus/pci/devices/*; do
          read -r class <"$card/class" || continue
          [[ $class == 0x03* ]] || continue
          # A virtual card has it one level deeper
          cards=("$card"/drm/card*/dev "$card"/virtio*/drm/card*/dev)
          [ "''${#cards[@]}" -gt 0 ] && [ -e "/run/udev/data/c$(cat "''${cards[0]}")" ] || return 1
        done
      }

      for _ in {1..60}; do
        if ready; then exit; fi
        sleep 0.1
      done
      echo "A graphics card has no driver after six seconds: the login starts anyway."
    '';
  };
in
{
  systemd.services.greetd = lib.mkIf (config.services.greetd.enable && !console) {
    serviceConfig = {
      Type = lib.mkForce "simple";
      ExecStartPre = "-${lib.getExe waitForGraphics}";
    };
  };
}
