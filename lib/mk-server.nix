# strix.lib.mkServer: builds a server, on a machine of its own or as a container or VM in Incus.
#
#   nixosConfigurations.deg-hv-01 = strix.lib.mkServer {
#     target = "bare-metal"; # or "incus-container", "incus-vm"
#     modules = [ ./hardware.nix ./machine.nix ];
#     revision = self.rev or self.dirtyRev or null;
#   };
#
# revision is the commit the server was built from: `nixos-version --configuration-revision`
# shows it on the server, so another machine can tell which state runs where.
{
  self,
  nixpkgs,
  version,
}:

{
  target ? "bare-metal",
  modules ? [ ],
  revision ? null,
}:

let
  branding = import ../branding.nix;
  targets = import ../modules/server/targets { inherit nixpkgs; };
in
assert nixpkgs.lib.assertMsg (targets ? ${target})
  "${branding.id}.lib.mkServer: target is one of ${nixpkgs.lib.concatStringsSep ", " (builtins.attrNames targets)}, not \"${target}\"";
nixpkgs.lib.nixosSystem {
  # No system argument: the machine's configuration sets nixpkgs.hostPlatform.
  specialArgs = {
    distroFlake = self;
    inherit version;
  };
  modules = [
    self.nixosModules.server
    {
      ${branding.id}.server.target = target;
      system.configurationRevision = revision;
    }
  ]
  ++ targets.${target}
  ++ modules;
}
