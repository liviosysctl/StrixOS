# Workshop, the window for the tests of a repository: <id>-workshop opens it (shell/qml/Workshop.qml,
# run by Quickshell), and the same program runs the tests, keeps what they said, and brings what
# waits for a yes to the window. What a repository tests, and in which order, stands in the
# workshop.toml at its top.
#
#   $out/bin/<id>-workshop           [PAGE] | run KIND [FOLDER] | checked ok | ask | usage
#   $out/share                       the desktop entry, and the sentence of the password window
#
# What the steps of a repository start (nix, cargo) comes from the session's PATH, as in a terminal;
# what Workshop needs itself is behind that.
{
  lib,
  callPackage,
  rustPlatform,
  makeWrapper,
  makeDesktopItem,
  git,
  libnotify,
  polkit,
  quickshell,
  # The folder with Workshop.qml
  shell ? callPackage ../shell { },
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;
  inherit (branding) id;

  entry = makeDesktopItem {
    name = "${id}-workshop";
    desktopName = "Workshop";
    comment = "Tests, sessions of Claude Code, and what waits for you";
    exec = "${id}-workshop";
    icon = "${id}-app";
    startupNotify = true;
    startupWMClass = "${id}-workshop";
    keywords = [
      "tests"
      "claude"
      "sessions"
      "usage"
    ];
    categories = [ "Development" ];
  };
in
rustPlatform.buildRustPackage {
  pname = "${id}-workshop";
  inherit (cargo.package) version;

  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
      ./tests
    ];
  };
  cargoLock.lockFile = ./Cargo.lock;

  env.WORKSHOP_ID = id;

  nativeBuildInputs = [ makeWrapper ];
  # The tests run whole runs in repositories they make
  nativeCheckInputs = [ git ];

  postInstall = ''
    test -s ${shell}/Workshop.qml || { echo "the shell has no Workshop.qml"; exit 1; }
    mv $out/bin/workshop $out/bin/${id}-workshop
    mkdir -p $out/share/polkit-1/actions
    cp -r ${entry}/share/applications $out/share/
    substitute ${./workshop.policy} $out/share/polkit-1/actions/${id}.workshop.policy --subst-var-by id ${id}
  '';

  # The window asks the program that opened it, so both are always of one version
  postFixup = ''
    wrapProgram $out/bin/${id}-workshop \
      --set WORKSHOP_WINDOW ${shell}/Workshop.qml \
      --set WORKSHOP_HELPER $out/bin/${id}-workshop \
      --set-default QML_IMPORT_PATH /run/current-system/sw/share/${id}-ui/qml \
      --suffix PATH : ${
        lib.makeBinPath [
          git
          libnotify
          polkit
          quickshell
        ]
      }
  '';

  meta = {
    inherit (cargo.package) description;
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
    mainProgram = "${id}-workshop";
  };
}
