# Deploying servers: <id>-deploy on the machine that deploys (build, copy, switch with automatic
# rollback, install with nixos-anywhere, unlock, Wake-on-LAN) and <id>-activate on the server.
# One program; `command` installs it under one of the two names with the programs it starts in its
# PATH. The crate has a neutral name: the program reads the distribution's id from the name it is
# started by. The unit tests run while building.
{
  lib,
  rustPlatform,
  makeWrapper,
  runCommand,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;

  deploy = rustPlatform.buildRustPackage {
    pname = "deploy";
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

    meta = {
      inherit (cargo.package) description;
      license = lib.licenses.mit;
      platforms = lib.platforms.linux;
      mainProgram = "deploy";
    };
  };
in
deploy
// {
  # <id>-<name>, with `inputs` in its PATH
  command =
    name: inputs:
    runCommand "${branding.id}-${name}"
      {
        nativeBuildInputs = [ makeWrapper ];
        meta.mainProgram = "${branding.id}-${name}";
      }
      ''
        # The program reads its command and the distribution's id from its name
        makeWrapper ${lib.getExe deploy} $out/bin/${branding.id}-${name} \
          --inherit-argv0 \
          --prefix PATH : ${lib.makeBinPath inputs}
      '';
}
