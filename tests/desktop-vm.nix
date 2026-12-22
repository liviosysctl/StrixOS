# The desktop in a VM: log in through the login of Strix (Quickshell in cage), Hyprland starts as a UWSM session with the
# configuration of Strix and the shell on it, Super Return opens Ghostty, the window border has
# the color of the theme, `strix-theme set janus` changes it while Hyprland runs, the lock screen
# locks and takes the password, Search and the cheat sheet open, the session's theme moves on by
# itself and stays when kept, the theme picker opens and sets the machine's theme through polkit,
# Settings opens at a page. Everything of the shell that opens is opened and left with Escape.
# Screenshots of each; at the end they are compared with the references in shots/desktop
# (dev shots, see shots/README.md).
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
      ];

      users.users.alice = {
        isNormalUser = true;
        inherit password;
      };

      # A plain virtio GPU; Mesa renders in software
      virtualisation.qemu.options = [
        "-vga none"
        "-device virtio-gpu-pci,xres=1280,yres=800"
      ];
      # What the shell draws lies in this memory too, for want of a graphics card, and the test opens
      # everything it has
      virtualisation.memorySize = 6144;
      virtualisation.cores = 2;
      environment.sessionVariables.LIBGL_ALWAYS_SOFTWARE = "1";
      # A window that needs no graphics, to type into: Ghostty draws its effects in software here
      # and has no time for the keys
      environment.systemPackages = [ pkgs.foot ];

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
      };
    };

  extraPythonPackages = p: [ p.pillow ];

  testScript = ''
    from PIL import Image

    def border_colors(name):
        """Colors along the row through the middle of the screen, left edge first."""
        machine.screenshot(name)
        image = Image.open(machine.out_dir / f"{name}.png").convert("RGB")
        width, height = image.size
        return ["#%02x%02x%02x" % image.getpixel((x, height // 2)) for x in range(0, 60)]

    def near(a, b):
        """Hyprland blends the one-pixel border a little with its shadow"""
        pa = [int(a[i:i + 2], 16) for i in (1, 3, 5)]
        pb = [int(b[i:i + 2], 16) for i in (1, 3, 5)]
        return all(abs(x - y) <= 12 for x, y in zip(pa, pb))

    def expect_border(name, color):
        for _ in range(90):
            if any(near(c, color) for c in border_colors(name)):
                return
            machine.sleep(2)
        raise Exception(f"{name}: no {color} near the left edge: {border_colors(name)}")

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
        import json
        return json.loads(as_alice(f"${id}-theme session call {method} '{params}'"))

    def border_of(god):
        import json
        return json.loads(machine.succeed(f"${id}-theme show {god}"))["colors"]["border-active"]

    def as_alice(command):
        """Again until it works: Hyprland's socket may not answer in time while it renders in software"""
        return machine.wait_until_succeeds(f"runuser -u alice -- env {env} {command}", timeout=180)

    def alice_until(command, timeout=300):
        machine.wait_until_succeeds(f"runuser -u alice -- env {env} {command}", timeout=timeout)

    def into_search(words):
        """Again when it came out as "terrrrm": a key repeats when the machine stands still between
        pressing it and letting go"""
        for _ in range(5):
            machine.send_chars(words)
            machine.sleep(5)
            typed = as_alice("qs -c ${id} ipc call search text").strip()
            if typed in ("", words):
                return
            print(f"typed as {typed}")
            machine.send_key("ctrl-a")
            machine.send_key("backspace")
            machine.sleep(2)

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

    with subtest("the sidebar of GLaDOS and the Strix window open"):
        machine.send_key("meta_l-a")
        alice_until("qs -c ${id} ipc call assistant isOpen | grep -qx true", timeout=60)
        machine.sleep(3)
        machine.screenshot("assistant")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call assistant isOpen | grep -qx false", timeout=60)
        as_alice("${id}-app")
        alice_until("qs -c ${id} ipc call app isOpen | grep -qx true", timeout=60)
        machine.sleep(3)
        machine.screenshot("app")
        machine.send_key("meta_l-w")
        machine.sleep(2)

    with subtest("Aperture comes down from the top and goes up again"):
        machine.send_key("meta_l-pgup")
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

    with subtest("Search and the cheat sheet open"):
        machine.send_key("meta_l-spc")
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
        into_search("term")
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
        machine.send_key("meta_l-k")
        alice_until("qs -c ${id} ipc call cheatsheet isOpen | grep -qx true", timeout=300)
        alice_until("qs -c ${id} ipc call cheatsheet count | grep -qvx 0", timeout=300)
        machine.sleep(5)
        machine.screenshot("cheatsheet")
        machine.send_key("esc")

    with subtest("Super Return opens Ghostty, framed in Saturnus"):
        machine.send_key("meta_l-ret")
        alice_until("hyprctl -j clients | grep -q com.mitchellh.ghostty")
        machine.sleep(10)
        expect_border("saturnus", border_of("saturnus"))

    with subtest("Escape leaves everything that opens"):
        import shlex

        def shell(*call):
            return as_alice("qs -c ${id} ipc call " + " ".join(shlex.quote(c) for c in call)).strip()

        def is_open(name, wanted=True, seconds=30):
            for _ in range(seconds):
                if shell("front", "isOpen", name) == ("true" if wanted else "false"):
                    return True
                machine.sleep(1)
            return False

        def hears(name, seconds=60):
            """Whether it is really there and has the keys: drawn in software that takes a while"""
            for _ in range(seconds):
                if shell("front", "hears", name) == "true":
                    return True
                machine.sleep(1)
            return False

        def front(name, seconds=30):
            """Whether that stands in front of the windows, "" for nothing"""
            for _ in range(seconds):
                if shell("front", "current") == name:
                    return True
                machine.sleep(1)
            return False

        def who(picture):
            """Who has the keys, and a picture beside the log, which a failed build keeps"""
            import shutil
            print(as_alice("hyprctl activewindow"), as_alice("hyprctl clients"), as_alice("hyprctl layers"))
            machine.screenshot(picture)
            shutil.copy(machine.out_dir / f"{picture}.png", f"{picture}.png")

        def keys_back(after):
            """What is typed reaches the window from before, also with the pointer over the other"""
            line = after.replace(" ", "-")
            # More than once: drawn in software a surface takes its time to go
            for _ in range(5):
                machine.send_chars(line + "\n")
                machine.sleep(2)
                if machine.execute(f"grep -qx {line} /tmp/typed")[0] == 0:
                    return True
            who(f"no-keys-after-{line}")
            return False

        # Two windows: the terminal at the left with the pointer over it, and one with the keys that
        # only writes down what is typed
        typed = "hl.dsp.exec_cmd(\"foot -T typed sh -c 'stty -echo; cat > /tmp/typed'\")"
        as_alice("hyprctl dispatch " + shlex.quote(typed))
        alice_until("hyprctl -j clients | grep -q '\"title\": \"typed\"'", timeout=60)
        machine.sleep(2)
        as_alice("hyprctl dispatch " + shlex.quote("hl.dsp.cursor.move({ x = 300, y = 500 })"))
        as_alice("hyprctl dispatch " + shlex.quote('hl.dsp.focus({ window = "title:^typed" })'))
        as_alice("hyprctl dispatch " + shlex.quote("hl.dsp.cursor.move({ x = 300, y = 500 })"))
        machine.sleep(1)
        assert keys_back("nothing"), "the window does not take the keys to begin with"

        # The shell names them itself (Front), so a new one is tried without being written here
        surfaces = shell("front", "surfaces").splitlines()
        print("what opens:", surfaces)
        for name in ["search", "assistant", "clipboard", "notifications", "sound", "session", "overview", "theme picker"]:
            assert name in surfaces, f"{name} is not among {surfaces}"
        stuck = []
        for name in surfaces:
            shell("front", "open", name)
            if not is_open(name):
                stuck.append(f"{name} did not open")
                continue
            if not hears(name):
                stuck.append(f"{name} never had the keys")
            machine.sleep(1)
            steps = int(shell("front", "steps"))
            for _ in range(steps + 1):
                machine.send_key("esc")
                machine.sleep(1)
            if not is_open(name, False, 5) or not front("", 5):
                stuck.append(f"{name} stayed after {steps + 1} times Escape")
                who("stuck-" + name.replace(" ", "-"))
                shell("front", "close")
            elif not keys_back(name):
                stuck.append(f"{name} left the keys with another window")
        assert not stuck, stuck

        # A text that is typed goes first, then the surface; an open group of Search is a step too
        for name in ["search", "cheatsheet", "clipboard"]:
            shell("front", "open", name)
            assert hears(name), name
            machine.sleep(1)
            machine.send_chars("te")
            alice_until("qs -c ${id} ipc call front steps | grep -qx 1", timeout=60)
            machine.send_key("esc")
            alice_until("qs -c ${id} ipc call front steps | grep -qx 0", timeout=60)
            assert front(name, 1), f"{name} closed with its text"
            machine.send_key("esc")
            assert front(""), f"{name} stayed"

        # One at a time: what opens takes the place of what was there and keeps the keys when the
        # old one has faded, which Hyprland would give to the window behind
        for before, name in [("sound", "cheatsheet"), ("search", "sound"), ("clipboard", "notifications"), ("overview", "session")]:
            shell("front", "open", before)
            assert hears(before), before
            machine.sleep(1)
            shell("front", "open", name)
            assert front(name), f"{name} over {before}"
            assert shell("front", "isOpen", before) == "false", f"{before} stays under {name}"
            machine.sleep(3)
            assert hears(name, 10), f"{name} lost the keys to the window behind"
            machine.send_key("esc")
            assert front("", 10), f"{name} does not hear Escape after {before}"

        # What ends the session asks first, and Escape is a no
        shell("front", "open", "search")
        assert hears("search")
        machine.sleep(1)
        into_search("shut down")
        machine.send_key("ret")
        if not hears("session"):
            who("shut-down-not-asked")
            raise Exception(f"Search does not ask before it shuts down: {shell('front', 'current')}, {shell('search', 'text')}")
        machine.screenshot("shut-down-asks")
        machine.send_key("esc")
        machine.sleep(1)
        machine.send_key("esc")
        assert front("")

        # The password for more rights, asked for by a program of the session
        asks = "hl.dsp.exec_cmd(\"sh -c 'pkexec true; echo $? > /tmp/asked'\")"
        as_alice("hyprctl dispatch " + shlex.quote(asks))
        alice_until("hyprctl -j layers | grep -q ${id}-authenticate", timeout=60)
        machine.sleep(2)
        machine.screenshot("authenticate")
        machine.send_key("esc")
        machine.wait_for_file("/tmp/asked", timeout=60)
        assert machine.succeed("cat /tmp/asked").strip() != "0"
        machine.sleep(2)
        assert keys_back("password"), "the password window keeps the keys"
        machine.send_key("ctrl-d")
        alice_until("hyprctl -j clients | { ! grep -q '\"title\": \"typed\"'; }", timeout=60)

    with subtest("a theme switch reaches the running desktop"):
        print(machine.succeed("${id}-theme set janus"))
        border = border_of("janus")
        try:
            machine.wait_until_succeeds(
                f"runuser -u alice -- env {env} hyprctl -j getoption general:col.active_border | grep -qi {border.lstrip('#')}",
                timeout=600,
            )
        except Exception:
            print(as_alice("hyprctl -j getoption general:col.active_border"))
            print(machine.execute(f"cat {run}/${id}/theme/hyprland.lua")[1])
            print(machine.execute("journalctl -b --no-pager _UID=$(id -u alice) -t strix-theme -t ${id}-theme-reload | tail -n 30")[1])
            print(machine.execute("journalctl -b --no-pager --user-unit ${id}-theme-session | tail -n 30")[1])
            raise
        expect_border("janus", border)

    with subtest("the session's theme moves on and stays when kept"):
        machine.wait_for_unit("${id}-theme-session.service", "alice")
        state = session("state")
        assert state["theme"] == "janus", state
        assert state["system"] == "janus:dark", state
        state = session("next")
        god = state["theme"]
        assert god != "janus", state
        print(f"the session moved on to {god}")
        expect_border(f"next-{god}", border_of(god))
        machine.succeed("${id}-theme current | grep -x janus:dark")
        state = session("keep", '{"keep": true}')
        assert state["keep"], state
        machine.succeed("grep -q true /home/alice/.local/state/${id}/theme-session.json")

    with subtest("the theme picker opens and sets the machine's theme"):
        machine.send_key("meta_l-g")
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
        expect_border("mars", border_of("mars"))
        # Any other pkexec still asks
        machine.fail("runuser -u alice -- pkexec --disable-internal-agent true")

    with subtest("Settings opens at a page"):
        as_alice("${id}-settings hotkeys")
        alice_until("qs -c ${id} ipc call settings page | grep -qx hotkeys", timeout=120)
        machine.sleep(5)
        machine.screenshot("settings-hotkeys")
        as_alice("${id}-settings themes repositories")
        alice_until("qs -c ${id} ipc call settings page | grep -qx themes", timeout=300)
        machine.sleep(5)
        machine.screenshot("settings-themes")
        assert as_alice("qs -c ${id} ipc call settings repositories").strip() == "0"
        # The row that was asked for is found on the page
        alice_until("qs -c ${id} ipc call settings row | grep -qx repositories", timeout=300)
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
