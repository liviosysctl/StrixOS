# The moon on each of the 30 days from one new moon to the next, as <day>.png (0 new, 15 full), for
# the greeting of the terminal (shell/terminal/hello.zsh). Drawn here: its seas where they are, the
# light from the right while it grows, and what is not lit just to be seen. The ground is clear.
{
  lib,
  runCommand,
  gawk,
  librsvg,
  oxipng,
}:

runCommand "moon"
  {
    nativeBuildInputs = [
      gawk
      librsvg
      oxipng
    ];
    meta.platforms = lib.platforms.linux;
  }
  ''
    mkdir $out
    for day in $(seq 0 29); do
      awk -v day=$day -f ${./moon.awk} >moon.svg
      rsvg-convert -w 260 -o $out/$day.png moon.svg
    done
    oxipng --quiet $out/*.png
  ''
