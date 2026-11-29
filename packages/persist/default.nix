# Clean Root (packages/persist): one program for a machine whose root is new on every boot.
# modules/storage/impermanence.nix starts `wipe-root` in the initrd, `keep-password` and
# `keep-link` when what they keep changes, all by the store path; `keep-all` (the installer and
# a machine that switches) and `lost` are <id>-persist on the machine. The crate has a neutral
# name; the unit tests run while building.
{
  lib,
  rustPlatform,
  runCommand,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;

  persist = rustPlatform.buildRustPackage {
    pname = "persist";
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
    # Where the module writes what is kept, for keep-all
    env.PERSIST_LIST = "/etc/${branding.id}/persist.list";

    meta = {
      inherit (cargo.package) description;
      license = lib.licenses.mit;
      platforms = lib.platforms.linux;
      mainProgram = "persist";
    };
  };
in
persist
// {
  # <id>-persist on the machine
  command = runCommand "${branding.id}-persist" { meta.mainProgram = "${branding.id}-persist"; } ''
    mkdir -p $out/bin
    ln -s ${lib.getExe persist} $out/bin/${branding.id}-persist
  '';
}
