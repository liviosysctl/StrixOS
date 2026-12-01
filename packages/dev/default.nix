# The commands for working on the distribution in Rust (packages/dev): the commit-message check,
# the system a commit builds, the pages of the installer as pictures, the release files of an ISO
# (CI: nix run .#dev -- package-iso ISO OUT) and the check of the tab completion (tests/eval.nix).
# The dev shell has it as `dev` and points Git at share/git-hooks, where the program is the hook
# commit-msg. The programs it starts (git, nix, qml, the shells) come from the PATH it is run in.
# The unit tests run while building.
{
  lib,
  rustPlatform,
}:

let
  cargo = lib.importTOML ./Cargo.toml;
in
rustPlatform.buildRustPackage {
  pname = "dev";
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

  # Git starts a hook by its name, and the program reads that name
  postInstall = ''
    mkdir -p $out/share/git-hooks
    ln -s $out/bin/dev $out/share/git-hooks/commit-msg
  '';

  meta = {
    inherit (cargo.package) description;
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "dev";
  };
}
