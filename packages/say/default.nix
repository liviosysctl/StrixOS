# The voices of Aperture (packages/say): `<id>-say [--voice NAME] [--wait SECONDS] TEXT` reads a
# line aloud in the voice of one of the staff. Everything is made on this machine: what is
# written is put into words (words.py: DEG-CI-01, INC-4, 09:02 and 3.1 GiB are no words), Piper
# reads it, the melody of the reader is reshaped (melody.py and rubberband), the loudspeaker of
# that character colours it (sox), and pw-play plays it as a notification, so the volume of
# notifications holds it too. Nothing leaves the machine.
#
# The voices. Each is designed after how that character talks in the games, measured there
# (median pitch, how far the melody swings, how much of it sits on semitones, words a second,
# the filter of its loudspeaker), and checked the same way here; the numbers stand at the table
# below. The readers are free ones of Piper (github.com/rhasspy/piper, voices under MIT): the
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
# (voice.py; ApertureAssets/voices.sh sets both up). It wins over everything else for NAME. The
# reference carries the loudspeaker of the character already; a file `sox` beside it adds
# effects of sox, one line. While the model is not running, or where there is none, the readers
# below speak. `<id>-say --warm` starts the model ahead of the first line. Such a voice is as
# close to its reference as the model gets. The reference is yours, stays on your machine and
# is never part of StrixOS.
#
# The shell starts it for the lines of the stage (shell/qml/ApVoice.qml, STRIX_SAY): with --wait
# the line is made at once but not heard before that many seconds are over (the gong rings
# meanwhile), and when it begins the program prints `speaking SECONDS`, how long the line
# takes, so the shell can write it at the pace it is spoken.
{
  writeShellApplication,
  fetchurl,
  linkFarm,
  piper-tts,
  python3,
  rubberband,
  sox,
  pipewire,
  coreutils,
  gawk,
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
  python = "${python3.withPackages (ps: [ ps.numpy ])}/bin/python3 -I";
  melody = "${python} ${./melody.py}";
  words = "${python} ${./words.py}";
  caster = "STRIX_ID=${branding.id} ${python} ${./voice.py}";
in
writeShellApplication {
  name = "${branding.id}-say";
  # The examples of words.py hold
  derivationArgs.postCheck = "${words} --check";
  runtimeInputs = [
    piper-tts
    rubberband
    sox
    pipewire
    coreutils
    gawk
  ];
  text = ''
    voice=glados
    wait=0
    while [ $# -gt 0 ]; do
      case $1 in
        --voice) voice=''${2:-glados}; shift 2 ;;
        --wait) wait=''${2:-0}; shift 2 ;;
        --warm) ${caster} warm || true; exit 0 ;;
        --) shift; break ;;
        *) break ;;
      esac
    done
    [ $# -ge 1 ] || { echo "usage: ${branding.id}-say [--voice NAME] [--wait SECONDS] TEXT [OUT.wav]" >&2; exit 64; }
    began=$(date +%s.%N)
    dir=$(mktemp -d "''${XDG_RUNTIME_DIR:-/tmp}/say.XXXXXX")
    trap 'rm -rf "$dir"' EXIT
    # Names of machines, keys, times and sizes in words, the same in every voice
    said=$(${words} "$1")

    # The robots do not talk: GLaDOS reports what they did. A name is a word, never a path.
    case $voice in
      atlas | pbody | "" | *[!a-z0-9-]*) voice=glados ;;
    esac

    # model, speaker: who reads. length: how slowly (1 is the reader's own pace). pause: the
    # silence between two sentences. shift: semitones up or down; formant 1 keeps the size of
    # the head. widen: how far the melody swings. snap: how firmly the pitch sits on semitones.
    # waver: how much it trembles. colour: what the loudspeaker of the character does (sox).
    model=; speaker=0; length=1; pause=0.25; shift=0; formant=1; widen=1; snap=0; waver=0
    colour=()
    # The cores of Portal 2 share one loudspeaker: thin below, a peak around 2.8 kHz, a deep
    # notch at 3.8 kHz and a second one near 8.5 kHz
    core=(highpass 220 equalizer 2800 0.9q 5 equalizer 3800 5q -14 equalizer 8500 4q -10)
    own="''${XDG_DATA_HOME:-$HOME/.local/share}/${branding.id}/voices/$voice.onnx"
    cast="''${XDG_DATA_HOME:-$HOME/.local/share}/${branding.id}/voices/$voice"
    casted=0
    if [ -f "$cast/ref.wav" ] && [ -f "$cast/ref.txt" ] && ${caster} ask "$cast" "$said" "$dir/read.wav" && [ -s "$dir/read.wav" ]; then
      # The model read it in the voice of the reference
      casted=1
      [ -f "$cast/sox" ] && read -r -a colour < "$cast/sox"
    elif [ -f "$own" ] && [ -f "$own.json" ]; then
      model=$own
      pause=0.3
    else
      # game: what was measured in the games. here: what this voice measures (three lines each).
      case $voice in
        # game 182 Hz, swings 18.8 semitones, 3.0 words/s, no filter, the brightest of all.
        # here 160 Hz, 10 to 13 semitones, 3.0 words/s. A Londoner; no free reader is from Bristol.
        wheatley) model=${british}; speaker=81; length=0.85; pause=0.15; shift=5; widen=2.1; colour=(highpass 140 treble 3 3500) ;;
        # game 124 Hz reaching 383 Hz, swings 25 semitones, bursts of two words, a fifth is pause.
        # here 171 Hz, 15 semitones, 2.9 words/s
        space) model=${american}; speaker=203; length=0.95; pause=0.3; shift=2; widen=1.8; colour=("''${core[@]}") ;;
        # game 176 Hz, swings 24 semitones, 3.1 words/s, the most melodic. here 157 Hz, 14 semitones
        adventure) model=${american}; speaker=204; length=1.1; pause=0.25; shift=2; widen=1.6; colour=("''${core[@]}") ;;
        # game 328 Hz, 63 % on semitones, four words a question, dull above 2 kHz.
        # here 337 Hz, 45 % on semitones
        curiosity) model=${american}; speaker=351; length=1.3; pause=0.1; shift=4; widen=1.5; snap=1; colour=(highpass 250 lowpass 3600) ;;
        # game 311 Hz, 59 % on semitones, 2.4 words/s, two or three words, a small loudspeaker.
        # here 309 Hz, 54 % on semitones, 2.9 words/s
        turrets) model=${american}; speaker=396; length=1.4; pause=0.3; shift=5; widen=1.1; snap=0.9; colour=(highpass 300 lowpass 3400) ;;
        # game: the Anger sphere only growls. here a low voice with more below and a rough edge: 97 Hz.
        # Its head keeps its size and the roughness stays mild: with the head made larger a
        # recogniser took "fix it" for "exit" and "failed" for "field" in half of the lines
        anger) model=${american}; speaker=248; length=1.05; pause=0.3; shift=-3; widen=1.5; colour=(bass 3 160 overdrive 5 20 highpass 90 lowpass 7000) ;;
        # game: the Morality core never speaks. here a part of GLaDOS as the others of Portal 1:
        # a steady voice, half on semitones, slow: 198 Hz, 3.1 words/s
        morality) model=${british}; speaker=90; length=1.35; pause=0.35; widen=0.75; snap=0.6; colour=(highpass 180 lowpass 5200) ;;
        # not in the games. A hurried voice that trembles: 150 Hz, 4.5 words/s
        anxiety) model=${american}; speaker=350; length=1.12; pause=0.12; shift=2; widen=1.4; waver=0.35; colour=(highpass 200 treble 2 3000) ;;
        # game 157 Hz, swings 9.5 semitones, 59 % on semitones, 2.6 words/s, dark.
        # here, until a voice of her own is imported: 171 Hz, 42 % on semitones
        *) model=${american}; speaker=20; length=1.25; pause=0.3; shift=-5; widen=0.9; snap=0.9; colour=(highpass 120 lowpass 5000) ;;
      esac
    fi

    if [ "$casted" = 1 ]; then
      :
    elif [ "$model" = "$own" ]; then
      piper -m "$model" --sentence-silence "$pause" -f "$dir/read.wav" -- "$said" >/dev/null 2>&1
    else
      piper -m "$model/voice.onnx" -s "$speaker" --length-scale "$length" --sentence-silence "$pause" -f "$dir/read.wav" -- "$said" >/dev/null 2>&1
    fi
    line=$dir/read.wav
    keep=()
    [ "$formant" = 1 ] && keep=(--formant)
    if [ "$widen" != 1 ] || [ "$snap" != 0 ] || [ "$waver" != 0 ]; then
      ${melody} "$line" --shift "$shift" --widen "$widen" --snap "$snap" --waver "$waver" > "$dir/melody"
      # A line without a voice in it has no melody to change
      if [ -s "$dir/melody" ]; then
        rubberband -q --fine "''${keep[@]}" --pitch "$shift" --pitchmap "$dir/melody" "$line" "$dir/tuned.wav" >/dev/null 2>&1
      else
        rubberband -q --fine "''${keep[@]}" --pitch "$shift" "$line" "$dir/tuned.wav" >/dev/null 2>&1
      fi
      line=$dir/tuned.wav
    elif [ "$shift" != 0 ]; then
      rubberband -q --fine "''${keep[@]}" --pitch "$shift" "$line" "$dir/tuned.wav" >/dev/null 2>&1
      line=$dir/tuned.wav
    fi
    # The loudspeaker of the character, then a little of a hall: an announcement, not a voice
    # in the room
    sox "$line" "$dir/hall.wav" gain -6 "''${colour[@]}" reverb 20 60 35 2>/dev/null
    # Every voice as loud as the others
    level=$(sox "$dir/hall.wav" -n stats 2>&1 | awk '/RMS lev dB/ { print $4 }')
    sox "$dir/hall.wav" -b 16 "$dir/out.wav" gain -l "$(awk -v l="$level" 'BEGIN { print -20 - l }')" 2>/dev/null
    # With a second argument the line is kept as a file and not played
    if [ $# -ge 2 ]; then
      cp "$dir/out.wav" "$2"
      exit 0
    fi
    # Not before the gong is over
    sleep "$(awk -v b="$began" -v n="$(date +%s.%N)" -v w="$wait" 'BEGIN { d = w - (n - b); print (d > 0 ? d : 0) }')"
    echo "speaking $(soxi -D "$dir/out.wav")"
    pw-play --media-role=Notification --volume=0.9 "$dir/out.wav"
  '';
}
