# What the desktop does with a phone, on a running system (phone-pair.nix): that it really turns off
# after a yes in the evening, and stays on when somebody is there, a window has a question or the
# system refuses. The states themselves are tested beside the code (packages/link/tests/service).
#
#   nix build .#tests.phone -L
#
# Not part of nix flake check: Hyprland renders in software here (minutes without KVM).
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  inherit (pkgs) lib;
in
import ./phone-pair.nix { inherit self pkgs; } {
  name = "phone";

  machine = {
    # The test sets the clock, and at night the store would be cleaned
    services.timesyncd.enable = false;
    nix.gc.automatic = lib.mkForce false;

    # A backup as modules/storage/backup.nix makes one, which only takes its time
    systemd.services."${id}-backup" = {
      serviceConfig = {
        Type = "oneshot";
        StateDirectory = "${id}/backup";
      };
      script = ''
        echo '{"state":"running"}' > /var/lib/${id}/backup/status.json
        sleep 90
        echo '{"state":"ok"}' > /var/lib/${id}/backup/status.json
      '';
    };
  };

  script = ''
    def late(day):
        """Half past eleven on this day, and nobody there for half an hour, as the shell would say"""
        tell("presence", {"locked": False, "unused": 0})
        machine.succeed(f"date -s '2027-01-{day:02} 23:30:00'")
        nobody()

    def nobody():
        tell("presence", {"locked": False, "unused": 1800})

    def question():
        line = phone.wait_until_succeeds("grep '\"state\":\"asks\"' /root/heard | tail -n 1 | grep .", timeout=90)
        return json.loads(line)["evening"]

    with subtest("what the system refuses is told"):
        machine.succeed("systemd-run --unit=holds --setenv=PATH=$PATH systemd-inhibit --what=shutdown --mode=block --who='Disk check' --why='A disk is being repaired' sleep infinity")
        machine.wait_until_succeeds("systemd-inhibit --list | grep -q 'Disk check'")
        says({"type": "power", "action": "shutdown"})
        heard("The PC did not turn off. Disk check keeps it on: A disk is being repaired.")
        machine.succeed("systemctl stop holds")

    with subtest("somebody who comes back in the last minute keeps it on"):
        late(4)
        asked = question()
        assert asked["why"] == "nothing", asked
        says({"type": "evening_answer", "id": asked["id"], "off": True})
        heard('"state":"counts"')
        alice_until("tell evening | grep -q counts")
        machine.sleep(4)
        machine.screenshot("evening")
        # what the shell says at the first key after such a time
        tell("presence", {"locked": False, "unused": 0})
        heard("Somebody is using it.", 20)

    with subtest("a window with a question keeps it on, and the open apps are not forgotten"):
        connect()
        as_alice("hyprctl dispatch 'hl.dsp.exec_cmd(\"foot sleep infinity\")'")
        alice_until("hyprctl -j clients | grep -q foot")
        # what runs in a terminal is waited for; this one stands for an app that only asks something
        machine.sleep(5)
        machine.succeed("pkill -STOP -x foot")
        late(5)
        asked = question()
        assert asked["why"] == "terminal", asked
        machine.succeed("pkill -x sleep || true")
        nobody()
        says({"type": "evening_answer", "id": asked["id"], "off": True})
        heard('"state":"counts"')
        heard("wants to know something first.", 120)
        as_alice("systemctl --user is-active ${id}-session.service")
        machine.succeed("grep -q foot /home/alice/.local/state/${id}/session.json")
        machine.succeed("pkill -KILL -x foot")

    with subtest("after a yes it waits for the backup and turns off"):
        connect()
        machine.succeed("systemctl start --no-block ${id}-backup.service")
        machine.wait_until_succeeds("grep -q running /var/lib/${id}/backup/status.json")
        late(6)
        asked = question()
        assert asked["why"] == "backup", asked
        says({"type": "evening_answer", "id": asked["id"], "off": True})
        heard('"state":"waits"')
        heard('"state":"counts"', 120)
        heard("The backup finished before.", 120)
        machine.wait_for_shutdown()
        heard('"ended"')
  '';
}
