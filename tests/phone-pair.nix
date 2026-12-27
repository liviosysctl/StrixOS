# The desktop and a phone in two VMs on one network, for the tests that need both ends
# (phone-vm.nix, unlock-vm.nix). The phone is packages/link/examples/phone.rs: it speaks as the app
# does, without a screen. The script begins with the desktop logged in and the phone paired; the
# test goes on from there.
{ self, pkgs }:
{
  name,
  # What the desktop has besides
  machine,
  script,
}:

let
  branding = import ../branding.nix;
  inherit (branding) id;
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
in
pkgs.testers.runNixOSTest {
  name = "${id}-${name}";

  # The modules set nixpkgs.config (unfree apps from apps.json), so the nodes get their own pkgs
  node.pkgsReadOnly = false;
  node.specialArgs = {
    distroFlake = self;
    inherit (self.lib) version;
  };

  nodes.phone = {
    environment.systemPackages = [ phone ];
  };

  nodes.machine =
    { ... }:
    {
      imports = [
        machine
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
        tell
      ];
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

    def log_in(again=False):
        """The login remembers who was there last, and asks only for the password then"""
        machine.wait_until_succeeds(f"{greeter} ready | grep -qx true", timeout=600)
        machine.sleep(3)
        if not again:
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

    def connect(flags=""):
        """The phone goes with everything it does into a unit of its own; what it hears is a file"""
        phone.succeed("systemctl stop phone || true; rm -f /root/say /root/heard; mkfifo /root/say")
        phone.succeed(f"systemd-run --collect --unit=phone --setenv=PATH=$PATH sh -c 'exec 3<>/root/say; exec phone /root/phone run --at 192.168.1.1:47474 {flags} <&3 >/root/heard'")
        heard('"awake"')

    log_in()

    with subtest("a phone pairs over the network"):
        uri = as_alice("${id}-link pair").strip()
        phone.succeed(f"phone /root/phone pair '{uri}' --at 192.168.1.1:47474")
        connect()
        assert tell("status")["devices"][0]["via"] == "home"

  ''
  + script;
}
