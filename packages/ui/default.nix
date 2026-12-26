# The design system for the desktop, from the flake input strixui: the QML
# module (import Strix, import Strix.Shell), the pictures of the albums, the tokens
# and the fonts. Only data, nothing is compiled.
#
#   share/<id>-ui/qml       the QML modules, for QML_IMPORT_PATH
#   share/<id>-ui/assets    the wallpapers; Theme.qml finds them as ../../assets
#   share/fonts/truetype    Barlow, Big Shoulders Display, IBM Plex Mono
{
  lib,
  stdenvNoCC,
  woff2,
  src,
}:

let
  branding = import ../../branding.nix;
  ds = "${src}/design-system";
  # The picture of every plate of every album
  pictures = lib.concatMap (album: map (plate: plate.file) album.plates) (
    lib.importJSON "${ds}/albums.json"
  );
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

    # The design system ships WOFF2 for the web; fontconfig gets TrueType
    for font in ${ds}/fonts/*.woff2; do
      cp -f "$font" .
      chmod u+w "$(basename "$font")"
      woff2_decompress "$(basename "$font")"
    done
    install -m 0644 ./*.ttf $out/share/fonts/truetype/
    install -m 0644 ${ds}/fonts/LICENSE-* $out/share/licenses/${branding.id}-ui/
    runHook postInstall
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    # The shaders (the light on a plate, the cut of an engraving) are compiled in the design system
    # and come along as they are, and with the plates what the sky of each needs
    for file in qml/Strix/qmldir qml/Strix/Theme.qml qml/Strix/Shell/qmldir qml/Strix/{engrave,lit}.frag.qsb \
      ${
        lib.escapeShellArgs (map (file: "assets/Wallpapers/${file}") pictures)
      } assets/Skies/index.json; do
      test -s $out/share/${branding.id}-ui/$file || { echo "missing: $file"; exit 1; }
    done
    test "$(ls $out/share/fonts/truetype/*.ttf | wc -l)" -ge 6
  '';

  meta = {
    description = "The design system of ${branding.name}: QML modules, wallpapers and fonts";
    homepage = "https://github.com/liviosysctl/StrixUI";
    license = with lib.licenses; [ ofl ];
    platforms = lib.platforms.linux;
  };
}
