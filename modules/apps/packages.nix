# Apps added with <id>-apps. It only writes /etc/nixos/apps.json,
# this module turns it into packages.
{
  config,
  lib,
  options,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id}.apps;

  data =
    if cfg.file == null then
      {
        version = 1;
        packages = [ ];
      }
    else
      lib.importJSON cfg.file;

  # A package that no longer exists in nixpkgs does not break the update,
  # it only warns.
  lookup =
    entry:
    let
      path = lib.splitString "." entry.attr;
    in
    if lib.hasAttrByPath path pkgs then
      [ (lib.getAttrFromPath path pkgs) ]
    else
      lib.warn "apps.json: ${entry.attr} no longer exists in nixpkgs" [ ];

  # From the JSON file, not from pkgs: pkgs depends on nixpkgs.config,
  # looking into pkgs here would be an infinite recursion. A wrapper brings
  # its unfree package by the name nixpkgs gives it (steam: steam-unwrapped).
  unfreeNames = lib.concatMap (entry: [
    entry.unfree
    "${entry.unfree}-unwrapped"
  ]) (lib.filter (entry: entry ? unfree) data.packages);

  # Apps NixOS sets up as a program, with what they need beyond the package
  # (Steam: 32-bit graphics, its controllers): enabled, not only installed.
  programNames = [ "steam" ];
  attrs = map (entry: entry.attr) (lib.optionals ((data.version or 0) == 1) data.packages);
  steam = builtins.elem "steam" attrs;
in
{
  options.${branding.id}.apps.file = lib.mkOption {
    type = lib.types.nullOr lib.types.path;
    default = null;
    description = "apps.json from /etc/nixos.";
  };

  config = lib.mkMerge [
    {
      assertions = [
        {
          assertion = (data.version or 0) == 1;
          message = "apps.json has format ${toString (data.version or "?")}, this ${branding.name} only knows format 1.";
        }
      ];

      environment.systemPackages = lib.optionals ((data.version or 0) == 1) (
        lib.concatMap lookup (lib.filter (entry: !builtins.elem entry.attr programNames) data.packages)
      );

      programs.steam.enable = lib.mkIf steam true;
      # Games under Proton trip the kernel's split-lock check, which then slows them down on
      # purpose (SteamOS turns it off too); GameMode for the games that ask for it
      boot.kernel.sysctl."kernel.split_lock_mitigate" = lib.mkIf steam 0;
      programs.gamemode.enable = lib.mkIf steam true;

      nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) unfreeNames;
    }
    # Steam speaks X11 only: the desktop turns Xwayland on again for it (shell/hypr/hyprland.lua
    # turns it off). A server has no desktop and no such option.
    (lib.optionalAttrs (options.${branding.id} ? desktop) {
      ${branding.id}.desktop.extraConfig = lib.mkIf steam ''
        -- Steam (apps.json) speaks X11 only
        hl.config({ xwayland = { enabled = true } })
      '';
    })
  ];
}
