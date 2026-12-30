{
  description = "What builds the firmware of the butler (chip) and his preview in a browser (default)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { nixpkgs, rust-overlay, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ rust-overlay.overlays.default ];
      };
      rust = pkgs.rust-bin.stable.latest.default.override {
        extensions = [ "rust-src" ];
        targets = [ "wasm32-unknown-unknown" ];
      };
      chip = pkgs.callPackage ./nix/xtensa.nix { };
    in
    {
      devShells.${system} = {
        default = pkgs.mkShell { packages = [ rust ]; };
        # For what runs on the chip: `nix develop .#chip`
        chip = pkgs.mkShell {
          packages = [
            chip.rust
            chip.linker
            pkgs.espflash
          ];
        };
      };
      formatter.${system} = pkgs.nixfmt;
    };
}
