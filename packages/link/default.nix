# The link to the phone, installed as <id>-link (e.g. strix-link). The crate has a neutral name;
# the installed program carries the distro's, and so does LINK_ID, which names its socket, its
# folders and what it shows to the network. The tools it drives are on its PATH, Tesseract with
# German and English only (all languages would be a gigabyte). The loopback tests (pairing, a
# refused stranger, a file, a photo, sound, the touchpad and a network that fails, over QUIC) run
# while building.
{
  lib,
  rustPlatform,
  makeWrapper,
  libxkbcommon,
  wl-clipboard,
  playerctl,
  libnotify,
  wireplumber,
  xdg-utils,
  systemd,
  cliphist,
  fd,
  pipewire,
  tesseract,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;
  # reads the text in photos from the phone's camera (src/service/scan.rs)
  reader = tesseract.override {
    enableLanguages = [
      "deu"
      "eng"
    ];
  };
in
rustPlatform.buildRustPackage {
  pname = "${branding.id}-link";
  inherit (cargo.package) version;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./examples
      ./macros.toml
      ./src
      ./tests
    ];
  };
  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [ makeWrapper ];
  # the layout of the desktop's keyboard, for the phone's keys (src/service/layout.rs)
  buildInputs = [ libxkbcommon ];

  postInstall = ''
    mv $out/bin/link $out/bin/.${branding.id}-link
    makeWrapper $out/bin/.${branding.id}-link $out/bin/${branding.id}-link \
      --set-default LINK_ID ${branding.id} \
      --prefix PATH : ${
        lib.makeBinPath [
          wl-clipboard
          playerctl
          libnotify
          wireplumber
          xdg-utils
          systemd
          cliphist
          fd
          pipewire
          reader
        ]
      }
  '';

  meta = {
    description = cargo.package.description;
    mainProgram = "${branding.id}-link";
    platforms = lib.platforms.linux;
  };
}
