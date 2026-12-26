# The search service, installed as <id>-search (e.g. strix-search), with the system menu
# and the schema of Settings next to it. The crate has a neutral name; only the installed program
# carries the distro's. The unit tests (golden queries, the 5 ms budget) run while building.
{
  lib,
  rustPlatform,
  makeWrapper,
  # The albums of StrixUI (albums.json): each gets its entry among the themes
  albums ? [ ],
}:

let
  branding = import ../../branding.nix;
  cargo = lib.importTOML ./Cargo.toml;

  # An album is found by its name and by what its description tells
  words =
    text:
    lib.filter (
      word:
      lib.stringLength word > 2
      && !(lib.elem word [
        "and"
        "from"
        "into"
        "the"
        "under"
        "with"
      ])
    ) (lib.filter lib.isString (builtins.split "[^a-z]+" (lib.toLower text)));
  mark = "# The other albums come here while the system is built (packages/search)\n";
  written = map (action: action.id) (lib.importTOML ../../shell/menu.toml).action;
  entry = album: ''
    [[action]]
    id = "theme-${album.id}"
    title = ${builtins.toJSON album.name}
    group = "theme"
    symbol = "swatch-book"
    words = ${
      builtins.toJSON (
        lib.unique (
          [
            "album"
            "wallpaper"
          ]
          ++ words album.description
        )
      )
    }
    run = ["qs", "-c", "{id}", "ipc", "call", "theme", "set", "${album.id}"]

  '';
  others = lib.filter (album: !(lib.elem "theme-${album.id}" written)) albums;
  menu = builtins.toFile "menu.toml" (
    lib.replaceStrings [ mark ] [ (lib.concatMapStrings entry others) ] (
      builtins.readFile ../../shell/menu.toml
    )
  );
in
rustPlatform.buildRustPackage {
  pname = "${branding.id}-search";
  inherit (cargo.package) version;

  # The tests read shell/menu.toml, so the source is the repository root
  src = lib.fileset.toSource {
    root = ../..;
    fileset = lib.fileset.unions [
      ./Cargo.toml
      ./Cargo.lock
      ./src
      ./fixtures
      ../../shell
    ];
  };
  buildAndTestSubdir = "packages/search";
  cargoRoot = "packages/search";
  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [ makeWrapper ];

  postInstall = ''
    mkdir -p $out/share/${branding.id}-search
    cp ${menu} $out/share/${branding.id}-search/menu.toml
    cp ${../../shell}/settings.toml $out/share/${branding.id}-search/
    mv $out/bin/search $out/bin/.${branding.id}-search
    makeWrapper $out/bin/.${branding.id}-search $out/bin/${branding.id}-search \
      --set-default SEARCH_ID ${branding.id} \
      --set-default MENU_FILE $out/share/${branding.id}-search/menu.toml \
      --set-default SETTINGS_FILE $out/share/${branding.id}-search/settings.toml
  '';

  meta = {
    description = cargo.package.description;
    mainProgram = "${branding.id}-search";
    platforms = lib.platforms.linux;
  };
}
