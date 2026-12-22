# The voices of Aperture (packages/say): `<id>-say [--voice NAME] [--wait SECONDS] TEXT` reads a
# line aloud in the voice of one of the staff. Everything is made on this machine: what is
# written is put into words (words.py: DEG-CI-01, INC-4, 09:02 and 3.1 GiB are no words), read in
# the voice of that character (cast.py), brought to the loudness all of them have and set in a
# little of a hall (sound.py), and pw-play plays it while the rest is still made (player.py), as a
# notification, so the volume of notifications holds it too. Nothing leaves the machine.
#
# The voices. Each is designed after how that character talks in the games, measured there
# (median pitch, how far the melody swings, how much of it sits on semitones, words a second,
# the filter of its loudspeaker), and checked the same way here; the numbers stand at the table
# in cast.py. The readers are free ones of Piper (github.com/rhasspy/piper, voices under MIT): the
# British from VCTK (University of Edinburgh, CC BY 4.0), the American from LibriTTS-R
# (Google, CC BY 4.0). None of them is a recording or a copy of an actor of the games: what
# StrixOS brings has the manner of a character, not its voice.
#
# A voice of your own. A Piper model in ~/.local/share/<id>/voices/NAME.onnx (with NAME.onnx.json
# beside it) speaks for NAME in place of the reader here, as it is: only the room and the level
# are added. That is how GLaDOS gets a voice trained for her (ApertureAssets/import.sh voice).
#
# A voice cast after a reference. With a few seconds of somebody talking in
# ~/.local/share/<id>/voices/NAME/ref.wav, what is said there in ref.txt beside it, and the
# speech model in ~/.local/share/<id>/voices/engine, that model reads the line in that voice
# (voice.py, model.py; ApertureAssets/voices.sh sets both up). It wins over everything else for NAME.
# The reference carries the loudspeaker of the character already; a file `sox` beside it adds
# effects of sox, one line. Where there is no model, or no room for it on the graphics card, the
# readers below speak. Such a voice is as close to its reference as the model gets. The reference
# is yours, stays on your machine and is never part of StrixOS.
#
# The shell starts it for the lines of the stage (shell/qml/ApVoice.qml, STRIX_SAY; say.py says how):
# with --wait the line is made at once but not heard before that many seconds are over (the gong
# rings meanwhile), and when it begins the program prints `speaking SECONDS`, how long the line
# takes, so the shell can write it at the pace it is spoken. `<id>-say --warm` starts the speech
# model when a line is near, `<id>-say --cool` ends it when a game begins; by itself it ends a
# minute and a half after the last line, and holds nothing from then on.
{
  lib,
  stdenvNoCC,
  fetchurl,
  linkFarm,
  makeWrapper,
  piper-tts,
  python3,
  rubberband,
  sox,
  pipewire,
}:

let
  branding = import ../../branding.nix;
  base = "https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en";
  # Piper looks for the description of a voice beside it, under the same name
  readers =
    name: path: model: description:
    linkFarm "${branding.id}-readers-${name}" [
      {
        name = "voice.onnx";
        path = fetchurl {
          url = "${base}/${path}.onnx";
          hash = model;
        };
      }
      {
        name = "voice.onnx.json";
        path = fetchurl {
          url = "${base}/${path}.onnx.json";
          hash = description;
        };
      }
    ];
  british =
    readers "british" "en_GB/vctk/medium/en_GB-vctk-medium"
      "sha256-Tp/IWrkAk4Uxn8a65/VVd/ii1+53/ZFZpVAOtlMfQeY="
      "sha256-f4XmOR7Q9/RuSr0ZNFkpoWvpMaDJlFCG+WaS3OIIf6g=";
  american =
    readers "american" "en_US/libritts_r/medium/en_US-libritts_r-medium"
      "sha256-ELuF4HHWFvz0Bx82nxeZ0EkUkqs8XVUuwZ+1SPrBMZU="
      "sha256-tHHcYNLYM16BnDk9GW1vv3koF/QAUSV7Jph4UFvJr7M=";
  # Without what Piper needs to train a voice, to serve it over a network and to read Japanese, which
  # is two thirds of its four and a half gigabytes
  piper = piper-tts.override {
    withAlignment = false;
    withHTTP = false;
    withJapanese = false;
    withTrain = false;
  };
  python = python3.withPackages (ps: [
    ps.numpy
    (ps.toPythonModule piper)
  ]);
  cast = linkFarm "${branding.id}-readers" { inherit british american; };
in
stdenvNoCC.mkDerivation {
  name = "${branding.id}-say";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (file: file.hasExt "py" || file.hasExt "tsv") ./.;
  };
  nativeBuildInputs = [
    makeWrapper
    python
    rubberband
    sox
  ];
  env = {
    STRIX_ID = branding.id;
    SAY_READERS = cast;
  };

  # What a little of a hall answers to a single click of half the height, all of it that can be heard
  # (sound.py)
  buildPhase = ''
    runHook preBuild
    for rate in 22050 24000; do
      python3 -c 'import struct, sys; sys.stdout.buffer.write(struct.pack("<f", 0.5) + bytes(4 * int(sys.argv[1])))' $rate |
        sox -t f32 -r $rate -c 1 - -t f32 room-$rate.f32 reverb 20 60 35 trim 0 0.21
    done
    runHook postBuild
  '';

  # Lines as they are written and as they are to be said (tests/say.tsv), and what happens when
  # something is missing or is broken off
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    python3 -Es words.py --check tests/say.tsv
    python3 -Es -W ignore::ResourceWarning -m unittest discover -s tests
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    lib=$out/share/${branding.id}-say
    mkdir -p $lib
    cp *.py room-*.f32 $lib
    python3 -m compileall -q --invalidation-mode unchecked-hash $lib
    makeWrapper ${python}/bin/python3 $out/bin/${branding.id}-say \
      --add-flags "-Es $lib/say.py" \
      --set STRIX_ID ${branding.id} \
      --set SAY_READERS ${cast} \
      --prefix PATH : ${
        lib.makeBinPath [
          pipewire
          rubberband
          sox
        ]
      }
    runHook postInstall
  '';

  # Every reader reads
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR
    for voice in glados wheatley space adventure curiosity turrets anger morality anxiety; do
      $out/bin/${branding.id}-say --voice $voice -- "DEG-CI-01 is down since 09:02. Fix it!" $voice.wav
      python3 -Es tests/heard.py $voice.wav
    done
    runHook postInstallCheck
  '';

  meta.mainProgram = "${branding.id}-say";
}
