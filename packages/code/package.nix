# VSCodium with the look of StrixOS inside (patch.mjs) and the extensions beside it, all read only. The colours are not
# in here: extension/theme.js makes them from the tokens of the running theme, into $STRIX_CODE_THEME.
{
  lib,
  vscodium,
  nodejs,
  writeShellApplication,
  vscode-extensions,
  vscode-utils,
  nerd-fonts,
  nixd,
  nixfmt,
  shellcheck,
  shfmt,
  taplo,
  qt6,
  rust-analyzer,
  quickshell,
  writeText,
  strixui,
}:

let
  # Not in nixpkgs, from Open VSX
  openVsx =
    { publisher, name, version, hash }:
    vscode-utils.buildVscodeExtension {
      pname = "${publisher}-${name}";
      inherit version;
      vscodeExtPublisher = publisher;
      vscodeExtName = name;
      vscodeExtUniqueId = "${publisher}.${name}";
      src = builtins.fetchurl {
        name = "${publisher}-${name}-${version}.vsix";
        url = "https://open-vsx.org/api/${publisher}/${name}/${version}/file/${publisher}.${name}-${version}.vsix";
        sha256 = hash;
      };
    };

  extensions = (import ./extensions.nix) { inherit vscode-extensions openVsx; };

  # What the person has not set. The paths of the store are filled in here
  defaults = writeText "defaults.json" (
    builtins.toJSON (
      lib.importJSON ./defaults.json
      // {
        "qt-qml.qmlls.customExePath" = lib.getExe' qt6.qtdeclarative "qmlls";
        "qt-qml.qmlls.additionalImportPaths" = [
          "${qt6.qtdeclarative}/lib/qt-6/qml"
          "${quickshell}/lib/qt-6/qml"
          "${strixui}/design-system/qml"
        ];
      }
    )
  );

  editor = vscodium.overrideAttrs (old: {
    pname = "strix-code-editor";
    nativeBuildInputs = old.nativeBuildInputs ++ [ nodejs ];
    postInstall = (old.postInstall or "") + ''
      app=$out/lib/vscode/resources/app
      chmod -R u+w $app
      node ${./patch.mjs} $app ${./workbench}
      cp -r ${./extension} $app/extensions/strix
      chmod -R u+w $app/extensions/strix
      node $app/extensions/strix/manifest.js ${defaults} $app/extensions/strix
      ${lib.concatMapStrings (e: ''
        ln -s ${e}/share/vscode/extensions/* $app/extensions/
      '') extensions}
    '';
  });
in
writeShellApplication {
  name = "strix-code";
  runtimeInputs = [ ];
  passthru = { inherit editor extensions; };
  text = ''
    # What of the state of the editor changes with the theme
    data=''${STRIX_CODE_DATA:?where the editor keeps its state}
    export STRIX_CODE_THEME=$data/User/globalStorage/strix
    export STRIX_CODE_PICTURES=''${STRIX_CODE_PICTURES:-${strixui}/design-system}
    export STRIX_CODE_SIGNS=${nerd-fonts.jetbrains-mono}/share/fonts/truetype/NerdFonts/JetBrainsMono/JetBrainsMonoNerdFont-Regular.ttf
    ELECTRON_RUN_AS_NODE=1 ${editor}/lib/vscode/codium ${editor}/lib/vscode/resources/app/extensions/strix/start.js "$data" ${./settings.json}
    # Last in the line, so the tools of a project come before these
    export PATH="$PATH:${lib.makeBinPath [ nixd nixfmt shellcheck shfmt taplo rust-analyzer qt6.qtdeclarative ]}"
    export NIXOS_OZONE_WL=1
    exec ${editor}/bin/codium --user-data-dir "$data" "$@"
  '';
}
