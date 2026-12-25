# The assistant on the PC: <id>-assistant (the service of the session, and its calls for scripts)
# and glados (the staff in the terminal), one program under two names. The crate has a neutral name.
#
# assistant.standIn is a small server that answers like the homelab, with made-up data
# (stand-in/main.rs): the shell and the tests run against it, and nothing installs it.
{
  lib,
  rustPlatform,
  fetchurl,
  makeWrapper,
  grim,
  libnotify,
  pipewire,
  whisper-cpp,
  wl-clipboard,
  wtype,
  xdg-utils,
  # Dictation in the chat: the recogniser and its model
  dictation ? true,
  # The folder of the shell (shell/qml), for the test against it
  sheet ? null,
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;

  # The speech model of whisper.cpp (MIT): `small`, made for many languages, shrunk to 5 bits. Tried
  # with spoken German and English of about ten seconds and some noise, on four slow cores as a
  # laptop has them: `base` (60 MB) answers after 1.2 s, but makes other words of much of the German;
  # this one (190 MB) after 4 s, with a word or two wrong; `large-v3-turbo` (570 MB) gets nearly
  # all, but after 17 s, longer than it took to say.
  speech = fetchurl {
    url = "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-small-q5_1.bin";
    hash = "sha256-roXkqTXXpWe9EC/lWvwWu1lb22GOEbL8dZG8CBIEEbs=";
  };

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

    # What GLaDOS is told of Aperture's sheet is tested against the sheet's own files, and dictation
    # with the real recogniser. Only where the sheet is given (the flake's check assistant-contract):
    # else every change of the shell would build this package anew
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
      ASSISTANT_SPEECH_MODEL = speech;
      ASSISTANT_SPEECH_SAMPLE = "${whisper-cpp.src}/samples/jfk.wav";
    };
    nativeCheckInputs = lib.optional (sheet != null) whisper-cpp;
    checkFlags = [ (if sheet == null then "--skip=aperture::contract" else "--include-ignored") ];

    nativeBuildInputs = [ makeWrapper ];

    # The program reads what it is from the name it is started by
    postInstall = ''
      mv $out/bin/assistant $out/bin/.assistant
      makeWrapper $out/bin/.assistant $out/bin/${branding.id}-assistant \
        --inherit-argv0 \
        --set-default ASSISTANT_ID ${branding.id} \
        --prefix PATH : ${
          lib.makeBinPath [
            grim
            libnotify
            pipewire
            wl-clipboard
            wtype
          ]
        } ${lib.optionalString dictation "\\
        --prefix PATH : ${lib.makeBinPath [ whisper-cpp ]} \\
        --set-default ASSISTANT_SPEECH_MODEL ${speech}"}
      makeWrapper $out/bin/.assistant $out/bin/glados \
        --inherit-argv0 \
        --set-default ASSISTANT_ID ${branding.id} \
        --prefix PATH : ${lib.makeBinPath [ xdg-utils ]}
    '';

    passthru.standIn = rustPlatform.buildRustPackage (
      crate
      // {
        pname = "${branding.id}-stand-in";
        buildFeatures = [ "stand-in" ];
        cargoBuildFlags = [ "--bin=stand-in" ];
        # It is tested with the assistant, which runs against it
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
