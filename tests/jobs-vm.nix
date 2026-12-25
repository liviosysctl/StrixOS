# What the Strix app starts, in a VM: an app is looked up and removed, a version is gone back to and
# an update is killed, each as the service of the machine that modules/core/tools.nix makes, and each
# tells in /run how it went. There is no network, so nothing is built: a build that fails is what the
# first two are about.
#
#   nix build .#tests.jobs -L
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;

  # A Git server that takes the call and never answers: the update stands at it long enough to be
  # killed
  source = {
    type = "git";
    url = "ssh://git@127.0.0.1:2222/apps/StrixOS.git";
  };
  lock = pkgs.writeText "flake.lock" (
    builtins.toJSON {
      version = 7;
      root = "root";
      nodes = {
        root.inputs.${id} = id;
        ${id} = {
          locked = source // {
            rev = "c3e4884c08fb85297eea96cea0e96acbde483256";
          };
          original = source // {
            ref = "main";
          };
        };
      };
    }
  );
in
pkgs.testers.runNixOSTest {
  name = "${id}-jobs";

  # The modules set nixpkgs.config (unfree apps from apps.json), so the nodes get their own pkgs
  node.pkgsReadOnly = false;
  node.specialArgs = {
    distroFlake = self;
    inherit (self.lib) version;
  };

  nodes.machine =
    { lib, ... }:
    {
      imports = [ ../modules/core ];

      users.users.alice.isNormalUser = true;
      ${id} = {
        user.name = "alice";
        offlineSources = false;
      };

      # Test VMs leave out switch-to-configuration, going back needs it
      system.switch.enable = true;
      system.stateVersion = lib.trivial.release;

      # The version from before
      specialisation.before.configuration.environment.etc."before".text = "";
    };

  testScript = ''
    import json

    def told(name):
        """How a job stands, as the Strix app reads it"""
        return json.loads(machine.succeed(f"cat /run/${id}/{name}.json"))

    def over(name, unit):
        machine.wait_until_succeeds(f"systemctl show -P ActiveState '{unit}' | grep -qE '^(inactive|failed)$'", timeout=120)
        state = told(name)
        assert state["end"] is not None, state
        return state

    machine.wait_for_unit("multi-user.target")
    # The shell watches this folder from its start, long before the first job
    machine.succeed("test -d /run/${id}")
    machine.succeed("mkdir -p /etc/nixos")
    machine.succeed("""echo '{"packages": [{"attr": "gimp-with-plugins"}]}' > /etc/nixos/apps.json""")

    with subtest("nobody without the password starts one"):
        machine.fail("runuser -u alice -- ${id}-store install gimp --no-wait")
        machine.fail("test -e /run/${id}/store.json")

    with subtest("an app that cannot be looked up, by a name systemd has to escape"):
        machine.fail("${id}-store install google-chrome")
        state = over("store", "${id}-store-install@google\\x2dchrome.service")
        assert state["kind"] == "install" and state["subject"] == "google-chrome", state
        assert state["end"] == {"code": 3, "message": "Nix ended with an error. Nothing was changed."}, state
        # The Strix app reads it as the user, and nobody else writes it
        machine.succeed("runuser -u alice -- cat /run/${id}/store.json /run/${id}/store.events > /dev/null")
        machine.fail("runuser -u alice -- sh -c 'echo > /run/${id}/store.json'")

    with subtest("an app stays when the system cannot be built without it"):
        machine.fail("${id}-store remove gimp-with-plugins")
        state = over("store", "${id}-store-remove@gimp\\x2dwith\\x2dplugins.service")
        assert state["kind"] == "remove" and state["subject"] == "gimp-with-plugins", state
        assert state["end"]["code"] == 3, state
        machine.succeed("grep -q gimp-with-plugins /etc/nixos/apps.json")
        machine.fail("test -e /etc/nixos/apps.json.prev")

    with subtest("back to the version from before"):
        now = machine.succeed("readlink -f /run/current-system").strip()
        profile = "/nix/var/nix/profiles/system"
        # By its own path: nix-env takes one inside a system for that system
        before = machine.succeed(f"readlink -f {now}/specialisation/before").strip()
        machine.succeed(f"nix-env -p {profile} --set {before}")
        machine.succeed(f"nix-env -p {profile} --set {now}")
        machine.fail("test -e /etc/before")
        assert json.loads(machine.succeed("${id}-update standing"))["before"]["number"] == 1
        machine.succeed("systemctl start ${id}-generation@1.service")
        machine.succeed("test -e /etc/before")
        state = over("update", "${id}-generation@1.service")
        assert state["kind"] == "back" and state["subject"] == "1", state
        assert state["end"]["code"] == 0, state
        assert json.loads(machine.succeed("${id}-update standing"))["newer"]["number"] == 2

    with subtest("a version that does not exist"):
        machine.fail("systemctl start ${id}-generation@9.service")
        assert told("update")["end"]["code"] == 2

    with subtest("an update that is killed says so"):
        machine.copy_from_host("${lock}", "/etc/nixos/flake.lock")
        machine.succeed("systemd-run --unit=silent systemd-socket-activate -l 2222 ${pkgs.coreutils}/bin/sleep infinity")
        machine.wait_for_open_port(2222)
        machine.succeed("systemctl start --no-block ${id}-update.service")
        machine.wait_until_succeeds("""grep -q '"kind":"update"' /run/${id}/update.json""", timeout=30)
        assert told("update")["end"] is None
        machine.succeed("systemctl kill --signal=KILL ${id}-update.service")
        state = over("update", "${id}-update.service")
        assert state["end"]["code"] != 0 and state["end"]["message"], state
  '';
}
