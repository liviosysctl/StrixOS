#!/bin/sh
# film.sh OUT: films everything he does and makes pictures of it. Needs python3 with Pillow, and ffmpeg
HERE=$(dirname "$(realpath "$0")"); OUT=${1:?film.sh OUT}
FRAMES="$HERE/film/frames"; mkdir -p "$FRAMES" "$OUT"
"$HERE/../target/release/film" "$FRAMES" \
  searching 8 "" "mood searching" \
  writing 7.2 "mood writing; wait 1" "" \
  working 5.2 "progress 0.55; mood working; wait 2" "" \
  asking 6.5 "" "mood asking" \
  alarm 4.8 "" "mood alarm" \
  lost 9 "" "mood lost" \
  timer 6 "left 0.7; mood timer; wait 9" "" \
  music 6.2 "mood music" "beat" \
  rain 8 "mood rain; wait 3" "" \
  snow 9 "mood snow; wait 9" "" \
  quiet 2.4 "" "mood quiet" \
  cheer 3.4 "" "mood cheer" \
  nod 2 "" "mood nod" \
  shake 2.2 "" "mood shake" \
  poke 1.6 "" "mood poke" \
  dizzy 4 "" "mood dizzy" \
  wake 2.4 "mood asleep; wait 4" "mood rest" \
  twirl 2.6 "" "mood twirl" \
  polish 4.4 "" "mood polish" \
  glance 3.2 "" "mood glance" \
  letter 6 "" "bring letter 3" \
  watch 6 "" "bring watch" \
  parcel 6 "" "bring parcel" \
  cards 6 "" "bring cards" \
  bell 6 "" "bring bell" \
  band 3 "" "band red gold cream" \
  tidy 3.4 "" "mood tidy" \
  attend 2.2 "mood tea; wait 3" "tap 300 140" \
  tea 16.6 "" "mood tea" \
  read 40.6 "" "mood read" \
  doze 14.4 "" "mood doze" \
  moth 14.4 "" "mood moth" \
  rose 14.4 "" "mood rose" \
  chess 20.4 "" "mood chess" \
  juggle 8.4 "" "mood juggle" \
  sneeze 6.4 "" "mood sneeze" \
  stars 14.4 "" "mood stars" || exit 1
python3 "$HERE/make.py" "$FRAMES" "$OUT"
