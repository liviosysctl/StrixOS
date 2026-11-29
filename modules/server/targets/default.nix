# The targets of a server, picked by lib.mkServer: the modules only that target has, from nixpkgs
# and from the distribution.
{ nixpkgs }:

{
  bare-metal = [ ./bare-metal.nix ];
  incus-container = [
    "${nixpkgs}/nixos/modules/virtualisation/lxc-container.nix"
    ./container.nix
  ];
  incus-vm = [
    "${nixpkgs}/nixos/modules/virtualisation/incus-virtual-machine.nix"
    ./vm.nix
  ];
}
