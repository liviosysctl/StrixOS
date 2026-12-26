# The service of the Strix app on the PC: <id>-assistant (the service of the session, and its calls
# for scripts). The crate has a neutral name.
#
# assistant.standIn is a small server that answers like the homelab, with made-up data
# (stand-in/main.rs): the shell and the tests run against it, and nothing installs it.
{
  lib,
  rustPlatform,
  makeWrapper,
  libnotify,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;

  crate = {
    inherit (cargo.package) version;
    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./Cargo.toml
        ./Cargo.lock
        ./src
        ./stand-in
        ./tests
      ];
    };
    cargoLock.lockFile = ./Cargo.lock;
  };
in
rustPlatform.buildRustPackage (
  crate
  // {
    pname = "${branding.id}-assistant";

    nativeBuildInputs = [ makeWrapper ];

    postInstall = ''
      mv $out/bin/assistant $out/bin/${branding.id}-assistant
      wrapProgram $out/bin/${branding.id}-assistant \
        --set-default ASSISTANT_ID ${branding.id} \
        --prefix PATH : ${lib.makeBinPath [ libnotify ]}
    '';

    passthru.standIn = rustPlatform.buildRustPackage (
      crate
      // {
        pname = "${branding.id}-stand-in";
        buildFeatures = [ "stand-in" ];
        cargoBuildFlags = [ "--bin=stand-in" ];
        # It is tested with the service, which runs against it
        doCheck = false;
        meta.mainProgram = "stand-in";
      }
    );

    meta = {
      inherit (cargo.package) description;
      mainProgram = "${branding.id}-assistant";
      license = lib.licenses.mit;
      platforms = lib.platforms.linux;
    };
  }
)
