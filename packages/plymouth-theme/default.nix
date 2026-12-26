# A Plymouth theme for one theme variant: the owl and the word. The owl turned
# is its other half, for the line that shows how far the start is; half awake and
# asleep it is there for shutting down. The theme engine writes the script with the colors
# (draw plymouth) and draws the pictures (render), rsvg-convert makes them PNGs.
{
  lib,
  runCommand,
  librsvg,
  oxipng,
  pngquant,
}:

{
  # Name of the Plymouth theme, e.g. strix-chamber-dark
  name,
  # <theme>:<variant>
  selection,
  # The theme engine and the checked themes folder (lib/themes.nix)
  engine,
  themes,
}:

let
  branding = import ../../branding.nix;
  # The sizes for screens from 600 to 2400 lines (theme.script), and in tenths of them how wide the
  # owl and the word are. The width of the owl is even: its two halves meet between two pixels
  sizes = lib.genList (i: toString (96 + 32 * i)) 10;
in
runCommand name
  {
    nativeBuildInputs = [
      librsvg
      oxipng
      pngquant
    ];
  }
  ''
    dir=$out/share/plymouth/themes/${name}
    ${lib.getExe engine} draw plymouth $dir ${lib.escapeShellArg selection} --themes ${themes} \
      --id ${name} --name ${lib.escapeShellArg branding.name} --script ${./theme.script}
    for picture in mark:15 mark-turned:15 mark-half:15 mark-closed:15 word:10; do
      name=''${picture%:*}
      # An assignment fails the build if the engine fails
      svg=$(${lib.getExe engine} render $name ${lib.escapeShellArg selection} --themes ${themes})
      for size in ${toString sizes}; do
        rsvg-convert -w $((size * ''${picture#*:} / 10)) -o $dir/$name-$size.png <<<"$svg"
      done
    done
    # The initrd holds the pictures of every theme. They have three colors and their edges: 256
    # shades hold them without a visible loss, at half the size
    pngquant --speed 1 --strip --ext .png --force 256 $dir/*-*.png
    oxipng --quiet $dir/*.png
  ''
