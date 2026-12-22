# A Plymouth theme for one theme variant: the mark, the distro name as
# wordmark, the colors from the theme engine. The engine writes the pieces
# (draw plymouth), rsvg-convert draws the wordmark in the serif italic of the
# boot menu and the shell.
{
  lib,
  runCommand,
  cormorant,
  imagemagick,
  librsvg,
  makeFontsConf,
  oxipng,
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
  # The sizes the mark is drawn in, for screens from 600 to 2400 lines (theme.script)
  sizes = lib.genList (i: toString (96 + 32 * i)) 10;
in
runCommand name
  {
    nativeBuildInputs = [
      imagemagick
      librsvg
      oxipng
    ];
    FONTCONFIG_FILE = makeFontsConf { fontDirectories = [ cormorant ]; };
  }
  ''
    dir=$out/share/plymouth/themes/${name}
    ${lib.getExe engine} draw plymouth $dir ${lib.escapeShellArg selection} --themes ${themes} \
      --id ${name} --name ${lib.escapeShellArg branding.name} --script ${./theme.script}
    # Cut to the letters: the script scales the wordmark by its height
    rsvg-convert $dir/wordmark.svg | magick png:- -trim +repage PNG32:$dir/wordmark.png
    rm $dir/wordmark.svg
    for frame in "" -half -closed; do
      # An assignment fails the build if the engine fails
      svg=$(${lib.getExe engine} render mark$frame ${lib.escapeShellArg selection} --themes ${themes})
      for size in ${toString sizes}; do
        rsvg-convert -w $size -h $size -o $dir/mark$frame-$size.png <<<"$svg"
      done
    done
    # The initrd holds the pictures of every theme: smaller without losing a pixel
    oxipng --quiet $dir/*.png
  ''
