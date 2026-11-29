# What every server has. The terminal (modules/apps) is the desktop's; what a machine without a
# screen does not need stays out.
{
  config,
  lib,
  pkgs,
  modulesPath,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id};
in
{
  # No documentation, no default packages, no xdg: nobody reads or opens them here
  imports = [ "${modulesPath}/profiles/minimal.nix" ];

  config = {
    assertions = [
      {
        assertion = cfg.server.authorizedKeys != [ ];
        message = "${branding.id}.server.authorizedKeys: a server is only reached over SSH with a key, it needs at least one.";
      }
    ];

    # systemd-networkd instead of NetworkManager: DHCP on every Ethernet port unless the machine
    # sets its own addresses. nftables for the firewall, which Incus needs anyway.
    networking.networkmanager.enable = false;
    networking.useNetworkd = true;
    networking.nftables.enable = true;

    # SSH only with a key, for the user and for root (deploys)
    services.openssh.settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "prohibit-password";
    };
    users.users.root.openssh.authorizedKeys.keys = cfg.server.authorizedKeys;
    users.users.${cfg.user.name}.openssh.authorizedKeys.keys = cfg.server.authorizedKeys;

    # The users come from the configuration only. They have no password, so sudo asks for none:
    # whoever is logged in came with a key.
    users.mutableUsers = false;
    security.sudo.wheelNeedsPassword = false;

    ${branding.id} = {
      # A server is built elsewhere: no copy of the sources for an offline rebuild (about
      # 200 MB), and git without Perl, Python and the manuals
      offlineSources = lib.mkDefault false;
      apps.git = lib.mkDefault pkgs.gitMinimal;
    };

    # No copy of nixpkgs for the registry and NIX_PATH either (another 200 MB).
    # `nix shell nixpkgs#...` still works, through the global registry.
    nixpkgs.flake = {
      setFlakeRegistry = false;
      setNixPath = false;
    };

    # <id>-activate: a deployed system stays only if the deploying machine reaches the server
    # again (packages/deploy)
    environment.systemPackages = [
      ((pkgs.callPackage ../../packages/deploy { }).command "activate" [
        config.nix.package
        config.systemd.package
      ])
    ];

    # The journal keeps at most 500 MB, then the oldest goes
    services.journald.settings.Journal.SystemMaxUse = lib.mkDefault "500M";

    # The container module of nixpkgs turns the documentation on again, above minimal.nix
    documentation.enable = false;
    documentation.nixos.enable = false;
  };
}
