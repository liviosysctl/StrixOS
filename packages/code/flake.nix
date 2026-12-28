{
  description = "The editor of StrixOS: VSCodium in the look of the desktop (a draft)";

  # The package set and the design system of the desktop
  inputs.strixos.url = "git+file:///home/livio/homelab/StrixOS";

  outputs =
    { strixos, ... }:
    let
      pkgs = import strixos.inputs.nixpkgs {
        system = "x86_64-linux";
        # The extension of Claude Code
        config.allowUnfreePredicate =
          pkg: builtins.elem (strixos.inputs.nixpkgs.lib.getName pkg) [ "claude-code" "vscode-extension-anthropic-claude-code" ];
      };
    in
    {
      packages.x86_64-linux.default = pkgs.callPackage ./package.nix { strixui = strixos.inputs.strixui; };
    };
}
