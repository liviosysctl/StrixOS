# The homelab on the desktop, installed as <id>-lab: the service that is signed in to it, and the
# command that asks it. The crate has a neutral name; the installed program carries the distro's,
# and so does LAB_ID, which names its socket and its folders. The library beside it is also the
# phone's, which takes it from this repository. It speaks to the shell the way the link does, so
# the crate of the link is built with it. Its tests run while building, against a homelab that
# stands in (tests/standin).
{
  lib,
  rustPlatform,
  makeWrapper,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;
in
rustPlatform.buildRustPackage {
  pname = "${branding.id}-lab";
  inherit (cargo.package) version;

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./examples
      ./src
      ./tests
      ../link/Cargo.toml
      ../link/src
    ];
  };
  sourceRoot = "source/lab";
  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [ makeWrapper ];

  postInstall = ''
    mv $out/bin/lab $out/bin/.${branding.id}-lab
    makeWrapper $out/bin/.${branding.id}-lab $out/bin/${branding.id}-lab \
      --set-default LAB_ID ${branding.id}
  '';

  meta = {
    description = cargo.package.description;
    mainProgram = "${branding.id}-lab";
    platforms = lib.platforms.linux;
  };
}
