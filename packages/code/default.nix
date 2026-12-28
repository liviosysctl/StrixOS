# <id>-code: VSCodium with the look of the distro inside (patch.mjs) and the extensions beside it, all read only.
# The colours are not in here: extension/theme.js makes them from the tokens of the running theme, before the window
# opens and at every change of the plate, into the folder of the person ($STRIX_CODE_THEME).
#
#   <id>-code [--wait] [--goto FILE:LINE] [PATH...]   as `code` of VS Code; a second call goes to the open window
#
# What it keeps lies where the person's things lie: settings and state in ~/.config/<id>-code, extensions that were
# added by hand in ~/.local/share/<id>-code.
{
  lib,
  vscodium,
  nodejs,
  symlinkJoin,
  writeShellApplication,
  writeShellScript,
  writeText,
  runCommand,
  makeDesktopItem,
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
  # The design system (packages/ui) and the albums it lists, with the place of the light in every picture
  ui,
  albums ? [ ],
  # More defaults, from the machine it is installed on: where its configuration lies, the functions of its compositor
  settings ? { },
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  name = "${branding.name} Code";
  command = "${id}-code";
  share = "${ui}/share/${id}-ui";

  # Not in nixpkgs, from Open VSX
  openVsx =
    {
      publisher,
      name,
      version,
      hash,
    }:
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

  extensions = import ./extensions.nix { inherit vscode-extensions openVsx; };

  # It looks for its settings beside the file, then in the folders of the system
  qmlls = writeShellScript "qmlls" ''
    export XDG_CONFIG_DIRS=${
      runCommand "qmllint-settings" { } "install -Dm444 ${./qmllint.ini} $out/qmllint.ini"
    }''${XDG_CONFIG_DIRS:+:$XDG_CONFIG_DIRS}
    exec ${lib.getExe' qt6.qtdeclarative "qmlls"} "$@"
  '';

  # Nix files are saved while they are written. One that cannot be read yet comes back as it is: the error stands beside
  # its line already, and a message at every save helps nobody
  formatNix = writeShellScript "format-nix" ''
    text=$(cat; printf x)
    if done=$(printf %s "''${text%x}" | nixfmt 2>/dev/null && printf x); then text=$done; fi
    printf %s "''${text%x}"
  '';

  # What the person has not set. The paths of the store are filled in here
  defaults = writeText "defaults.json" (
    builtins.toJSON (
      lib.recursiveUpdate (
        lib.importJSON ./defaults.json
        // {
          "nix.serverSettings".nixd.formatting.command = [ formatNix ];
          "qt-qml.qmlls.customExePath" = qmlls;
          "qt-qml.qmlls.additionalImportPaths" = [
            "${qt6.qtdeclarative}/lib/qt-6/qml"
            "${quickshell}/lib/qt-6/qml"
            "${share}/qml"
          ];
        }
      ) settings
    )
  );

  # The wrapper of nixpkgs adds these for Wayland. Electron takes Wayland by itself now, and the command does not know
  # them: it printed a warning for each at every call, so at every commit that is written in the editor
  waylandFlags = ''--add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true --wayland-text-input-version=3}}"'';

  editor = vscodium.overrideAttrs (old: {
    pname = "${command}-editor";
    nativeBuildInputs = old.nativeBuildInputs ++ [ nodejs ];
    preFixup =
      lib.throwIfNot (lib.hasInfix waylandFlags old.preFixup)
        "packages/code: the wrapper of vscodium adds other flags for Wayland now, look at it anew"
        (lib.replaceStrings [ waylandFlags ] [ "" ] old.preFixup);
    postInstall = (old.postInstall or "") + ''
      app=$out/lib/vscode/resources/app
      chmod -R u+w $app
      node ${./patch.mjs} $app ${./workbench} ${lib.escapeShellArg name} ${command}
      cp -r ${./extension} $app/extensions/strix
      chmod -R u+w $app/extensions/strix
      node $app/extensions/strix/manifest.js ${defaults} $app/extensions/strix
      ${lib.concatMapStrings (e: ''
        ln -s ${e}/share/vscode/extensions/* $app/extensions/
      '') extensions}
    '';
  });

  start = writeShellApplication {
    name = command;
    text = ''
      data=''${XDG_CONFIG_HOME:-$HOME/.config}/${command}
      # What else would go to ~/.vscode-oss: extensions added by hand, argv.json
      shared=''${XDG_DATA_HOME:-$HOME/.local/share}/${command}
      mkdir -p "$data" "$shared/extensions"
      export VSCODE_CLI_DATA_DIR=$shared/cli

      # Where the theme session and the theme of the machine lie, below the runtime folder and /run
      export STRIX_CODE_SESSION=${id}/theme
      export STRIX_CODE_THEME=$data/User/globalStorage/strix
      export STRIX_CODE_ALBUMS=${writeText "albums.json" (builtins.toJSON albums)}
      export STRIX_CODE_PICTURES=${share}/assets/Wallpapers
      export STRIX_CODE_SIGNS=${nerd-fonts.jetbrains-mono}/share/fonts/truetype/NerdFonts/JetBrainsMono/JetBrainsMonoNerdFont-Regular.ttf
      # Without its colours it opens all the same
      ELECTRON_RUN_AS_NODE=1 ${editor}/lib/vscode/codium ${editor}/lib/vscode/resources/app/extensions/strix/start.js "$data" ${./settings.json} "$shared" ${./argv.json} || true

      # Last in the line, so the tools of a project come before these
      export PATH="$PATH:${
        lib.makeBinPath [
          nixd
          nixfmt
          shellcheck
          shfmt
          taplo
          rust-analyzer
          qt6.qtdeclarative
        ]
      }"
      exec ${editor}/bin/codium --user-data-dir "$data" --extensions-dir "$shared/extensions" --shared-data-dir "$shared/shared" "$@"
    '';
  };

  # Text and code, by the names of shared-mime-info
  mimeTypes = import ./mime-types.nix;

  entry = makeDesktopItem {
    name = command;
    desktopName = name;
    genericName = "Editor";
    comment = "Write code and text";
    exec = "${command} %F";
    icon = "${id}-app";
    startupWMClass = command;
    startupNotify = true;
    categories = [
      "Development"
      "IDE"
      "TextEditor"
      "Utility"
    ];
    keywords = [
      "code"
      "editor"
      "ide"
      "text"
      "vscode"
    ];
    # A folder too, so it stands among what else can open one
    mimeTypes = mimeTypes ++ [ "inode/directory" ];
    actions.new-window = {
      name = "New window";
      exec = "${command} --new-window";
    };
  };

  # An extension that signs in is called back from the browser with such an address
  callback = makeDesktopItem {
    name = "${command}-url";
    desktopName = name;
    exec = "${command} --open-url %U";
    icon = "${id}-app";
    noDisplay = true;
    mimeTypes = [ "x-scheme-handler/vscodium" ];
  };
in
symlinkJoin {
  inherit (vscodium) version;
  pname = command;
  paths = [
    start
    entry
    callback
  ];
  passthru = { inherit editor extensions mimeTypes; };
  meta = {
    description = "The editor of ${branding.name}: VSCodium in the look of the desktop";
    mainProgram = command;
    platforms = [ "x86_64-linux" ];
  };
}
