# The logo of the distro for every theme variant, in its text colour and its accent, as
# <theme>-<variant><piece>:
#   .png               the owl, for fastfetch where no session draws its own (mark.svg)
#   -mark.svg          the owl in the square of an icon, for modules/desktop/look.nix
#   -mark-mid.svg      with coarser points for 29 to 64 pixels
#   -mark-small.svg    with a tone in place of the points, below that
#   -app….svg          the same three on the plate of an app
# The theme engine draws them (render), rsvg-convert makes the PNG, large enough for a screen at
# 200 %. The shell and the login draw the owl themselves (StrixMark of the design system).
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
    render() { ${lib.getExe engine} render "$@" --themes ${themes}; }
    ${lib.concatMapStrings (v: ''
      look=$out/${v.theme}-${v.variant} selection=${lib.escapeShellArg v.selection}
      for piece in "" -mid -small; do
        render square:mark$piece "$selection" > $look-mark$piece.svg
        render tile:mark$piece "$selection" > $look-app$piece.svg
      done
      # An assignment fails the build if the engine fails
      svg=$(render mark "$selection")
      rsvg-convert -w 640 -o $look.png <<<"$svg"
    '') variants}
    oxipng --quiet $out/*.png
  ''
