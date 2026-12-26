# The sounds of the desktop (packages/sounds): made while building, by a small program in Rust that
# writes them as WAV, a set for each god in its own key (src/desktop.rs: locking, a message, a
# switch, a device that comes or goes). Its tests, which run with the build, hold them to being
# quiet, short, dull and slow to rise. The shell plays them with pw-play (shell/qml/Sounds.qml).
#
#   share/<id>-sounds/<god>/<sound>.wav
{
  lib,
  rustPlatform,
  runCommand,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;

  maker = rustPlatform.buildRustPackage {
    pname = "sounds";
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
      mainProgram = "sounds";
    };
  };
in
runCommand "${branding.id}-sounds-${cargo.package.version}" { } ''
  ${lib.getExe maker} $out/share/${branding.id}-sounds
''
