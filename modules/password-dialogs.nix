# The password dialog survives a rebuild. NixOS restarts polkit whenever the
# installed packages change (the actions of a new app come with its package),
# so after every install or removal from the Store. hyprpolkitagent does not
# register again with the new polkit: the next pkexec found no dialog and gave
# up with "Error creating textual authentication agent". This starts the
# dialog of every signed-in user again, right after polkit.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  branding = import ../branding.nix;
in
{
  config = lib.mkIf config.security.polkit.enable {
    systemd.services."${branding.id}-password-dialogs" = {
      description = "Starts the password dialogs again after polkit restarted";
      # Wanted: started with polkit when it was not running. Part of: started
      # again with polkit when it was.
      wantedBy = [
        "polkit.service"
        "multi-user.target"
      ];
      partOf = [ "polkit.service" ];
      after = [ "polkit.service" ];
      path = [ pkgs.util-linux ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        for dir in /run/user/*; do
          [ -S "$dir/bus" ] || continue
          user=$(id -nu "''${dir##*/}") || continue
          runuser -u "$user" -- env XDG_RUNTIME_DIR="$dir" \
            systemctl --user try-restart hyprpolkitagent.service || true
        done
      '';
    };
  };
}
