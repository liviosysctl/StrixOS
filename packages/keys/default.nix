# The keys of a person and of a machine (Settings › Keys), installed as <id>-keys. The crate has
# a neutral name; KEYS_ID names the attributes in the keyring and the machine's folder, and the
# tools it starts come from the store: pkexec starts it with a bare PATH. The policy gives the
# password window of the shell a sentence instead of the store path, for exactly
# /run/current-system/sw/bin/<id>-keys, the path Settings starts it by.
{
  lib,
  rustPlatform,
  openssh,
  systemd,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;
  inherit (branding) id;
in
rustPlatform.buildRustPackage {
  pname = "${id}-keys";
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

  env = {
    KEYS_ID = id;
    KEYS_OPENSSH = "${openssh}/bin";
    KEYS_SYSTEMD_CREDS = "${systemd}/bin/systemd-creds";
  };

  postInstall = ''
    mv $out/bin/keys $out/bin/${id}-keys
    mkdir -p $out/share/polkit-1/actions
    substitute ${./keys.policy} $out/share/polkit-1/actions/${id}.keys.policy --subst-var-by id ${id}
  '';

  meta = {
    inherit (cargo.package) description;
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "${id}-keys";
  };
}
