# The editor: VSCodium in the look of the desktop, with the languages of the distribution set up (packages/code).
# <id>-code [--wait] [--goto FILE:LINE] [PATH...] on PATH, and an entry for text, code and folders. What opens with it
# by itself is said in default-apps.nix.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.code;
  inherit (config.${id}) desktop;
in
{
  options.${id}.code = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = desktop.enable && !desktop.live;
      description = "The editor of the desktop, in the colors of the theme.";
    };

    package = lib.mkOption {
      type = lib.types.package;
      readOnly = true;
      default = pkgs.callPackage ../../packages/code {
        ui = config.${id}.ui.package;
        inherit (config.${id}.theme) albums;
      };
      defaultText = lib.literalExpression "the editor with the pictures of this system";
      description = "The editor. Its `mimeTypes` are the kinds of files it opens.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
    # The panel of Claude Code; the program itself is in claude-code.nix
    nixpkgs.config.allowUnfreePackages = [ "vscode-extension-anthropic-claude-code" ];
  };
}
