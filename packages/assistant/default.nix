# The assistant on the PC: <id>-assistant (the service of the session, and its calls for scripts)
# and glados (GLaDOS in the terminal), one program under two names. The crate has a neutral name.
{
  lib,
  rustPlatform,
  makeWrapper,
  libnotify,
  xdg-utils,
  wtype,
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
