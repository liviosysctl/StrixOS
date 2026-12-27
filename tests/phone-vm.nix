# What the desktop does with a phone, on a running system: that it really turns off after a yes in the
# evening, and stays on when somebody is there, a program works in a terminal, a window has a question
# or the system refuses. The states themselves are tested beside the code (packages/link/tests/service).
# The phone is a second VM with packages/link/examples/phone.rs: it speaks as the app does, without a
# screen.
#
#   nix build .#tests.phone -L
#
# Not part of nix flake check: Hyprland renders in software here (minutes without KVM).
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  inherit (pkgs) lib;
  password = "strix-test";
  link = pkgs.callPackage ../packages/link { };

  phone = link.overrideAttrs {
    pname = "trial-phone";
    cargoBuildFlags = [
      "--example"
      "phone"
    ];
    doCheck = false;
    installPhase = ''
      install -D "$(find target -path '*release/examples/phone')" $out/bin/phone
    '';
    postInstall = "";
  };

  # The shell itself says how long nobody was at the desktop, and is asked again before it turns
  # off. Here it takes 10 seconds for half an hour and 5 for five minutes
  impatient = pkgs.runCommand "impatient-shell" { } ''
    cp -r ${pkgs.callPackage ../packages/shell { }} $out
    chmod -R u+w $out
    substituteInPlace $out/PhoneLink.qml \
      --replace-fail "timeout: 300;" "timeout: 5;" \
      --replace-fail "timeout: 1800;" "timeout: 10;"
  '';

  # A program in a terminal has rested after 30 seconds instead of ten minutes. How little it may use
  # meanwhile follows from that (terminals.rs)
  hasty = link.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace src/service/terminals.rs --replace-fail "REST: u32 = 600;" "REST: u32 = 30;"
    '';
    doCheck = false;
  });

  # A copy from the other VM in the background of a shell, without a word: 100 kB a second
  copies = pkgs.writeText "copies" ''
    ${lib.getExe pkgs.curl} -s --limit-rate 100k -o /tmp/copied http://192.168.1.2:8000/big &
    wait
  '';

  # And one that says something every few seconds
  says = pkgs.writeShellScript "says" "while sleep 5; do date; done";

  # Says something to the link as the shell does, and prints the answer
  tell = pkgs.writers.writePython3Bin "tell" { } ''
    import json
    import os
    import socket
    import sys

    line = socket.socket(socket.AF_UNIX)
    line.connect(os.environ["XDG_RUNTIME_DIR"] + "/${id}/link.sock")
    params = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
    call = {"id": 1, "method": sys.argv[1], "params": params}
    line.sendall((json.dumps(call) + "\n").encode())
    for answer in line.makefile():
        answer = json.loads(answer)
        if answer.get("id") == 1:
            print(json.dumps(answer))
            break
  '';

  # The pair of keys that nixpkgs has for tests
  keys = import (pkgs.path + "/nixos/tests/ssh-keys.nix") pkgs;
  # A job on the other computer that prints nothing, and a program of root
  ssh = "ssh -p 22 -o StrictHostKeyChecking=no -i ${keys.snakeOilEd25519PrivateKey} root@phone sleep infinity";
  ofRoot = "sudo sleep infinity";
in
pkgs.testers.runNixOSTest {
  name = "${id}-phone";

  # The modules set nixpkgs.config (unfree apps from apps.json), so the nodes get their own pkgs
  node.pkgsReadOnly = false;
  node.specialArgs = {
    distroFlake = self;
    inherit (self.lib) version;
  };

  nodes.phone = {
    environment.systemPackages = [ phone ];
    networking.firewall.enable = false;
    services.openssh.enable = true;
    users.users.root.openssh.authorizedKeys.keys = [ keys.snakeOilEd25519PublicKey ];
    systemd.services.files = {
      wantedBy = [ "multi-user.target" ];
      preStart = "truncate -s 200M big";
      serviceConfig = {
        StateDirectory = "files";
        WorkingDirectory = "/var/lib/files";
        ExecStart = "${lib.getExe' pkgs.busybox "busybox"} httpd -f -p 8000";
      };
    };
  };

  nodes.machine =
    { ... }:
    {
      imports = [
        ../modules/core
        ../modules/desktop/theme.nix
        ../modules/desktop/ui.nix
        ../modules/desktop/search.nix
        ../modules/desktop
        ../modules/hardware/memory.nix
      ];

      users.users.alice = {
        isNormalUser = true;
        inherit password;
      };
      security.sudo.extraRules = [
        {
          users = [ "alice" ];
          commands = [
            {
              command = "ALL";
              options = [ "NOPASSWD" ];
            }
          ];
        }
      ];

      # As in desktop-vm.nix
      virtualisation.qemu.options = [
        "-vga none"
        "-device virtio-gpu-pci,xres=1920,yres=1080"
      ];
      virtualisation.memorySize = 3072;
      virtualisation.cores = 2;
      environment.sessionVariables.LIBGL_ALWAYS_SOFTWARE = "1";
      environment.systemPackages = [
        pkgs.foot
        pkgs.btop
        pkgs.nano
        tell
      ];
      systemd.user.services."${id}-link".serviceConfig.ExecStart =
        lib.mkForce "${lib.getExe hasty} serve";
      systemd.user.services."wayland-wm@" = {
        overrideStrategy = "asDropin";
        serviceConfig.TimeoutStartSec = 900;
      };
      systemd.user.services.wayland-session-waitenv = {
        overrideStrategy = "asDropin";
        serviceConfig.TimeoutStartSec = 900;
      };
      ${id} = {
        user.name = "alice";
        desktop.themeCycle = "86400s";
        desktop.welcome = false;
        desktop.extraConfig = ''
          hl.monitor({ output = "Virtual-1", mode = "1920x1080", position = "auto", scale = 1 })
        '';
      };

      environment.etc."xdg/quickshell/${id}".source = lib.mkForce impatient;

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

  testScript = ''
    import json

    start_all()
    machine.wait_for_unit("greetd.service")
    greeter = "runuser -u greeter -- env XDG_RUNTIME_DIR=/run/user/$(id -u greeter) qs -c ${id}-greeter ipc --any-display call greeter"
    run = "/run/user/$(id -u alice)"
    env = f"-u DISPLAY XDG_RUNTIME_DIR={run} WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=$(ls {run}/hypr | head -n1)"

    def as_alice(command):
        """Again until it works: Hyprland's socket may not answer in time while it renders in software"""
        return machine.wait_until_succeeds(f"runuser -u alice -- env {env} {command}", timeout=180)

    def alice_until(command, timeout=300):
        machine.wait_until_succeeds(f"runuser -u alice -- env {env} {command}", timeout=timeout)

    with subtest("log in"):
        machine.wait_until_succeeds(f"{greeter} ready | grep -qx true", timeout=600)
        machine.sleep(3)
        machine.send_chars("alice\n")
        machine.send_chars("${password}\n")
        alice_until("hyprctl version", timeout=900)
        alice_until("qs -c ${id} ipc call lock locked | grep -qx false", timeout=600)
        alice_until("tell status")

    def tell(method, params=None):
        answer = json.loads(as_alice(f"tell {method} '{json.dumps(params or {})}'"))
        assert "error" not in answer, answer
        return answer["result"]

    def heard(what, seconds=60):
        """A line the phone heard since it was asked last to forget"""
        try:
            phone.wait_until_succeeds(f"grep -q '{what}' /root/heard", timeout=seconds)
        except Exception:
            print(phone.execute("cut -c1-400 /root/heard; journalctl -u phone --no-pager -o cat | tail")[1])
            print(machine.execute("journalctl --no-pager _SYSTEMD_USER_UNIT=${id}-link.service | tail -n 20")[1])
            raise

    def says(message):
        phone.succeed(f"echo '{json.dumps(message)}' > /root/say")

    def connect():
        """The phone goes into a unit of its own; what it hears is a file"""
        phone.succeed("systemctl stop phone || true; rm -f /root/say /root/heard; mkfifo /root/say")
        phone.succeed("systemd-run --collect --unit=phone --setenv=PATH=$PATH sh -c 'exec 3<>/root/say; exec phone /root/phone run --at 192.168.1.1:47474 <&3 >/root/heard'")
        heard('"awake"')

    with subtest("a phone pairs over the network"):
        uri = as_alice("${id}-link pair").strip()
        phone.succeed(f"phone /root/phone pair '{uri}' --at 192.168.1.1:47474")
        connect()
        assert tell("status")["devices"][0]["via"] == "home"

    def somebody():
        """A key that writes nothing"""
        machine.send_key("shift")

    def late(day):
        """Half past eleven on this day; whoever was there presses a last key"""
        machine.succeed(f"date -s '2027-01-{day:02} 23:30:00'")
        somebody()

    def question():
        line = phone.wait_until_succeeds("grep '\"state\":\"asks\"' /root/heard | tail -n 1 | grep .", timeout=90)
        return json.loads(line)["evening"]

    def in_terminal(command):
        as_alice(f"hyprctl dispatch 'hl.dsp.exec_cmd(\"foot {command}\")'")
        alice_until("hyprctl -j clients | grep -q foot")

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
        somebody()
        heard("Somebody is using it.", 20)

    with subtest("a window with a question keeps it on, and the open apps are not forgotten"):
        connect()
        in_terminal("${says}")
        # what works in a terminal is waited for; this one stands for an app that only asks something
        machine.sleep(5)
        machine.succeed("pkill -STOP -x foot")
        late(5)
        asked = question()
        assert asked["why"] == "terminal", asked
        machine.succeed("pkill -x sleep || true")
        says({"type": "evening_answer", "id": asked["id"], "off": True})
        heard('"state":"counts"')
        heard("wants to know something first.", 120)
        as_alice("systemctl --user is-active ${id}-session.service")
        machine.succeed("grep -q foot /home/alice/.local/state/${id}/session.json")
        machine.succeed("pkill -KILL -x foot")

    connected = "Connected to phone in a terminal."
    of_root = "A program of root is open in a terminal, it cannot be read."

    with subtest("a terminal keeps it on while something works in it, or an editor is open"):
        cases = [
            (["btop", "sleep infinity"], "nothing", "It sees nothing running, but it cannot see downloads."),
            (["bash ${copies}"], "terminal", "A program is still running in a terminal."),
            (["nano notes"], "nothing", "An editor is open in a terminal, maybe with unsaved text."),
            (["${ssh}"], "nothing", connected),
            (["${ofRoot}"], "nothing", of_root),
        ]
        for day, (commands, why, text) in enumerate(cases, 6):
            for command in commands:
                in_terminal(command)
            # longer than one has to rest
            machine.sleep(40)
            connect()
            late(day)
            asked = question()
            assert (asked["why"], asked["text"]) == (why, text), (commands, asked)
            machine.screenshot("terminal-" + commands[0].split()[0])
            says({"type": "evening_answer", "id": asked["id"], "off": False})
            machine.succeed("pkill -x foot")
            alice_until("tell evening | grep -q '\"plan\": null'")

    with subtest("after a yes over Tailscale it waits for the backup and turns off"):
        # these only stand there, and close with the rest
        for command in ["btop", "sleep infinity", "${ssh}", "${ofRoot}"]:
            in_terminal(command)
        machine.wait_until_succeeds("pgrep -x ssh")
        phone.wait_until_succeeds("pgrep -x sleep")
        # away from home, or where the network at home lets the two meet only there
        phone.succeed("ip addr add 100.101.102.103/32 dev eth1; ip route replace 192.168.1.1/32 dev eth1 src 100.101.102.103")
        machine.succeed("ip route add 100.101.102.103/32 dev eth1")
        connect()
        assert tell("status")["devices"][0]["via"] == "tailnet"
        machine.succeed("systemctl start --no-block ${id}-backup.service")
        machine.wait_until_succeeds("grep -q running /var/lib/${id}/backup/status.json")
        late(12)
        asked = question()
        assert asked["why"] == "backup" and asked["text"].endswith(f"{connected} {of_root}"), asked
        machine.screenshot("everything-open")
        says({"type": "evening_answer", "id": asked["id"], "off": True})
        heard('"state":"waits"')
        heard('"state":"counts"', 120)
        heard("The backup finished before.", 120)
        machine.wait_for_shutdown()
        heard('"ended"')
  '';
}
