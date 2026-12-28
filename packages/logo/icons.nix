# The owl and its signs as icons, in the colours of one theme variant:
#   <id>             the owl, under the name os-release gives (LOGO=)
#   <id>-<sign>      a sign, for each drawing in signs/: `notify-send --icon=<id>-backup`
#   <id>-app         the owl on a small plate, for the apps of the distro
#   <id>-app-<sign>  a sign on that plate
# A drawing has three forms: with points, with coarser points (-mid) for 29 to 64 pixels, and with
# a tone in place of the points (-small) below that. Another drawing in signs/ is all it takes to
# change a sign here; the shell draws them itself (StrixMark of the design system).
{
  lib,
  runCommand,
  librsvg,
}:

{
  # The theme engine, the checked themes folder and the variant
  engine,
  themes,
  selection,
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  # The apps of the distro that have a sign of their own
  apps = [
    "settings"
    "update"
  ];
in
runCommand "${id}-icons" { nativeBuildInputs = [ librsvg ]; } ''
  icons=$out/share/icons/hicolor
  # icon NAME DRAWING AT-32: the drawing as an icon, with the form it has at 32 pixels
  icon() {
    for piece in "" -mid -small; do
      ${lib.getExe engine} render "''${2/@/$piece}" ${lib.escapeShellArg selection} --themes ${themes} > drawing$piece.svg
    done
    install -Dm444 drawing.svg $icons/scalable/apps/$1.svg
    for size in 16:-small 22:-small 24:-small 32:$3 48:-mid 64:-mid 128: 256: 512:; do
      IFS=: read -r size piece <<<"$size"
      mkdir -p $icons/''${size}x$size/apps
      rsvg-convert -w $size -h $size -o $icons/''${size}x$size/apps/$1.png drawing$piece.svg
    done
  }
  icon ${id} square:mark@ -mid
  # On its plate a drawing is a quarter smaller, so it takes the smallest form up to 32 pixels
  icon ${id}-app tile:mark@ -small
  for sign in ${./signs}/*-small.svg; do
    name=$(basename $sign -small.svg)
    icon ${id}-$name ${./signs}/$name@.svg -mid
  done
  for name in ${toString apps}; do
    icon ${id}-app-$name tile:${./signs}/$name@.svg -small
  done
''
