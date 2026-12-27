# The finger on the phone opens the lock screen, on a running system (phone-pair.nix): the lock
# screen, PAM, the service of root, the link and a phone that signs. The rules themselves are tested
# beside the code (packages/unlock); here is what only a system has: who may ask, the login, the
# password window, a second network, a restart, and that nothing but the lock screen takes it.
#
#   nix build .#tests.unlock -L
#
# Not part of nix flake check: Hyprland renders in software here (minutes without KVM).
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  password = "strix-test";
in
import ./phone-pair.nix { inherit self pkgs; } {
  name = "unlock";

  machine = {
    users.users.bob = {
      isNormalUser = true;
      inherit password;
    };
    environment.systemPackages = [ pkgs.pamtester ];
    # The shell is made to fall over here, and what it held is larger than the disk of the VM
    systemd.coredump.settings.Coredump.Storage = "none";
  };

  script = ''
    import re

    lock = "qs -c ${id} ipc call lock"

    def locks():
        as_alice(f"{lock} lock")
        alice_until(f"{lock} ready | grep -qx true")

    def phone_is(state):
        alice_until(f"{lock} phone | grep -qx '{state}'", timeout=60)

    def opens():
        alice_until(f"{lock} locked | grep -qx false", timeout=60)

    def stays_shut(why):
        alice_until(f"{lock} error | grep -q '{why}'", timeout=60)
        assert "true" in as_alice(f"{lock} locked")

    def enter():
        # two questions are at least three seconds apart
        machine.sleep(4)
        machine.send_key("ret")

    def finger(does):
        phone.succeed(f"echo 'finger {does}' > /root/say")

    def types_password():
        machine.send_chars("${password}\n")
        opens()

    def journal():
        return machine.succeed("journalctl -b --no-pager -o cat -u ${id}-unlock.service")

    def status(user="alice"):
        return machine.succeed(f"runuser -u {user} -- ${id}-unlock").strip()

    with subtest("off until it is set up"):
        assert status() == "No phone unlocks this desktop. Settings › Phone sets it up."
        locks()
        assert as_alice(f"{lock} phone").strip() == ""
        machine.send_key("ret")
        machine.sleep(2)
        assert "true" in as_alice(f"{lock} locked")
        machine.fail("runuser -u alice -- pamtester ${id}-lock-phone alice authenticate")
        types_password()

    with subtest("set up with the password, and not without"):
        connect("--finger yes")
        device = tell("status")["devices"][0]
        assert device["unlock"], device
        made = tell("unlock.enrol", {"fingerprint": device["fingerprint"]})
        assert len(made["code"]) == 7, made
        machine.succeed(f"echo '{json.dumps(made['phone'])}' > /tmp/made")
        # neither the program nor the socket takes it from the user
        machine.fail("runuser -u alice -- ${id}-unlock enrol < /tmp/made")
        call = json.dumps({"id": 1, "method": "enrol", "params": made["phone"] | {"uid": 1000}})
        machine.succeed(f"echo '{call}' > /tmp/call")
        said = machine.succeed("runuser -u alice -- ${pkgs.socat}/bin/socat -t 3 - UNIX-CONNECT:/run/${id}/unlock.sock < /tmp/call")
        assert "Only the system may do that." in said, said
        # pkexec does, through the password window, which says what it is for
        machine.succeed("pkaction --verbose --action-id ${id}.unlock.enrol | grep -qF \"$(realpath /run/current-system/sw/bin/${id}-unlock)\"")
        machine.succeed("echo 'pkexec /run/current-system/sw/bin/${id}-unlock enrol < /tmp/made; echo $? > /tmp/enrolled' > /tmp/ask")
        as_alice("hyprctl dispatch 'hl.dsp.exec_cmd(\"sh /tmp/ask\")'")
        alice_until("hyprctl -j layers | grep -q ${id}-authenticate", timeout=60)
        machine.sleep(3)
        machine.screenshot("unlock-password")
        machine.fail("test -e /tmp/enrolled")
        assert "No phone" in status()
        machine.send_chars("${password}\n")
        machine.wait_for_file("/tmp/enrolled", timeout=60)
        assert machine.succeed("cat /tmp/enrolled").strip() == "0"
        assert status() == "Trial phone unlocks this desktop."
        assert machine.succeed("stat -c '%a %U' /var/lib/${id}/unlock /var/lib/${id}/unlock/phone.json").split() == ["700", "root", "600", "root"]

    with subtest("the finger opens the lock screen"):
        locks()
        phone_is("ready")
        machine.sleep(2)
        machine.screenshot("unlock-ready")
        finger("never")
        enter()
        phone_is("asked")
        machine.sleep(2)
        machine.screenshot("unlock-asked")
        machine.send_key("esc")
        phone_is("ready")
        heard('"unlock_done".*"unlocked":false')
        finger("yes")
        enter()
        opens()
        heard('"unlock_done".*"unlocked":true')
        machine.sleep(2)
        machine.screenshot("unlock-opened")
        assert "): unlocked" in journal()

    with subtest("the password is faster than the phone"):
        machine.succeed("${id}-theme set tides:light")
        finger("never")
        locks()
        phone_is("ready")
        enter()
        phone_is("asked")
        machine.sleep(2)
        machine.screenshot("unlock-asked-light")
        types_password()
        phone.wait_until_succeeds("tail -n 5 /root/heard | grep -q '\"unlocked\":false'")
        machine.succeed("${id}-theme set nocturne:dark")

    with subtest("a shell that falls over behind the lock takes it back, and opens nothing"):
        def starts():
            return int(machine.succeed("journalctl -b --no-pager -o cat _UID=1000 | grep -c 'Launching config' || true"))

        def falls_over(signal):
            """Quickshell starts itself again after a crash, systemd after a kill"""
            before = starts()
            as_alice(f"systemctl --user kill -s {signal} ${id}-shell")
            assert "true" in as_alice("hyprctl -j locked")
            machine.wait_until_succeeds(f"[ $(journalctl -b --no-pager -o cat _UID=1000 | grep -c 'Launching config') -gt {before} ]", timeout=60)
            alice_until(f"{lock} ready | grep -qx true", timeout=60)
            assert "true" in as_alice("hyprctl -j locked")

        finger("never")
        locks()
        falls_over("SEGV")
        machine.sleep(2)
        machine.screenshot("unlock-again")
        types_password()
        assert "false" in as_alice("hyprctl -j locked")
        # with the question on the phone still open: whatever comes of it opens nothing
        locks()
        phone_is("ready")
        enter()
        phone_is("asked")
        falls_over("KILL")
        finger("yes")
        machine.sleep(5)
        assert "true" in as_alice(f"{lock} locked")
        phone_is("ready")
        enter()
        opens()
        assert "false" in as_alice("hyprctl -j locked")

    with subtest("another signature, another key and an old answer do not, and the third closes it"):
        locks()
        for does in ["wrong", "foreign"]:
            phone_is("ready")
            finger(does)
            enter()
            stays_shut("was not right")
        machine.sleep(1)
        machine.screenshot("unlock-refused")
        phone_is("ready")
        finger("again")
        enter()
        stays_shut("was not right")
        assert status() == "Trial phone unlocks this desktop again after the password."
        finger("yes")
        alice_until(f"{lock} phone | {{ ! grep -q .; }}", timeout=60)
        enter()
        machine.sleep(2)
        assert "true" in as_alice(f"{lock} locked")
        machine.fail("runuser -u alice -- pamtester ${id}-lock-phone alice authenticate")
        assert "closed until the password is typed" in journal()
        types_password()
        locks()
        phone_is("ready")
        enter()
        opens()

    with subtest("an Enter from the phone itself does not count"):
        locks()
        phone_is("ready")
        before = len(phone.succeed("grep unlock_ask /root/heard").splitlines())
        machine.sleep(4)
        says({"type": "key", "key": "enter", "modifiers": []})
        stays_shut("not on the phone")
        assert len(phone.succeed("grep unlock_ask /root/heard").splitlines()) == before
        types_password()

    with subtest("nothing else takes the finger, and nobody else"):
        locks()
        phone_is("ready")
        asked = journal()
        for service in ["sudo", "login", "greetd", "polkit-1", "sshd", "${id}-lock"]:
            machine.fail(f"runuser -u alice -- pamtester {service} alice authenticate < /dev/null")
        assert journal() == asked, "something but the lock screen asked"
        machine.fail("runuser -u bob -- pamtester ${id}-lock-phone bob authenticate")
        assert "No phone" in status("bob")
        machine.fail("runuser -u bob -- ${id}-unlock withdraw")
        types_password()

    with subtest("not when something else passes on what the phone says"):
        connect("--finger yes --names 10.9.9.2")
        device = tell("status")["devices"][0]
        assert "192.168.1.2" in device["address"], device
        assert device["unlock_why"].startswith("Another device stands between"), device
        locks()
        assert as_alice(f"{lock} phone").strip() == ""
        machine.fail("runuser -u alice -- pamtester ${id}-lock-phone alice authenticate")
        phone.fail("grep unlock_ask /root/heard")
        types_password()

    with subtest("not from another network"):
        phone.succeed("ip addr add 10.9.9.2/24 dev eth1; ip route replace 192.168.1.1/32 dev eth1 src 10.9.9.2")
        machine.succeed("ip route add 10.9.9.0/24 dev eth1")
        connect("--finger yes")
        device = tell("status")["devices"][0]
        assert "10.9.9.2" in device["address"], device
        assert device["unlock_why"] == "The phone is not in the network at home.", device
        locks()
        assert as_alice(f"{lock} phone").strip() == ""
        # past the lock screen the link still says no
        machine.fail("runuser -u alice -- pamtester ${id}-lock-phone alice authenticate")
        phone.fail("grep unlock_ask /root/heard")
        types_password()
        phone.succeed("ip route del 192.168.1.1/32 dev eth1 src 10.9.9.2; ip addr del 10.9.9.2/24 dev eth1")

    with subtest("after a restart the password comes first"):
        # who, which phone, what became of it: no question, no signature, no key
        said = [line for line in journal().splitlines() if line.startswith("user ")]
        assert len(said) > 8, said
        for line in said:
            assert re.fullmatch(r"user 1000, Trial phone \([0-9a-f]{8}\): [A-Za-z' :]{8,60}", line), line
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("greetd.service")
        # the greeter passed the PAM service of the login already
        machine.wait_until_succeeds(f"{greeter} ready | grep -qx true", timeout=600)
        assert status() == "Trial phone unlocks this desktop again after the password."
        machine.fail("runuser -u alice -- pamtester ${id}-lock-phone alice authenticate")
        log_in(again=True)
        assert status() == "Trial phone unlocks this desktop."
        connect("--finger yes")
        locks()
        phone_is("ready")
        enter()
        opens()

    with subtest("taken away without a password"):
        assert tell("unlock.withdraw") is True
        heard("unlock_forget")
        assert "No phone" in status()
        machine.fail("test -e /var/lib/${id}/unlock/phone.json")
        locks()
        assert as_alice(f"{lock} phone").strip() == ""
        machine.fail("runuser -u alice -- pamtester ${id}-lock-phone alice authenticate")
        types_password()
        assert "withdrawn" in journal()
  '';
}
