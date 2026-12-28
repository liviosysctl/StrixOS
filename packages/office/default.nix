# ONLYOFFICE Desktop Editors with the typefaces its files are written in. The program runs in a
# folder tree of its own and does not see the fonts of the system: what it lacks it replaces, and
# the lines of a paper break elsewhere than in the window of Strix. Beside what nixpkgs gives it:
#
#   Liberation   for Arial, Times and Courier, and the letters of Strix
#   Noto Serif   the reports of Strix, as four fixed cuts: that of nixpkgs is one file for every
#                weight, and ONLYOFFICE finds no bold in it
#   Barlow, Big Shoulders Display, IBM Plex Mono   the design system (`fonts`: its folder of WOFF2)
#
# The title bar it draws itself comes with a wide empty edge for its shadow, a hole in a tile. It
# starts without: a file in /etc/xdg cannot say so, the program writes its own choice over it.
{
  lib,
  runCommand,
  onlyoffice-desktopeditors,
  liberation_ttf,
  makeWrapper,
  noto-fonts,
  python3Packages,
  woff2,
  fonts,
}:

let
  branding = import ../../branding.nix;
  typefaces =
    runCommand "${branding.id}-office-fonts"
      {
        nativeBuildInputs = [
          python3Packages.fonttools
          woff2
        ];
      }
      ''
        fonts=$out/share/fonts/truetype
        mkdir -p $fonts
        for font in ${fonts}/*.woff2; do
          cp "$font" .
          woff2_decompress "$(basename "$font")"
        done
        mv ./*.ttf $fonts/
        serif() {
          fonttools varLib.instancer ${noto-fonts}/share/fonts/noto/$1.ttf wght=$2 wdth=100 \
            --static --update-name-table -o $fonts/$3.ttf
        }
        serif NotoSerif 400 NotoSerif-Regular
        serif NotoSerif 700 NotoSerif-Bold
        serif NotoSerif-Italic 400 NotoSerif-Italic
        serif NotoSerif-Italic 700 NotoSerif-BoldItalic
      '';
in
(onlyoffice-desktopeditors.override {
  extraFontPackages = [
    liberation_ttf
    typefaces
  ];
}).overrideAttrs
  (old: {
    nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ makeWrapper ];
    buildCommand = old.buildCommand + ''
      program=$(readlink $out/bin/onlyoffice-desktopeditors)
      rm $out/bin/onlyoffice-desktopeditors
      makeWrapper $program $out/bin/onlyoffice-desktopeditors --add-flags --system-title-bar
    '';
    passthru = (old.passthru or { }) // {
      inherit typefaces;
    };
    meta = old.meta // {
      license = lib.toList old.meta.license ++ [ lib.licenses.ofl ];
    };
  })
