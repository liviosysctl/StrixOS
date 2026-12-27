# The homelab service in a VM, with a real keyring and a homelab that stands in
# (packages/lab/examples/homelab.rs): signing in, a bill paid on the phone, the start before the
# keyring opens, a machine that was off, and no token anywhere to be read. The tests beside the
# code have the rest; only a system has a keyring that the login opens.
#
#   nix build .#tests.lab -L
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  password = "strix-test";
  lab = pkgs.callPackage ../packages/lab { };
  homelab = lab.overrideAttrs {
    pname = "trial-homelab";
    cargoBuildFlags = [
      "--example"
      "homelab"
    ];
    doCheck = false;
    installPhase = ''
      install -D "$(find target -path '*release/examples/homelab')" $out/bin/homelab
    '';
    postInstall = "";
  };
in
pkgs.testers.runNixOSTest {
  name = "${id}-lab";

  # The modules set nixpkgs.config (unfree apps from apps.json), so the nodes get their own pkgs
  node.pkgsReadOnly = false;
  node.specialArgs = {
    distroFlake = self;
    inherit (self.lib) version;
  };

  nodes.machine =
    { lib, ... }:
    {
      imports = [
        ../modules/core
        ../modules/desktop/theme.nix
        ../modules/desktop/ui.nix
        ../modules/desktop/search.nix
        ../modules/desktop
      ];
      ${id} = {
        user.name = "alice";
        desktop.welcome = false;
      };
      users.users.alice = {
        isNormalUser = true;
        inherit password;
      };
      # No picture is looked at here: a terminal whose login opens the keyring, as the login of the
      # desktop does (passwords.nix), and no display manager
      services.greetd.enable = lib.mkForce false;
      security.pam.services.login.oo7.enable = true;
      # Without a desktop there is no graphical session to start the service with
      systemd.user.services."${id}-lab" = {
        wantedBy = lib.mkForce [ "default.target" ];
        partOf = lib.mkForce [ ];
      };

      systemd.services.homelab = {
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          ExecStart = "${homelab}/bin/homelab 127.0.0.1:47800";
          DynamicUser = true;
        };
      };
      environment.systemPackages = [ pkgs.curl ];
      environment.etc."trial/lab.toml".text = ''
        issuer = "http://127.0.0.1:47800"
        app = "http://127.0.0.1:47800"
      '';
    };

  testScript = ''
    import json

    machine.wait_for_unit("homelab.service")
    machine.succeed("runuser -u alice -- mkdir -p /home/alice/.config/${id}")
    machine.succeed("runuser -u alice -- cp /etc/trial/lab.toml /home/alice/.config/${id}/lab.toml")

    def log_in():
        machine.wait_until_tty_matches("1", "login: ")
        machine.send_chars("alice\n")
        machine.wait_until_tty_matches("1", "Password: ")
        machine.send_chars("${password}\n")
        machine.wait_until_succeeds("pgrep -u alice -f 'lab serve'", timeout=60)

    def as_alice(command):
        return machine.succeed(f"runuser -u alice -- env XDG_RUNTIME_DIR=/run/user/$(id -u alice) {command}")

    def says(command, words, timeout=60):
        machine.wait_until_succeeds(f"runuser -u alice -- env XDG_RUNTIME_DIR=/run/user/$(id -u alice) {command} 2>&1 | grep -q '{words}'", timeout=timeout)

    def homelab(order):
        machine.succeed(f"curl -sf -X POST http://127.0.0.1:47800/_/{order}")

    def count():
        return json.loads(machine.succeed("curl -sf http://127.0.0.1:47800/_/count"))

    with subtest("sign in with a code"):
        log_in()
        says("${id}-lab status", "Not signed in")
        machine.succeed("systemd-run --unit=sign-in --uid=alice --setenv=XDG_RUNTIME_DIR=/run/user/$(id -u alice) ${id}-lab sign-in")
        machine.wait_until_succeeds("journalctl -u sign-in -o cat | grep 'confirm the code MADE-UP'")
        homelab("approve")
        machine.wait_until_succeeds("journalctl -u sign-in -o cat | grep -x 'Signed in.'")
        says("${id}-lab status", "Bike shop, CHF 120.00, due")
        items = as_alice("busctl --user call org.freedesktop.secrets /org/freedesktop/secrets org.freedesktop.Secret.Service SearchItems 'a{ss}' 1 xdg:schema ${id}.Session")
        assert items.count("/org/freedesktop/secrets/") == 1, items

    with subtest("paid on the phone, and from here"):
        homelab("pay/1/phone")
        says("${id}-lab documents bills", "Bike shop, CHF 120.00, paid on the phone")
        assert "paid on the PC" in as_alice("${id}-lab paid 2")
        assert "due 2027-01-26" in as_alice("${id}-lab unpaid 2")

    with subtest("a second service does not run beside it"):
        machine.fail("runuser -u alice -- env XDG_RUNTIME_DIR=/run/user/$(id -u alice) ${id}-lab serve")

    with subtest("no token can be read"):
        machine.fail("grep -rl made-up- /home/alice /run/user/$(id -u alice) /run/${id} 2>/dev/null | grep .")
        machine.fail("journalctl -b -o cat | grep made-up-")
        machine.fail("tr '\\0' ' ' < /proc/$(pgrep -u alice -f 'lab serve')/cmdline | grep made-up-")
        assert machine.succeed("stat -c '%a %U' /home/alice/.local/state/${id}/lab/session.bin").strip() == "600 alice"

    with subtest("a crash leaves no token behind"):
        def cores():
            return machine.succeed("ls /var/lib/systemd/coredump").split()

        # of anything else one is kept
        machine.succeed("systemd-run --unit=crash --uid=alice sleep 100")
        machine.wait_until_succeeds("pgrep -f '^[^ ]*sleep 100'", timeout=60)
        machine.succeed("systemctl kill -s SEGV crash")
        machine.wait_until_succeeds("ls /var/lib/systemd/coredump | grep .", timeout=60)
        before = cores()
        serves = machine.succeed("pgrep -u alice -f 'lab serve'").strip()
        # not SEGV: Rust takes the first one for itself and goes on
        machine.succeed(f"kill -ABRT {serves}")
        machine.wait_until_succeeds(f"pgrep -u alice -f 'lab serve' | grep -vx {serves}", timeout=60)
        says("${id}-lab status", "Signed in as tester")
        machine.sleep(3)
        assert cores() == before, cores()
        # nor does it hand them to another program of the same user
        machine.fail("runuser -u alice -- cat /proc/$(pgrep -u alice -f 'lab serve')/environ")

    with subtest("the sign-in is there again after a keyring that opened late"):
        # the service starts while the keyring is still closed
        machine.succeed("systemctl stop user@$(id -u alice).service")
        machine.succeed("systemctl start user@$(id -u alice).service")
        says("${id}-lab status", "cannot be read right now")
        machine.succeed("test -s /home/alice/.local/state/${id}/lab/session.bin")
        machine.succeed("systemctl restart getty@tty1.service")
        log_in()
        says("${id}-lab status", "Signed in as tester", timeout=90)
        seen = count()
        assert seen["thefts"] == 0 and seen["sign_ins"] == 1, seen

    with subtest("signing out ends it everywhere"):
        as_alice("${id}-lab sign-out")
        says("${id}-lab status", "Not signed in")
        assert count()["sign_ins"] == 0
        machine.fail("test -e /home/alice/.local/state/${id}/lab/session.bin")
  '';
}
