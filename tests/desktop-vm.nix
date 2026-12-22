# The desktop in a VM: log in through the login of Strix (Quickshell in cage), Hyprland starts as a UWSM session with the
# configuration of Strix and the shell on it, Super Return opens Ghostty, the window border has
# the color of the theme, `strix-theme set janus` changes it while Hyprland runs, the lock screen
# locks and takes the password, Search and the cheat sheet open, the session's theme moves on by
# itself and stays when kept, the theme picker opens and sets the machine's theme through polkit,
# Settings opens at a page and a row and stores a default app. At the end no service of the
# session may have failed or been started again, and the shell's QML may have logged no mistake.
# Screenshots of each step; those with a reference in shots/desktop are compared with it at the
# end (dev shots, see shots/README.md).
# Keys come from shell/menu.toml, colors from the theme shown, and the shell itself says (ipc) what
# is open, so new words, symbols or keys do not break the test.
#
#   nix build .#tests.desktop -L
#
# Not part of nix flake check: Hyprland renders in software here (minutes without KVM).
{ self, pkgs }:

let
  branding = import ../branding.nix;
  inherit (branding) id;
  password = "strix-test";
  dev = pkgs.callPackage ../packages/dev { };
  references = ./shots/desktop;

  # "1843 MB free; quickshell 593, Hyprland 437": memory of the programs in MB, shared parts split
  # between those who share them (PSS)
  memory = pkgs.writeShellScript "memory" ''
    awk '/^MemAvailable/ { printf "%d MB free;", $2 / 1024 }' /proc/meminfo
    for process in /proc/[0-9]*; do
      awk -v name="$(tr '\0' '\n' <$process/cmdline | sed -n '1{s|.*/||;p;q}')" '/^(Pss|SwapPss):/ { kb += $2 } END { if (kb) print int(kb / 1024), name }' \
        $process/smaps_rollup
    done 2>/dev/null | sort -rn | head -n 5 | awk '{ printf "%s %s %d", (NR > 1 ? "," : ""), $2, $1 }'
  '';
in
pkgs.testers.runNixOSTest {
  name = "${id}-desktop";

  # The modules set nixpkgs.config (unfree apps from apps.json), so the nodes get their own pkgs
  node.pkgsReadOnly = false;
  node.specialArgs = {
    distroFlake = self;
    inherit (self.lib) version;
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
        ../modules/apps/prompt.nix
        # Compressed swap and what the shell gives back, as on a real machine
        ../modules/hardware/memory.nix
      ];

      users.users.alice = {
        isNormalUser = true;
        inherit password;
      };

      # A plain virtio GPU; Mesa renders in software
      virtualisation.qemu.options = [
        "-vga none"
        "-device virtio-gpu-pci,xres=1920,yres=1080"
      ];
      virtualisation.memorySize = 3072;
      virtualisation.cores = 2;
      environment.sessionVariables.LIBGL_ALWAYS_SOFTWARE = "1";

      # Software rendering without KVM: Hyprland needs far longer than the 30 seconds UWSM waits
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
        # No change by itself during the test; "next" moves it on
        desktop.themeCycle = "86400s";
        # Nothing in front of what the test opens
        desktop.welcome = false;
        # hyprland.lua takes the largest size a screen offers. QEMU's offers 5120x2160 whatever
        # xres says, and without a graphics card every picture of that size (44 MB, several for each
        # window and each program) lies in the memory of the VM and is drawn by its processor
        desktop.extraConfig = ''
          hl.monitor({ output = "Virtual-1", mode = "1920x1080", position = "auto", scale = 1 })
        '';
      };
    };

  extraPythonPackages = p: [ p.pillow ];

  testScript = ''
    import json
    import tomllib

    from PIL import Image

    with open("${../shell/menu.toml}", "rb") as file:
        menu = tomllib.load(file)
    keys = {entry["id"]: entry["keys"] for entry in menu["action"] + menu["binding"] if entry.get("keys")}

    def press(entry):
        """The key the cheat sheet gives an entry of shell/menu.toml: a key may move, its id stays"""
        names = {"Super": "meta_l", "Return": "ret", "Space": "spc", "PageUp": "pgup"}
        machine.send_key("-".join(names.get(key, key.lower()) for key in keys[entry].split()))

    def memory(when):
        """What is left of the VM's memory and who holds the most: when it runs out, the log says why"""
        print(f"memory {when}: {machine.succeed('${memory}')}")

    machine.start()
    machine.wait_for_unit("greetd.service")

    greeter = "runuser -u greeter -- env XDG_RUNTIME_DIR=/run/user/$(id -u greeter) qs -c ${id}-greeter ipc --any-display call greeter"

    with subtest("log in through the login of Strix"):
        try:
            machine.wait_until_succeeds(f"{greeter} ready | grep -qx true", timeout=600)
        except Exception:
            import shutil
            machine.screenshot("greeter-stuck")
            shutil.copy(machine.out_dir / "greeter-stuck.png", "greeter-stuck.png")
            for call in ["ready", "state", "error"]:
                print(call, machine.execute(f"{greeter} {call} 2>&1"))
            print(machine.execute("runuser -u greeter -- env XDG_RUNTIME_DIR=/run/user/$(id -u greeter) qs list --all 2>&1"))
            print(machine.execute("runuser -u greeter -- env XDG_RUNTIME_DIR=/run/user/$(id -u greeter) qs log -c ${id}-greeter 2>&1 | tail -n 40"))
            print(machine.execute("journalctl -b --no-pager -t ${id}-greeter | grep -v -e EGL -e GLES -e MESA -e radv | tail -n 40")[1])
            raise
        machine.sleep(5)
        machine.screenshot("greeter")
        # A wrong password is refused
        machine.send_chars("alice\n")
        machine.send_chars("wrong\n")
        machine.wait_until_succeeds(f"{greeter} error | grep -q Wrong", timeout=300)
        machine.screenshot("greeter-wrong")
        machine.wait_until_succeeds(f"{greeter} ready | grep -qx true", timeout=120)
        machine.send_chars("${password}\n")
        machine.wait_until_succeeds("test -s /var/lib/${id}-greeter/last-user", timeout=300)
        machine.succeed("grep -x alice /var/lib/${id}-greeter/last-user")

    run = "/run/user/$(id -u alice)"
    env = f"-u DISPLAY XDG_RUNTIME_DIR={run} WAYLAND_DISPLAY=wayland-1 HYPRLAND_INSTANCE_SIGNATURE=$(ls {run}/hypr | head -n1) SESSION_SOCKET={run}/${id}/theme.sock"

    def session(method, params="{}"):
        return json.loads(as_alice(f"${id}-theme session call {method} '{params}'"))

    def shown():
        """The theme the session shows, as theme:variant"""
        state = session("state")
        return f"{state['theme']}:{state['variant']}"

    def border_of(theme):
        return json.loads(machine.succeed(f"${id}-theme show {theme}"))["colors"]["border-active"]

    def expect_border(name):
        """The window in front is framed in the active border of the theme the session shows.
        Hyprland reads that color as sRGB and writes it with a plain gamma of 2.2, which moves dark
        values by up to 9 of 255: #c8102e of Saturnus is #c71732 on the screen."""
        for _ in range(90):
            color = border_of(shown())
            window = json.loads(as_alice("hyprctl -j activewindow"))
            machine.screenshot(name)
            # The border is the one pixel around the window
            where = (window["at"][0] - 1, window["at"][1] + window["size"][1] // 2)
            found = "#%02x%02x%02x" % Image.open(machine.out_dir / f"{name}.png").convert("RGB").getpixel(where)
            if all(abs(int(color[i:i + 2], 16) - int(found[i:i + 2], 16)) <= 10 for i in (1, 3, 5)):
                print(f"{name}: the border of {window['class']} is {found}, the theme says {color}")
                return
            machine.sleep(2)
        raise Exception(f"{name}: the border of {window['class']} at {where} is {found}, the theme {shown()} says {color}")

    def as_alice(command):
        """Again until it works: Hyprland's socket may not answer in time while it renders in software"""
        return machine.wait_until_succeeds(f"runuser -u alice -- env {env} {command}", timeout=180)

    def alice_until(command, timeout=300):
        machine.wait_until_succeeds(f"runuser -u alice -- env {env} {command}", timeout=timeout)

    def hyprland_log():
        print(machine.execute(f"runuser -u alice -- env {env} qs -c ${id} ipc show 2>&1")[1])
        print(machine.execute(f"runuser -u alice -- env {env} qs list --all 2>&1")[1])
        print(machine.execute(f"tail -n 80 {run}/hypr/*/hyprland.log")[1])
        print(machine.execute("journalctl -b --no-pager -n 80 _UID=$(id -u alice)")[1])

    with subtest("Hyprland reads the configuration of Strix"):
        try:
            machine.wait_until_succeeds(f"ls {run}/hypr/*/.socket.sock", timeout=300)
            alice_until("hyprctl version", timeout=900)
        except Exception:
            hyprland_log()
            raise
        config = as_alice("hyprctl -j getoption general:gaps_out")
        print(config)
        # gaps_out of shell/hypr/hyprland.lua
        assert '"8 8 8 8"' in config, config
        binds = as_alice("hyprctl -j binds")
        assert binds.count('"description"') >= 50, binds[:500]
        print(as_alice("hyprctl -j getoption general:col.active_border"))
        errors = as_alice("hyprctl configerrors").strip()
        assert not errors, errors

    with subtest("the shell runs: wallpaper, bar, its IPC targets"):
        machine.wait_for_unit("${id}-shell.service", "alice")
        try:
            alice_until("qs -c ${id} ipc show | grep -q 'target lock'", timeout=180)
        except Exception:
            hyprland_log()
            raise
        targets = as_alice("qs -c ${id} ipc show")
        print(targets)
        for target in ["bar", "lock", "search", "cheatsheet", "notifications", "assistant", "app"]:
            assert f"target {target}" in targets, target
        machine.wait_for_unit("${id}-search.service", "alice")
        machine.sleep(10)
        machine.screenshot("desktop")
        image = Image.open(machine.out_dir / "desktop.png").convert("RGB")
        colors = len(image.getcolors(1 << 24) or [])
        assert colors > 200, f"the screen has {colors} colors, the wallpaper is missing"
        # What the desktop starts with: a plate of the first album, the theme is that plate's
        first = session("state")
        assert first["album"] and first["plate"], first
        memory("with the shell")

    with subtest("the session came up whole"):
        # The look for a newer version needs /etc/nixos, which the VM does not have
        failed = as_alice("systemctl --user --failed --plain --no-legend").splitlines()
        assert not [unit for unit in failed if not unit.startswith("${id}-update-check")], failed
        # The terminal's settings are the person's own, no link into /etc
        machine.succeed("runuser -u alice -- test -w /home/alice/.config/ghostty/config")

    with subtest("the sidebar of GLaDOS and the Strix window open"):
        press("assistant")
        alice_until("qs -c ${id} ipc call assistant isOpen | grep -qx true", timeout=60)
        machine.sleep(3)
        machine.screenshot("assistant")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call assistant isOpen | grep -qx false", timeout=60)
        as_alice("${id}-app")
        alice_until("qs -c ${id} ipc call app isOpen | grep -qx true", timeout=60)
        machine.sleep(3)
        machine.screenshot("app")
        press("close-window")
        alice_until("qs -c ${id} ipc call app isOpen | grep -qx false", timeout=60)

    with subtest("Aperture comes down from the top and goes up again"):
        press("aperture")
        alice_until("qs -c ${id} ipc call aperture isOpen | grep -qx true", timeout=60)
        machine.sleep(2)
        machine.screenshot("aperture")
        # Super Alt 2 opens the second tile as its detail; Escape closes it, then Aperture
        machine.send_key("meta_l-alt-2")
        machine.sleep(2)
        machine.screenshot("aperture-detail")
        machine.send_key("esc")
        # GLaDOS arranges a tile (desktop_arrange writes the file with a mark): the to-dos go to the
        # top left and grow, the others make room
        machine.sleep(1)
        import base64
        grid = base64.b64encode(b'{"tiles":{"todos":{"x":0,"y":0,"w":6,"h":3}},"hidden":[],"moved":"todos"}').decode()
        target = "/home/alice/.config/${id}/aperture-grid.json"
        machine.succeed(f"echo {grid} | base64 -d > {target}.tmp && chown alice {target}.tmp && mv {target}.tmp {target}")
        machine.sleep(2)
        machine.screenshot("aperture-arranged")
        machine.sleep(1)
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call aperture isOpen | grep -qx false", timeout=60)
        memory("after Aperture")

    with subtest("Search and the cheat sheet open"):
        press("search")
        try:
            alice_until("qs -c ${id} ipc call search ready | grep -qx true", timeout=300)
        except Exception:
            machine.screenshot("search-stuck")
            for call in ["isOpen", "ready", "text"]:
                print(call, machine.execute(f"runuser -u alice -- env {env} qs -c ${id} ipc call search {call} 2>&1"))
            print(machine.execute(f"runuser -u alice -- env {env} hyprctl -j activewindow 2>&1")[1])
            print(machine.execute(f"runuser -u alice -- env {env} hyprctl -j layers 2>&1")[1][:3000])
            raise
        machine.sleep(3)
        machine.screenshot("search")
        machine.send_chars("term")
        try:
            alice_until("qs -c ${id} ipc call search text | grep -qx term", timeout=120)
        except Exception:
            import shutil
            machine.screenshot("search-typed")
            shutil.copy(machine.out_dir / "search-typed.png", "search-typed.png")
            for call in ["isOpen", "ready", "text"]:
                print(call, machine.execute(f"runuser -u alice -- env {env} qs -c ${id} ipc call search {call} 2>&1"))
            print(machine.execute(f"runuser -u alice -- env {env} hyprctl -j activewindow 2>&1")[1])
            print(machine.execute(f"runuser -u alice -- env {env} hyprctl -j layers 2>&1")[1][:4000])
            print(machine.execute(f"runuser -u alice -- env {env} hyprctl -j devices 2>&1")[1][:2000])
            raise
        machine.sleep(5)
        machine.screenshot("search-term")
        machine.send_key("esc")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call search isOpen | grep -qx false", timeout=300)
        press("all-hotkeys")
        alice_until("qs -c ${id} ipc call cheatsheet isOpen | grep -qx true", timeout=300)
        alice_until("qs -c ${id} ipc call cheatsheet count | grep -qvx 0", timeout=300)
        machine.sleep(5)
        machine.screenshot("cheatsheet")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call cheatsheet isOpen | grep -qx false", timeout=60)

    with subtest("Super Return opens Ghostty, framed in the color of the theme"):
        press("terminal")
        alice_until("hyprctl -j clients | grep -q com.mitchellh.ghostty")
        machine.sleep(10)
        expect_border("terminal")
        # A shell runs in it and takes the keys
        machine.send_chars("touch typed\n")
        machine.wait_for_file("/home/alice/typed", timeout=60)
        # Every press opens a window, not every second one
        for _ in range(5):
            press("terminal")
            alice_until("hyprctl clients | grep -c 'class: com.mitchellh.ghostty' | grep -qx 2", timeout=30)
            press("close-window")
            alice_until("hyprctl clients | grep -c 'class: com.mitchellh.ghostty' | grep -qx 1", timeout=30)
        memory("with a terminal")

    with subtest("a theme switch reaches the running desktop"):
        print(machine.succeed("${id}-theme set janus"))
        color = border_of("janus").lstrip("#")
        try:
            machine.wait_until_succeeds(
                f"runuser -u alice -- env {env} hyprctl -j getoption general:col.active_border | grep -qi {color}",
                timeout=600,
            )
        except Exception:
            print(as_alice("hyprctl -j getoption general:col.active_border"))
            print(machine.execute(f"cat {run}/${id}/theme/hyprland.lua")[1])
            print(machine.execute("journalctl -b --no-pager _UID=$(id -u alice) -t strix-theme -t ${id}-theme-reload | tail -n 30")[1])
            print(machine.execute("journalctl -b --no-pager --user-unit ${id}-theme-session | tail -n 30")[1])
            raise
        assert shown() == "janus:dark", shown()
        expect_border("janus")

    with subtest("the session's theme moves on and stays when kept"):
        machine.wait_for_unit("${id}-theme-session.service", "alice")
        state = session("state")
        assert state["theme"] == "janus", state
        assert state["system"] == "janus:dark", state
        state = session("next")
        god = state["theme"]
        assert god != "janus", state
        print(f"the session moved on to {god}")
        expect_border("next")
        machine.succeed("${id}-theme current | grep -x janus:dark")
        state = session("keep", '{"keep": true}')
        assert state["keep"], state
        machine.succeed("grep -q true /home/alice/.local/state/${id}/theme-session.json")

    with subtest("the album the desktop started with turns its plates"):
        state = session("plate", json.dumps({key: first[key] for key in ("album", "plate")}))
        assert [state[key] for key in ("album", "plate", "theme")] == [first[key] for key in ("album", "plate", "theme")], state
        expect_border("plate")
        state = session("next")
        assert state["album"] == first["album"] and state["plate"] != first["plate"], state
        expect_border("next-plate")
        memory("after the themes")

    with subtest("the theme picker opens and sets the machine's theme"):
        press("theme-picker")
        alice_until("qs -c ${id} ipc call theme ready | grep -qx true", timeout=300)
        machine.sleep(3)
        machine.screenshot("picker")
        before = as_alice("qs -c ${id} ipc call theme shown").strip()
        machine.send_key("right")
        alice_until(f"qs -c ${id} ipc call theme shown | grep -vqx {before}", timeout=300)
        machine.sleep(3)
        machine.screenshot("picker-next")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call theme isOpen | grep -qx false", timeout=300)
        # The choice by hand goes through pkexec and the polkit rule, without a password
        state = session("set", '{"theme": "mars"}')
        assert state["theme"] == "mars", state
        machine.succeed("${id}-theme current | grep -x mars:dark")
        expect_border("mars")
        memory("after the picker")
        # Any other pkexec still asks
        machine.fail("runuser -u alice -- pkexec --disable-internal-agent true")

    with subtest("Settings opens at a page"):
        as_alice("${id}-settings hotkeys")
        alice_until("qs -c ${id} ipc call settings page | grep -qx hotkeys", timeout=120)
        machine.sleep(5)
        machine.screenshot("settings-hotkeys")
        as_alice("${id}-settings themes repositories")
        alice_until("qs -c ${id} ipc call settings page | grep -qx themes", timeout=300)
        assert as_alice("qs -c ${id} ipc call settings repositories").strip() == "0"
        # The row that was asked for, the last of its page, is in sight and stays there
        alice_until("qs -c ${id} ipc call settings row | grep -qx repositories", timeout=300)
        machine.sleep(5)
        machine.screenshot("settings-themes")
        assert as_alice("qs -c ${id} ipc call settings row").strip() == "repositories"
        memory("with Settings")
        # A default app chosen in Settings is stored, and History notes it
        as_alice("${id}-defaults set images org.gnome.Loupe.desktop")
        alice_until("${id}-history list | grep -q Loupe", timeout=60)
        # Escape closes the window where there is no page to go back to
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call settings isOpen | grep -qx false", timeout=300)

    with subtest("the lock screen locks and takes the password"):
        as_alice("qs -c ${id} ipc call lock lock")
        # Locked for the compositor, and the password field takes keys
        alice_until("qs -c ${id} ipc call lock ready | grep -qx true", timeout=300)
        machine.sleep(5)
        machine.screenshot("lock")
        machine.send_chars("wrong\n")
        alice_until("qs -c ${id} ipc call lock error | grep -q Wrong", timeout=300)
        machine.succeed("journalctl -b | grep -q 'strix-lock.*authentication failure'")
        machine.sleep(3)
        machine.screenshot("lock-wrong")
        assert "true" in as_alice("qs -c ${id} ipc call lock locked")
        alice_until("qs -c ${id} ipc call lock ready | grep -qx true", timeout=120)
        machine.send_chars("${password}\n")
        alice_until("qs -c ${id} ipc call lock locked | grep -qx false", timeout=300)
        memory("after the lock screen")

    with subtest("nothing fell over on the way"):
        for unit in ["shell", "search", "theme-session"]:
            restarts = as_alice(f"systemctl --user show ${id}-{unit}.service -p NRestarts --value").strip()
            assert restarts == "0", f"${id}-{unit} was started again {restarts} times"
        machine.fail("coredumpctl --no-pager list")
        # The shell goes on after a mistake in its QML and only says so
        said = machine.succeed("journalctl -b --no-pager -o cat _UID=$(id -u alice)").splitlines()
        mistakes = [line for line in said if any(word in line for word in ["TypeError", "ReferenceError", "Unable to assign", "Cannot assign"])]
        assert not mistakes, "\n".join(mistakes)

    with subtest("the screens look as they did"):
        import subprocess
        compared = subprocess.run(
            ["${dev}/bin/dev", "shots", "compare", "${references}", str(machine.out_dir), str(machine.out_dir)],
            capture_output=True, text=True,
        )
        print(compared.stdout + compared.stderr)
        assert compared.returncode == 0, "a screen looks different than its reference: see the -diff.png files in the result"
  '';
}
