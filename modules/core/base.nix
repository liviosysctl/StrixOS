# What every installed machine gets, whatever was answered in the installer.
{
  config,
  lib,
  distroFlake,
  ...
}:

let
  branding = import ../../branding.nix;
  cfg = config.${branding.id};
in
{
  options.${branding.id} = {
    user = {
      name = lib.mkOption {
        type = lib.types.strMatching "^[a-z_][a-z0-9_-]{0,31}$";
        example = "livio";
        description = "Login name of the main user.";
      };

      description = lib.mkOption {
        type = lib.types.str;
        default = "";
        example = "Livio";
        description = "Display name, shown at login.";
      };
    };

    offlineSources = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Keep the sources of the distro and its inputs in the store (about 200 MB), so /etc/nixos
        can be rebuilt without a network. A server built on another machine does without.
      '';
    };
  };

  config = {
    # Nix. nixosSystem already sets the registry entry for nixpkgs.
    nix.settings.experimental-features = [
      "nix-command"
      "flakes"
    ];
    nix.settings.auto-optimise-store = true;
    nix.gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 30d";
    };

    system.extraDependencies = lib.optionals cfg.offlineSources (
      [ distroFlake.outPath ] ++ map (input: input.outPath) (lib.attrValues distroFlake.inputs)
    );

    # A server takes systemd-networkd instead (modules/server)
    networking.networkmanager.enable = lib.mkDefault true;

    # SSH is on, so the machine can be reached from another computer right
    # after the install, with a key in ~/.ssh/authorized_keys. A password works
    # only over Tailscale (modules/desktop/network.nix): on a café's Wi-Fi anyone
    # could try passwords, the tailnet only lets in machines that are already
    # yours. Root cannot log in. NixOS opens port 22 in the firewall for it.
    # Turn it off in machine.nix with:  services.openssh.enable = false;
    # systemd listens on the port and starts sshd for each connection, so nothing waits in
    # memory while nobody logs in.
    services.openssh = {
      enable = lib.mkDefault true;
      startWhenNeeded = lib.mkDefault true;
      settings = {
        PermitRootLogin = lib.mkDefault "no";
        PasswordAuthentication = lib.mkDefault false;
        KbdInteractiveAuthentication = lib.mkDefault false;
      };
    };

    # Know every common terminal (Ghostty, kitty, Alacritty, WezTerm, foot, ...).
    # Over SSH the client's TERM comes along; without its terminfo, clear,
    # nano and less fail with "unknown terminal type".
    environment.enableAllTerminfo = true;

    # The password is not in the config (it would end up readable in the store).
    # The installer sets it once with chpasswd, after that it lives in /etc/shadow.
    users.mutableUsers = lib.mkDefault true;
    users.users.${cfg.user.name} = {
      isNormalUser = true;
      inherit (cfg.user) description;
      extraGroups = [
        "wheel"
      ]
      ++ lib.optional config.networking.networkmanager.enable "networkmanager";
    };
    security.sudo.wheelNeedsPassword = lib.mkDefault true;
  };
}
