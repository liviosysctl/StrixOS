# The other systems in the GRUB menu (packages/boot-menu): run by modules/boot/loader.nix after
# every boot loader install. It probes partitions with blkid from util-linux, by the store path.
# The unit tests run while building.
{
  lib,
  rustPlatform,
  util-linux,
}:

let
  cargo = lib.importTOML ./Cargo.toml;
in
rustPlatform.buildRustPackage {
  pname = "boot-menu";
  inherit (cargo.package) version;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
    ];
  };
  cargoLock.lockFile = ./Cargo.lock;
  env.BLKID = lib.getExe' util-linux "blkid";

  meta = {
    inherit (cargo.package) description;
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "boot-menu";
  };
}
