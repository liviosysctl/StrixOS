# Passwords: the keyring that opens with the login, the agent for SSH keys, and the window that
# asks for the password when an app needs more rights.
#
# The keyring is oo7 (the Secret Service, written in Rust), not GNOME's: apps speak the same
# D-Bus interface to it, and pam_oo7 opens it with the password of the login and changes its
# password with passwd. The agent for SSH keys is OpenSSH's own.
{
  config,
  lib,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.desktop;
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
      })
    ]
  );
}
