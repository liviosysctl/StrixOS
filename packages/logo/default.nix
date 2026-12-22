# The drawings of the distro for every theme variant, as <theme>-<variant><piece>.png: the light in
# the text colour, the accent in that of the theme, the night in its background. The pieces:
#   (none)                    the mark, one eye asleep and one awake
#   -half, -closed, -awake    its other states: waking, asleep, both eyes open
#   -small, -small-closed     drawn with fewer parts for 40 pixels and below
#   -flight, -flight-none     the owl over the moon for large pictures, and without it for a busy
#                             ground (fastfetch)
#   -word, -side, -stacked    the word, and mark and word side by side or one above the other
#   -brow                     the brow alone, for the lens of the desktop
#   -eye, -eye-off            staying awake, switched on and off, for the line that tells of it
#   -eye-small                the same switched on, as an icon among the line icons of the bar
#   -letter-small             the letter, for what the desktop itself says among the notifications
# As <piece>.svg there are the mark and the letter, with their small forms, for the icons
# (modules/desktop/look.nix).
# The theme engine draws them (render), rsvg-convert makes the PNGs, large enough for a screen at
# 200 %. The shell and the login show them (shell/qml/Drawing.qml).
{
  lib,
  runCommand,
  librsvg,
  oxipng,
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
runCommand "${branding.id}-logos"
  {
    nativeBuildInputs = [
      librsvg
      oxipng
    ];
  }
  ''
    mkdir $out
    ${lib.concatMapStrings (v: ''
      for picture in mark:512 mark-half:512 mark-closed:512 mark-awake:512 mark-small:512 \
        mark-small-closed:512 flight:720 flight-none:720 word:512 side:800 stacked:400 brow:640 \
        eye:96 eye-off:96 eye-small:64 letter-small:64; do
        name=''${picture%:*}
        piece=''${name#mark}
        # An assignment fails the build if the engine fails
        svg=$(${lib.getExe engine} render $name ${lib.escapeShellArg v.selection} --themes ${themes})
        rsvg-convert -w ''${picture#*:} -o "$out/${v.theme}-${v.variant}''${piece:+-''${piece#-}}.png" <<<"$svg"
      done
      for name in mark mark-small letter letter-small; do
        ${lib.getExe engine} render $name ${lib.escapeShellArg v.selection} --themes ${themes} \
          > $out/${v.theme}-${v.variant}-$name.svg
      done
    '') variants}
    oxipng --quiet $out/*.png
  ''
