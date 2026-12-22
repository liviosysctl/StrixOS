# A Plymouth theme for one theme variant: the mark, the word, and the owl in
# flight for shutting down. The theme engine writes the script with the colors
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
  # The sizes the mark is drawn in, for screens from 600 to 2400 lines (theme.script), and in
  # tenths of them how wide the word and the owl in flight stand beside it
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
    for picture in mark:10 mark-half:10 mark-closed:10 word:18 flight-half:18; do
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
