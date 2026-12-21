# The sounds of the desktop (packages/sounds): made while building, by a small program in Rust that
# writes them as WAV, a set for each god in its own key. There are two kinds: the calm ones of the
# desktop itself (src/desktop.rs: locking, a message, a switch, a device that comes or goes) and
# the louder ones of Aperture's stage (src/main.rs). Its tests, which run with the build, hold
# the desktop's to being quiet, short, dull and slow to rise. Only the hydraulics of the stage
# are recordings, all in the public domain (recordings/README.md), so there is no licence of
# anyone else to keep. The shell plays them with pw-play (shell/qml/Sounds.qml).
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
        ./recordings/lower.wav
        ./recordings/raise.wav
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
