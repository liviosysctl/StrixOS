# A server in a VM: systemd-networkd instead of NetworkManager, SSH only with a key (for the user
# and for root), the terminal of the desktop without its theme engine, an activation that goes
# back by itself unless confirmed, and how much memory it takes when idle (printed, to compare
# between commits).
#
#   nix build .#tests.server -L
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  keys = import "${pkgs.path}/nixos/tests/ssh-keys.nix" pkgs;
  # -n: ssh would read the input of the shell the test driver talks to, and its next answer is lost
  ssh = "ssh -n -i /root/key -o StrictHostKeyChecking=no -o BatchMode=yes";
in
pkgs.testers.runNixOSTest {
  name = "${id}-server";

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
        self.nixosModules.server
      ]
      ++ (import ../modules/server/targets { nixpkgs = pkgs.path; }).bare-metal;

      ${id} = {
        server.target = "bare-metal";
        server.authorizedKeys = [ keys.snakeOilPublicKey ];
        user.name = "alice";
        # The VM has its own disk, the layout is not used
        storage.enable = false;
      };

      # Test VMs leave out switch-to-configuration, the activation needs it
      system.switch.enable = true;

      system.stateVersion = lib.trivial.release;
    };

  testScript = ''
    machine.wait_for_unit("multi-user.target")
    machine.succeed("install -m 600 ${keys.snakeOilPrivateKey} /root/key")

    with subtest("the network without NetworkManager"):
        machine.succeed("systemctl is-active systemd-networkd")
        machine.fail("systemctl is-active NetworkManager")

    with subtest("SSH only with a key, for the user and for root"):
        machine.wait_for_unit("sshd.socket")
        machine.succeed("${ssh} root@localhost true")
        machine.succeed("${ssh} alice@localhost true")
        machine.fail("ssh -n -o StrictHostKeyChecking=no -o BatchMode=yes -o PreferredAuthentications=password alice@localhost true")
        machine.succeed("${ssh} alice@localhost sudo -n true")

    with subtest("the terminal of the desktop, without its theme engine"):
        machine.fail("systemctl cat ${id}-theme.service")
        machine.succeed("${ssh} alice@localhost 'echo $SHELL' | grep -q zsh")
        # The prompt of shell/terminal names the host over SSH
        machine.succeed("${ssh} -tt alice@localhost 'TERM=xterm-256color zsh -i -c \"_moon_precmd; print -P \\$PROMPT\"' | grep -q machine")
        machine.succeed("${ssh} alice@localhost fastfetch --pipe | grep -q Kernel")

    with subtest("an activation goes back unless it is confirmed"):
        system = machine.succeed("readlink -f /run/current-system").strip()
        machine.succeed(f"${id}-activate {system} --mode test --confirm 5")
        machine.wait_until_succeeds("${id}-activate status | grep -q '^rolled-back: no confirmation'", timeout=60)
        machine.succeed(f"${id}-activate {system} --mode test --confirm 60")
        machine.succeed("${ssh} root@localhost ${id}-activate confirm")
        machine.succeed("${id}-activate status | grep -qx confirmed")

    with subtest("cheap when idle"):
        machine.fail("systemctl is-active systemd-oomd")
        machine.succeed("sysctl -n net.ipv4.tcp_congestion_control | grep -x bbr")
        machine.succeed("sysctl -n kernel.nmi_watchdog | grep -x 0")
        machine.fail("command -v nixos-rebuild")

    with subtest("memory when idle"):
        machine.succeed("sleep 20")
        print(machine.succeed("free -m"))
        print(machine.succeed("systemctl list-units --type=service --state=running --no-legend --plain"))
        print(machine.succeed("ps -eo rss=,comm= --sort=-rss | head -15"))
        print(machine.succeed("systemctl list-timers --no-legend --plain"))
  '';
}
