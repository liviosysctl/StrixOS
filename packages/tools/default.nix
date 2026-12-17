# The tools around /etc/nixos in Rust: rebuild, update, apps, generations, doctor, backup and
# hardware. One program; modules/core/tools.nix installs it under the name of each tool,
# <id>-rebuild, <id>-update and so on, with the settings of the machine and the programs that tool
# starts in its PATH. The crate has a neutral name: the program reads the distribution's id from
# the name it is started by.
# The unit tests run while building.
{
  lib,
  rustPlatform,
  gitMinimal,
}:

let
  cargo = lib.importTOML ./Cargo.toml;
in
rustPlatform.buildRustPackage {
  pname = "tools";
  inherit (cargo.package) version;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
      # The package list of the store's tests
      ./fixtures
    ];
  };
  cargoLock.lockFile = ./Cargo.lock;

  # The interface of the update reads a history of commits: its test makes one
  nativeCheckInputs = [ gitMinimal ];

  meta = {
    inherit (cargo.package) description;
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "tools";
  };
}
