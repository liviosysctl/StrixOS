# <id>-deploy: the servers are deployed from here (packages/deploy). It builds a server's system
# from its flake, copies it over SSH and switches to it; the server goes back by itself unless it
# is reached again. Also the first install (nixos-anywhere), the passphrase into the initrd and
# Wake-on-LAN.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
in
{
  config = lib.mkIf config.${id}.desktop.enable {
    environment.systemPackages = [
      ((pkgs.callPackage ../../packages/deploy { }).command "deploy" [
        config.nix.package
        pkgs.openssh
        pkgs.nixos-anywhere
      ])
    ];
  };
}
