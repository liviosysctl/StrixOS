# The assistant on the PC: <id>-assistant (the service of the session, and its calls for scripts)
# and glados (GLaDOS in the terminal), one program under two names. The crate has a neutral name.
{
  lib,
  rustPlatform,
  makeWrapper,
  libnotify,
  xdg-utils,
  wtype,
  # The folder of the shell (shell/qml), for the test against it
  sheet ? null,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;
in
rustPlatform.buildRustPackage {
  pname = "${branding.id}-assistant";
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

  # What GLaDOS is told of Aperture's sheet is tested against the sheet's own files. Only where
  # they are given (the flake's check assistant-contract): else every change of the shell would
  # build this package anew
  env = lib.optionalAttrs (sheet != null) {
    APERTURE_QML = toString (
      lib.fileset.toSource {
        root = sheet;
        fileset = lib.fileset.unions [
          (sheet + "/ApModel.qml")
          (sheet + "/ApSheet.qml")
          (sheet + "/ApStage.qml")
        ];
      }
    );
  };
  checkFlags = lib.optional (sheet == null) "--skip=aperture::contract";

  nativeBuildInputs = [ makeWrapper ];

  # The program reads what it is from the name it is started by
  postInstall = ''
    mv $out/bin/assistant $out/bin/.assistant
    makeWrapper $out/bin/.assistant $out/bin/${branding.id}-assistant \
      --inherit-argv0 \
      --set-default ASSISTANT_ID ${branding.id} \
      --prefix PATH : ${
        lib.makeBinPath [
          libnotify
          wtype
        ]
      }
    makeWrapper $out/bin/.assistant $out/bin/glados \
      --inherit-argv0 \
      --set-default ASSISTANT_ID ${branding.id} \
      --prefix PATH : ${lib.makeBinPath [ xdg-utils ]}
  '';

  meta = {
    inherit (cargo.package) description;
    mainProgram = "${branding.id}-assistant";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
