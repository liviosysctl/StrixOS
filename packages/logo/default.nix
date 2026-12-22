# The mark of the distro for every theme variant, as <theme>-<variant>.png: the light in the text
# colour, the ring of the waking eye in the accent, the night in the background. Beside it
# -half.png and -closed.png, the frames in which that eye blinks, and -small.png and
# -small-closed.png, drawn with fewer parts for 40 pixels and below. -flight.png is the owl of the
# mark over the full moon, wider than tall, for places a large picture carries.
# The theme engine draws it (render mark), rsvg-convert makes the PNGs.
# The lock screen and the login (shell/qml/Owl.qml) blink with the mark, fastfetch shows the owl in
# flight (modules/apps/fastfetch.nix).
{
  lib,
  runCommand,
  librsvg,
}:

{
  # The theme engine, the checked themes folder and its variants (lib/themes.nix)
  engine,
  themes,
  variants,
}:

let
  branding = import ../../branding.nix;
in
runCommand "${branding.id}-logos" { nativeBuildInputs = [ librsvg ]; } ''
  mkdir $out
  ${lib.concatMapStrings (v: ''
    for form in "" -half -closed -small -small-closed; do
      # An assignment fails the build if the engine fails
      svg=$(${lib.getExe engine} render mark$form ${lib.escapeShellArg v.selection} --themes ${themes})
      rsvg-convert -w 512 -h 512 -o "$out/${v.theme}-${v.variant}$form.png" <<<"$svg"
    done
    svg=$(${lib.getExe engine} render mark-flight ${lib.escapeShellArg v.selection} --themes ${themes})
    rsvg-convert -w 720 -o "$out/${v.theme}-${v.variant}-flight.png" <<<"$svg"
  '') variants}
''
