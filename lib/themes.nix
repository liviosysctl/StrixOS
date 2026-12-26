# Themes at build time: the theme engine, the checked themes folder, every
# variant and what is built from them (Plymouth and GRUB themes, the mark).
# Used by modules/desktop/theme.nix and by the flake (checks).
{
  pkgs,
  # The folder with the themes of the distribution, one folder per theme
  # (design-system/themes of StrixUI)
  builtin,
  # More theme folders, by id, next to the built-in ones
  extraThemes ? { },
  # The theme a new installation starts with, <theme> or <theme>:<variant>
  default ? import ../themes/default.nix,
  # StrixUI itself, at build time only: fonts, the albums and their pictures
  strixui,
}:

let
  inherit (pkgs) lib;
  branding = import ../branding.nix;

  engine = pkgs.callPackage ../packages/theme-engine { };
  exe = lib.getExe engine;

  # Every folder in the built-in folder is a theme, the folder name is its id
  builtinThemes = lib.mapAttrs (themeId: _: "${builtin}/${themeId}") (
    lib.filterAttrs (_: type: type == "directory") (builtins.readDir builtin)
  );
  taken = builtins.attrNames (builtins.intersectAttrs builtinThemes extraThemes);
  sources =
    if taken == [ ] then
      builtinThemes // extraThemes
    else
      throw "extra themes may not use the id of a built-in theme: ${lib.concatStringsSep ", " taken}";

  # Read while evaluating, for the names of themes and variants only.
  # The engine checks everything else while building `dir`.
  data = lib.mapAttrs (_: path: lib.importTOML (path + "/theme.toml")) sources;

  # "<theme>" or "<theme>:<variant>" with the default variant filled in.
  # Returns { error = null; theme; variant; warning; } or { error = "..."; }. A theme that is not
  # there (an album that was retired, a repository that was disconnected) never stops a build: it
  # means the first album, light or dark as it was written, and `warning` says so.
  resolve =
    text:
    let
      parts = lib.splitString ":" text;
      theme = builtins.head parts;
      wanted = if builtins.length parts == 2 then builtins.elemAt parts 1 else null;
      known = lib.concatStringsSep ", " (builtins.attrNames data);
      own = data.${base}.variants;
    in
    if builtins.match "[a-z][a-z0-9-]*(:[a-z][a-z0-9-]*)?" text == null then
      { error = "\"${text}\" is not a theme, write it as <theme> or <theme>:<variant>"; }
    else if !(data ? ${theme}) then
      rec {
        error = null;
        theme = base;
        variant = if wanted != null && own ? ${wanted} then wanted else data.${base}.default-variant;
        warning = "there is no theme \"${builtins.head parts}\" (any more), ${theme}:${variant} is used instead (known: ${known})";
      }
    else
      let
        variant = if wanted != null then wanted else data.${theme}.default-variant;
        variants = lib.concatStringsSep ", " (builtins.attrNames data.${theme}.variants);
      in
      if !(data.${theme}.variants ? ${variant}) then
        { error = "the theme \"${theme}\" has no variant \"${variant}\" (it has: ${variants})"; }
      else
        {
          error = null;
          warning = null;
          inherit theme variant;
        };
  # The default as the engine takes it; a wrong one as it was written, so its check says why
  selection =
    let
      it = resolve default;
    in
    if it.error == null then "${it.theme}:${it.variant}" else default;

  # The picture of an album where only one can stand (boot menu, a theme without its own): its
  # first plate, for the light variant the light one where there is one. Null for other themes.
  albums = lib.importJSON "${strixui}/design-system/albums.json";
  picture =
    theme: variant:
    let
      album = lib.findFirst (a: a.id == theme) null albums;
      plate = builtins.head album.plates;
      file =
        if variant == "light" && plate.light or false then
          "${lib.removeSuffix ".jpg" plate.file}-light.jpg"
        else
          plate.file;
    in
    if album == null then null else "${strixui}/design-system/assets/Wallpapers/${file}";

  # The engine names Plymouth themes the same way, from PLYMOUTH_PREFIX
  plymouthPrefix = "${branding.id}-";
  plymouthName = theme: variant: "${plymouthPrefix}${theme}-${variant}";

  # The theme of the distribution that fills in what a theme from outside leaves out: its
  # colors, its terminal and, without a picture of its own, its picture
  base = builtins.head (lib.splitString ":" (import ../themes/default.nix));

  # The themes folder the system uses. Building it fails on any problem in
  # any theme, or if the default does not exist.
  dir = pkgs.runCommand "${branding.id}-themes" { } ''
    mkdir $out
    ${lib.concatStrings (
      lib.mapAttrsToList (themeId: path: ''
        cp -r ${path} $out/${themeId}
        chmod -R u+w $out/${themeId}
      '') sources
    )}
    ${lib.concatStrings (
      lib.mapAttrsToList (themeId: _: ''
        ${exe} complete $out/${themeId} --base $out/${base} --wallpaper ${picture base "dark"}
      '') extraThemes
    )}
    ${exe} check $out --default ${lib.escapeShellArg selection}
  '';

  variants = lib.concatLists (
    lib.mapAttrsToList (
      theme: themeData:
      map (variant: {
        inherit theme variant;
        selection = "${theme}:${variant}";
        plymouth = plymouthName theme variant;
        grub = "${branding.id}-${theme}-${variant}";
      }) (builtins.attrNames themeData.variants)
    ) data
  );

  # One Plymouth theme per variant, so the splash can follow the theme
  plymouthThemes = map (
    v:
    pkgs.callPackage ../packages/plymouth-theme { } {
      name = v.plymouth;
      inherit (v) selection;
      inherit engine;
      themes = dir;
    }
  ) variants;

  # One GRUB theme per variant, so the boot menu can follow the theme
  grubThemes = builtins.listToAttrs (
    map (
      v:
      lib.nameValuePair v.selection (
        pkgs.callPackage ../packages/grub-theme { } {
          name = v.grub;
          inherit (v) selection;
          inherit engine strixui;
          picture = picture v.theme v.variant;
          themes = dir;
        }
      )
    ) variants
  );
  grubTheme = selection: grubThemes.${selection};

  # The owl of the distro in the colors of every variant, for fastfetch
  logos = pkgs.callPackage ../packages/logo { } {
    inherit engine variants;
    themes = dir;
  };

  # The owl and its signs as icons, in the colors of one variant
  icons =
    selection:
    pkgs.callPackage ../packages/logo/icons.nix { } {
      inherit engine selection;
      themes = dir;
    };

in
{
  inherit
    engine
    builtinThemes
    dir
    data
    resolve
    selection
    albums
    variants
    plymouthPrefix
    plymouthName
    plymouthThemes
    grubThemes
    grubTheme
    logos
    icons
    ;
}
