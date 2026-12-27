# The finger on the phone opens the lock screen, installed as <id>-unlock: the service of root that
# checks the signature, and the command PAM and Settings start. The crate has a neutral name;
# UNLOCK_ID and the path of loginctl are set while it builds, because what runs as root or for PAM
# takes neither from its environment. The policy is for exactly this program, which Settings starts
# through pkexec. Its tests run while building; the text that is signed is the link's, which the
# phone has too (link/src/unlock.txt).
{
  lib,
  rustPlatform,
  systemd,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;
  inherit (branding) id;
in
rustPlatform.buildRustPackage {
  pname = "${id}-unlock";
  inherit (cargo.package) version;

  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./examples
      ./src
      ./tests
      ../link/src/unlock.txt
    ];
  };
  sourceRoot = "source/unlock";
  cargoLock.lockFile = ./Cargo.lock;

  env = {
    UNLOCK_ID = id;
    UNLOCK_LOGINCTL = "${systemd}/bin/loginctl";
  };

  postInstall = ''
    mv $out/bin/unlock $out/bin/${id}-unlock
    mkdir -p $out/share/polkit-1/actions
    substitute ${./unlock.policy} $out/share/polkit-1/actions/${id}.unlock.policy \
      --subst-var-by id ${id} --subst-var-by program $out/bin/${id}-unlock
  '';

  meta = {
    inherit (cargo.package) description;
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "${id}-unlock";
  };
}
