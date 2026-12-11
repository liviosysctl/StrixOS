# The design systems for the desktop. From the flake input strixui: the QML
# module (import Strix, import Strix.Shell), the wallpapers of the gods and the frames of the owls,
# the tokens and the fonts. From the flake input strix-aperture: the QML module
# of Desktop 0, the desktop of the assistant (import Aperture), and its
# typeface. Only data, nothing is compiled.
#
#   share/<id>-ui/qml       the QML modules, for QML_IMPORT_PATH
#   share/<id>-ui/assets    the wallpapers; Theme.qml finds them as ../../assets
#   share/fonts/truetype    Hanken Grotesk, Cormorant Garamond, IBM Plex Mono, Archivo
{
  lib,
  stdenvNoCC,
  woff2,
  src,
  aperture,
}:

let
  branding = import ../../branding.nix;
  ds = "${src}/design-system";
  ap = "${aperture}/design-system";
in
stdenvNoCC.mkDerivation {
  pname = "${branding.id}-ui";
  version = "0-unstable-${src.lastModifiedDate or "0"}";
  inherit src;

  nativeBuildInputs = [ woff2 ];
  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    share=$out/share/${branding.id}-ui
    mkdir -p $share $out/share/fonts/truetype $out/share/licenses/${branding.id}-ui
    cp -r ${ds}/qml ${ds}/assets ${ds}/themes ${ds}/tokens.json $share/
    chmod u+w $share/qml
    cp -r ${ap}/qml/Aperture $share/qml/

    # The design systems ship WOFF2 for the web; fontconfig gets TrueType. Both bring IBM Plex
    # Mono: the one of StrixUI is taken.
    for font in ${ap}/fonts/*.woff2 ${ds}/fonts/*.woff2; do
      cp -f "$font" .
      chmod u+w "$(basename "$font")"
      woff2_decompress "$(basename "$font")"
    done
    install -m 0644 ./*.ttf $out/share/fonts/truetype/
    install -m 0644 ${ap}/fonts/LICENSE-Archivo.txt ${ds}/fonts/LICENSE-* $out/share/licenses/${branding.id}-ui/
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    # The shaders of the motion (the cut of an engraving, the dots) are compiled in the design
    # systems and come along as they are
    for file in qml/Strix/qmldir qml/Strix/Theme.qml qml/Strix/Shell/qmldir qml/Strix/engrave.frag.qsb qml/Aperture/qmldir qml/Aperture/Ap.qml qml/Aperture/dots.frag.qsb assets/Wallpapers/saturnus.jpg; do
      test -s $out/share/${branding.id}-ui/$file || { echo "missing: $file"; exit 1; }
    done
    test "$(ls $out/share/fonts/truetype/*.ttf | wc -l)" -ge 6
    test -s $out/share/fonts/truetype/Archivo-Variable.ttf
  '';

  meta = {
    description = "The design systems of ${branding.name}: QML modules, wallpapers and fonts";
    homepage = "https://github.com/liviosysctl/StrixUI";
    license = with lib.licenses; [ ofl ];
    platforms = lib.platforms.linux;
  };
}
