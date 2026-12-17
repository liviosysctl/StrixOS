# The unfree packages at the top of nixpkgs, for strix-store: the list of a channel leaves them
# out, as Hydra builds none, so Steam or Spotify would not be found. Gives them as nix-env --json
# does (attribute = { pname, version, meta }), broken ones left out. Takes some seconds.
{ nixpkgs }:
let
  pkgs = import nixpkgs {
    config = {
      allowUnfree = true;
      allowAliases = false;
    };
  };
  inherit (pkgs) lib;
  unfree =
    license:
    if builtins.isList license then
      builtins.any unfree license
    else
      builtins.isAttrs license && (license.free or true) == false;
  entry =
    name:
    let
      tried = builtins.tryEval (
        let
          p = pkgs.${name};
          value = {
            pname = p.pname or (lib.getName p);
            version = p.version or "";
            meta = {
              description = p.meta.description or "";
              homepage = p.meta.homepage or null;
              unfree = true;
            };
          };
        in
        if lib.isDerivation p && unfree (p.meta.license or [ ]) && !(p.meta.broken or false) then
          builtins.deepSeq value { inherit name value; }
        else
          null
      );
    in
    if tried.success then tried.value else null;
in
builtins.listToAttrs (builtins.filter (e: e != null) (map entry (builtins.attrNames pkgs)))
