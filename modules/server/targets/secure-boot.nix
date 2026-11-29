# Secure Boot on a bare-metal server, with lanzaboote: systemd-boot starts only images signed with
# the keys of this machine. They are made on the machine at the first start (/var/lib/sbctl) and
# written into the firmware at the next, by systemd-boot. For that the firmware has to be in
# setup mode once: clear its Secure Boot keys in the settings before installing. The keys of
# Microsoft stay beside them, so the option ROMs of cards still start.
{
  config,
  lib,
  distroFlake,
  ...
}:

let
  branding = import ../../../branding.nix;
  cfg = config.${branding.id}.server.secureBoot;
in
{
  imports = [ distroFlake.inputs.lanzaboote.nixosModules.lanzaboote ];

  options.${branding.id}.server.secureBoot.enable =
    lib.mkEnableOption "Secure Boot with the keys of this machine (lanzaboote)";

  config = lib.mkIf cfg.enable {
    # lanzaboote installs systemd-boot itself, with the signed images
    boot.loader.systemd-boot.enable = lib.mkForce false;
    boot.lanzaboote = {
      enable = true;
      pkiBundle = "/var/lib/sbctl";
      autoGenerateKeys.enable = true;
      autoEnrollKeys = {
        enable = true;
        autoReboot = true;
      };
    };
  };
}
