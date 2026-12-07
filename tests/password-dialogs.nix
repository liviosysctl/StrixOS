# The password dialog after a rebuild: polkit restarts whenever the installed
# packages change, and the dialog of a signed-in user must be started again
# with it (modules/password-dialogs.nix). A stand-in takes the place of
# hyprpolkitagent: what is tested is that it gets a new start.
#   nix build .#tests.password-dialogs -L
{ pkgs }:
let
  branding = import ../branding.nix;
  unit = "${branding.id}-password-dialogs.service";
  asUser = "runuser -u alice -- env XDG_RUNTIME_DIR=/run/user/1000";
  invocation = "${asUser} systemctl --user show --property InvocationID --value hyprpolkitagent.service";
in
pkgs.testers.runNixOSTest {
  name = "${branding.id}-password-dialogs";

  nodes.machine = {
    imports = [ ../modules/password-dialogs.nix ];
    security.polkit.enable = true;
    users.users.alice = {
      isNormalUser = true;
      uid = 1000;
      # Signed in without a login: a user manager with its bus
      linger = true;
    };
    systemd.user.services.hyprpolkitagent = {
      wantedBy = [ "default.target" ];
      serviceConfig.ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
    };
  };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.wait_for_file("/run/user/1000/bus")
    machine.wait_until_succeeds("${asUser} systemctl --user is-active hyprpolkitagent.service")

    def restarted_with_polkit(how):
        before = machine.succeed("${invocation}").strip()
        assert before, "the dialog runs"
        machine.succeed(how)
        machine.wait_until_succeeds(f"test \"$(${invocation})\" != '{before}'", timeout=60)
        machine.succeed("${asUser} systemctl --user is-active hyprpolkitagent.service")

    with subtest("polkit restarts, as on every change of the installed packages"):
        machine.succeed("systemctl start polkit.service", "systemctl is-active ${unit}")
        restarted_with_polkit("systemctl restart polkit.service")

    with subtest("also when the unit itself was not running"):
        machine.succeed("systemctl stop ${unit}")
        restarted_with_polkit("systemctl restart polkit.service")

    with subtest("a dialog that is not running stays stopped"):
        machine.succeed("${asUser} systemctl --user stop hyprpolkitagent.service")
        machine.succeed("systemctl restart polkit.service", "sleep 5")
        machine.fail("${asUser} systemctl --user is-active hyprpolkitagent.service")
  '';
}
