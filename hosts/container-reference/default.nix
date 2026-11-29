# Made-up server: a system container in Incus, like every service of the homelab
{ lib, ... }:

let
  branding = import ../../branding.nix;
in
{
  nixpkgs.hostPlatform = "x86_64-linux";

  networking.hostName = "reference-container";

  ${branding.id} = {
    user = {
      name = branding.id;
      description = "Reference";
    };
    server.authorizedKeys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl reference"
    ];
  };

  system.stateVersion = lib.trivial.release;
}
