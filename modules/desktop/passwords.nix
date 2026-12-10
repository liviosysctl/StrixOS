# Passwords and keys: the keyring that opens with the login, the agent for SSH keys, <id>-keys
# behind Settings › Keys, and the window that asks for the password when an app needs more rights.
#
# The keyring is oo7 (the Secret Service, written in Rust), not GNOME's: apps speak the same
# D-Bus interface to it, and pam_oo7 opens it with the password of the login and changes its
# password with passwd. The agent for SSH keys is OpenSSH's own; after the login it gets every key
# whose passphrase the keyring keeps (<id>-keys ssh load). The keys of the machine are root's,
# encrypted with systemd-creds; after the boot the tokens for Nix among them are written for root.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.desktop;
  keys = pkgs.callPackage ../../packages/keys { };
in
{
  config = lib.mkIf cfg.enable (
    lib.mkMerge [
      {
        # The window that asks for the password when an app needs more rights is the shell's
        # (shell/qml/Authenticate.qml): Quickshell is the polkit agent of the session
        security.polkit.enable = true;
      }

      (lib.mkIf (!cfg.live) {
        services.oo7.enable = true;
        security.pam.services = {
          greetd.oo7.enable = true;
          # passwd changes the keyring's password together with the login's
          passwd.oo7.enable = true;
        };

        programs.ssh = {
          startAgent = true;
          extraConfig = "AddKeysToAgent yes";
        };

        environment.systemPackages = [ keys ];

        systemd.user.services."${id}-keys-ssh" = {
          description = "Give the SSH agent the keys whose passphrase the keyring keeps";
          wantedBy = [ "default.target" ];
          wants = [
            "oo7-daemon.service"
            "ssh-agent.service"
          ];
          after = [
            "oo7-daemon.service"
            "ssh-agent.service"
          ];
          environment.SSH_AUTH_SOCK = "%t/ssh-agent";
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe keys} ssh load";
          };
        };

        systemd.services."${id}-keys-export" = {
          description = "Write the tokens Nix uses from the keys of the machine";
          wantedBy = [ "multi-user.target" ];
          after = [ "local-fs.target" ];
          serviceConfig = {
            Type = "oneshot";
            ExecStart = "${lib.getExe keys} machine export";
          };
        };
      })
    ]
  );
}
