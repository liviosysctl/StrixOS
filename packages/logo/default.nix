# The owl of the distro as a picture for every theme variant, in its text colour and its accent, as
# <theme>-<variant>.png: for fastfetch where no session draws its own (mark.svg). The theme engine
# draws it (render), rsvg-convert makes the PNG, large enough for a screen at 200 %. The shell and
# the login draw the owl themselves (StrixMark of the design system); icons are in icons.nix.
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
      # An assignment fails the build if the engine fails
      svg=$(${lib.getExe engine} render mark ${lib.escapeShellArg v.selection} --themes ${themes})
      rsvg-convert -w 640 -o $out/${v.theme}-${v.variant}.png <<<"$svg"
    '') variants}
    oxipng --quiet $out/*.png
  ''
