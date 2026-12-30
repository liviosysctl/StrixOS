# The desktop in a VM: log in through the login of Strix (Quickshell in cage), Hyprland starts as a UWSM session with the
# configuration of Strix and the shell on it, Super Return opens Ghostty, Super E opens Files, which
# also shows a file for another program and asks where to save for one, the window border has
# the color of the theme, `strix-theme set nocturne:light` changes it while Hyprland runs, the lock screen
# locks and takes the password, Search and the cheat sheet open, the session's theme moves on by
# itself and stays when kept, the theme picker opens and sets the machine's theme through polkit,
# Settings opens at a page and a row and stores a default app. At the end no service of the
# session may have failed or been started again, and the shell's QML may have logged no mistake.
# Then the shell is made to fall over behind the lock screen: it comes back locked.
#
# That is the part `desktop`. The part `escape` runs beside it on a machine of its own: everything of
# the shell that opens is opened and left with Escape, and nothing may have fallen over there either.
#
# A test waits for what it means and for no number of seconds: `soon` and `alice_until` for a word of
# the shell, `picture` until nothing moves. A pause stays only where something must not happen.
# Screenshots of each step. One with a reference in shots/desktop is compared with it at the end
# (dev shots); none has one now, and the test says so: how the screens look it does not check
# (shots/README.md has the reason).
# Keys come from shell/menu.toml, colors from the theme shown, and the shell itself says (ipc) what
# is open, so new words, symbols or keys do not break the test.
#
#   nix build .#tests.desktop -L           both
#   nix build .#tests.desktop-escape -L    one of them; the other is desktop-look
#
# Not part of nix flake check: Hyprland renders in software here (minutes without KVM).
{
  self,
  pkgs,
  part,
}:

let
  inherit (pkgs) lib;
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

  # Asks the portal where to save draft.txt, as a program does, and prints what it gets. It has to stay:
  # the portal drops the question of a program that is gone
  asks = pkgs.writeText "asks.js" ''
    const { Gio, GLib } = imports.gi;
    const bus = Gio.DBus.session, loop = new GLib.MainLoop(null, false);
    const me = bus.get_unique_name().slice(1).replaceAll('.', '_');
    bus.signal_subscribe(null, 'org.freedesktop.portal.Request', 'Response',
      '/org/freedesktop/portal/desktop/request/' + me + '/asks', null, 0,
      (...a) => { print(JSON.stringify(a[5].recursiveUnpack())); loop.quit(); });
    bus.call_sync('org.freedesktop.portal.Desktop', '/org/freedesktop/portal/desktop',
      'org.freedesktop.portal.FileChooser', 'SaveFile', new GLib.Variant('(ssa{sv})', ["", 'Save the draft', {
        handle_token: new GLib.Variant('s', 'asks'),
        current_name: new GLib.Variant('s', 'draft.txt'),
        current_folder: new GLib.Variant('ay', new TextEncoder().encode('/home/alice/Letters\0')),
      }]), null, 0, -1, null);
    loop.run();
  '';

  # What both machines begin with: the login, the session, the shell
  begin = ''
    import tomllib

    from PIL import Image

    with open("${../shell/menu.toml}", "rb") as file:
        menu = tomllib.load(file)
    keys = {entry["id"]: entry["keys"] for entry in menu["action"] + menu["binding"] if entry.get("keys")}

    def press(entry):
        """The key the cheat sheet gives an entry of shell/menu.toml: a key may move, its id stays"""
        names = {"Super": "meta_l", "Return": "ret", "Space": "spc", "PageUp": "pgup"}
        machine.send_key("-".join(names.get(key, key.lower()) for key in keys[entry].split()))

    def soon(command, seconds):
        """Whether it comes true in this time. Looked at ten times a second inside the machine: the driver itself only looks
        once a second, and there are hundreds of such looks here"""
        look = shlex.quote(f"until {command}; do sleep 0.1; done")
        return machine.execute(f"timeout {seconds} sh -c {look} >/dev/null 2>&1", timeout=seconds + 60)[0] == 0

    def picture(name, at_most=6):
        """A screenshot once nothing moves on the screen any more"""
        before = None
        end = time.time() + at_most
        while True:
            machine.screenshot(name)
            now = Image.open(machine.out_dir / f"{name}.png").convert("RGB").tobytes()
            if now == before or time.time() > end:
                return
            before = now
            time.sleep(0.2)

    def memory(when):
        """What is left of the VM's memory and who holds the most: when it runs out, the log says why"""
        print(f"memory {when}: {machine.succeed('${memory}')}")

    machine.start()
    # The desktop darkens its picture with the hour: at night too few colors are left to count
    machine.succeed("date -s 15:00")
    machine.wait_for_unit("greetd.service")

    greeter = "runuser -u greeter -- env XDG_RUNTIME_DIR=/run/user/$(id -u greeter) qs -c ${id}-greeter ipc --any-display call greeter"

    with step("log in through the login of Strix"):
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
        picture("greeter")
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
        """The border of the window in focus, and the one of the others: the ground of the theme"""
        colors = json.loads(machine.succeed(f"${id}-theme show {theme}"))["colors"]
        return colors["text-faint"], colors["background"]

    def holds(option, color):
        return color.lstrip("#") in as_alice(f"hyprctl -j getoption general:col.{option}").lower()

    def expect_border(name):
        """The window in front has an edge in the faint text of the theme the session shows, so
        it is found at a glance. The themes share it, so the compositor also has
        to hold the ground of this one for the other windows. On the screen Hyprland writes the color
        with a plain gamma of 2.2, which moves dark values by up to 9 of 255."""
        for _ in range(90):
            color, ground = border_of(shown())
            window = json.loads(as_alice("hyprctl -j activewindow"))
            machine.screenshot(name)
            # The border is the one pixel around the window
            where = (window["at"][0] - 1, window["at"][1] + window["size"][1] // 2)
            found = "#%02x%02x%02x" % Image.open(machine.out_dir / f"{name}.png").convert("RGB").getpixel(where)
            held = holds("active_border", color) and holds("inactive_border", ground)
            if held and all(abs(int(color[i:i + 2], 16) - int(found[i:i + 2], 16)) <= 10 for i in (1, 3, 5)):
                print(f"{name}: the border of {window['class']} is {found}, the theme says {color}")
                return
            machine.sleep(2)
        raise Exception(f"{name}: the border of {window['class']} at {where} is {found}, the theme {shown()} says {color}")

    def as_alice(command):
        """Again until it works: Hyprland's socket may not answer in time while it renders in software"""
        return machine.wait_until_succeeds(f"runuser -u alice -- env {env} {command}", timeout=180)

    def alice_until(command, timeout=300):
        assert soon(f"runuser -u alice -- env {env} {command}", timeout), f"never in {timeout} s: {command}"

    def into_search(words):
        """Again when it came out as "terrrrm": a key repeats when the machine stands still between
        pressing it and letting go"""
        for _ in range(5):
            machine.send_chars(words)
            if soon(f"runuser -u alice -- env {env} qs -c ${id} ipc call search text | grep -qx {shlex.quote(words)}", 5):
                return
            typed = as_alice("qs -c ${id} ipc call search text").strip()
            print(f"typed as {typed}")
            machine.send_key("ctrl-a")
            machine.send_key("backspace")
            machine.sleep(2)

    def hyprland_log():
        print(machine.execute(f"runuser -u alice -- env {env} qs -c ${id} ipc show 2>&1")[1])
        print(machine.execute(f"runuser -u alice -- env {env} qs list --all 2>&1")[1])
        print(machine.execute(f"tail -n 80 {run}/hypr/*/hyprland.log")[1])
        print(machine.execute("journalctl -b --no-pager -n 80 _UID=$(id -u alice)")[1])

    with step("Hyprland reads the configuration of Strix"):
        try:
            machine.wait_until_succeeds(f"ls {run}/hypr/*/.socket.sock", timeout=300)
            alice_until("hyprctl version", timeout=900)
        except Exception:
            hyprland_log()
            raise
        config = as_alice("hyprctl -j getoption general:gaps_out")
        print(config)
        # gaps_out of shell/hypr/hyprland.lua
        assert '"16 16 16 16"' in config, config
        binds = as_alice("hyprctl -j binds")
        assert binds.count('"description"') >= 50, binds[:500]
        print(as_alice("hyprctl -j getoption general:col.active_border"))
        errors = as_alice("hyprctl configerrors").strip()
        assert not errors, errors

    with step("the shell runs: wallpaper, bar, its IPC targets"):
        machine.wait_for_unit("${id}-shell.service", "alice")
        try:
            alice_until("qs -c ${id} ipc show | grep -q 'target lock'", timeout=180)
        except Exception:
            hyprland_log()
            raise
        targets = as_alice("qs -c ${id} ipc show")
        print(targets)
        for target in ["bar", "lock", "search", "cheatsheet", "notifications"]:
            assert f"target {target}" in targets, target
        machine.wait_for_unit("${id}-search.service", "alice")
        # On a fast machine the bar stands still before the picture is there, and nothing moves then either
        began = time.time()
        while True:
            picture("desktop", 15)
            image = Image.open(machine.out_dir / "desktop.png").convert("RGB")
            w, h = image.size
            # At the left below the widgets of a new desktop (DeskBoard, usual)
            besides = [(10, h * 3 // 4, 60, h * 3 // 4 + 50), (w - 60, h // 2, w - 10, h // 2 + 50), (w // 2, h - 60, w // 2 + 50, h - 10)]
            plate = [len(image.crop(beside).getcolors(1 << 24) or []) for beside in besides]
            if min(plate) > 12 or time.time() - began > 20:
                break
        print(f"the picture after {time.time() - began:.1f} s: {plate} colors beside the frame")
        colors = len(image.getcolors(1 << 24) or [])
        assert colors > 200, f"the screen has {colors} colors, the wallpaper is missing"
        # The frame (Frame): all around the screen, in the ground of the theme, and the picture in it
        _, ground = border_of(shown())
        for side, points in {
            "top": [(w * part // 10, 3) for part in (0, 3, 7)], "bottom": [(w * part // 10, h - 4) for part in (0, 3, 7)],
            "left": [(3, h * part // 10) for part in (1, 5, 9)], "right": [(w - 4, h * part // 10) for part in (1, 5, 9)],
        }.items():
            for at in points:
                found = list(image.crop((at[0], at[1], at[0] + 1, at[1] + 1)).tobytes())
                assert all(abs(int(ground[i:i + 2], 16) - part) <= 12 for i, part in zip((1, 3, 5), found)), f"no frame at the {side}: {found} at {at}, the ground is {ground}"
        for beside, colors in zip(besides, plate):
            assert colors > 12, f"the picture does not reach the frame at {beside}: {colors} colors"
        # What the desktop starts with: a plate of the first album, the theme is that plate's
        first = session("state")
        assert first["album"] and first["plate"], first
        memory("with the shell")

    with step("the session came up whole"):
        # The look for a newer version needs /etc/nixos, which the VM does not have
        failed = as_alice("systemctl --user --failed --plain --no-legend").splitlines()
        assert not [unit for unit in failed if not unit.startswith("${id}-update-check")], failed
        # The terminal's settings are the person's own, no link into /etc
        machine.succeed("runuser -u alice -- test -w /home/alice/.config/ghostty/config")
  '';

  # What is opened, themes, Settings and the lock screen
  desktop = ''
    with step("the store opens in a terminal"):
        # This machine has no window Strix (strix.desktop.chat.enable)
        store = "hyprctl clients | grep -c 'class: ${id}.store'"
        for _ in range(2):
            as_alice("hyprctl dispatch 'hl.dsp.exec_cmd(\"${id}-app store\")'")
            alice_until(f"{store} | grep -qx 1", timeout=120)
        # The second call would have opened its window by then
        machine.sleep(3)
        picture("store")
        # The second call went to the window that was there
        assert as_alice(store).strip() == "1"
        press("close-window")
        machine.wait_until_fails(f"runuser -u alice -- env {env} {store}", timeout=60)

    with step("Search and the cheat sheet open"):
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
        picture("search")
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
        picture("search-term")
        machine.send_key("esc")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call search isOpen | grep -qx false", timeout=300)
        press("all-hotkeys")
        alice_until("qs -c ${id} ipc call cheatsheet isOpen | grep -qx true", timeout=300)
        alice_until("qs -c ${id} ipc call cheatsheet count | grep -qvx 0", timeout=300)
        picture("cheatsheet")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call cheatsheet isOpen | grep -qx false", timeout=60)

    with step("Super Return opens Ghostty, with an edge in the color of the theme"):
        press("terminal")
        alice_until("hyprctl -j clients | grep -q com.mitchellh.ghostty")
        expect_border("terminal")
        # A shell runs in it and takes the keys
        machine.send_chars("touch typed\n")
        machine.wait_for_file("/home/alice/typed", timeout=60)
        # Every start opens a window, not every second one: by its key, and by its entry among the
        # apps, which Search and the dock start
        for way in ["key", "entry"] * 3:
            if way == "key":
                press("terminal")
            else:
                as_alice("hyprctl dispatch 'hl.dsp.exec_cmd(\"uwsm app -- com.mitchellh.ghostty.desktop\")'")
            alice_until("hyprctl clients | grep -c 'class: com.mitchellh.ghostty' | grep -qx 2", timeout=30)
            press("close-window")
            alice_until("hyprctl clients | grep -c 'class: com.mitchellh.ghostty' | grep -qx 1", timeout=30)
        memory("with a terminal")

    with step("Super E opens Files, and other programs reach it over the session bus"):
        def windows(name, count):
            # Not with a second grep: none found is a failure of the first, and so of the whole pipe
            clients = f"runuser -u alice -- env {env} hyprctl clients"
            assert soon(f"test \"$({clients} | grep -c 'class: {name}$')\" = {count}", 180), f"never {count} windows of {name}"

        press("files")
        windows("${id}-files", 1)
        picture("files", 12)
        press("close-window")
        windows("${id}-files", 0)
        # "Show in folder" of a browser: the bus starts the service, the service the window
        as_alice("${pkgs.glib}/bin/gdbus call --session --dest org.freedesktop.FileManager1 --object-path /org/freedesktop/FileManager1 --method org.freedesktop.FileManager1.ShowItems \"['file:///home/alice/typed']\" \"\"")
        windows("${id}-files", 1)
        picture("files-shown", 12)
        press("close-window")
        windows("${id}-files", 0)
        # The dialog of a program that saves something, through the portal. The file that is there already must not lend
        # its name to the new one
        as_alice("mkdir -p /home/alice/Letters")
        as_alice("touch /home/alice/Letters/a.txt")
        machine.execute(f"runuser -u alice -- env {env} ${pkgs.gjs}/bin/gjs ${asks} >/tmp/answer 2>&1 &")
        windows("${id}-files-ask", 1)
        picture("files-ask", 12)
        machine.send_key("ret")
        machine.wait_until_succeeds("grep -q file:///home/alice/Letters/draft.txt /tmp/answer", timeout=60)
        windows("${id}-files-ask", 0)
        memory("with Files")

    with step("a theme switch reaches the running desktop"):
        print(machine.succeed("${id}-theme set nocturne:light"))
        color = border_of("nocturne:light")[1].lstrip("#")
        try:
            machine.wait_until_succeeds(
                f"runuser -u alice -- env {env} hyprctl -j getoption general:col.inactive_border | grep -qi {color}",
                timeout=600,
            )
        except Exception:
            print(as_alice("hyprctl -j getoption general:col.inactive_border"))
            print(machine.execute(f"cat {run}/${id}/theme/hyprland.lua")[1])
            print(machine.execute("journalctl -b --no-pager _UID=$(id -u alice) -t strix-theme -t ${id}-theme-reload | tail -n 30")[1])
            print(machine.execute("journalctl -b --no-pager --user-unit ${id}-theme-session | tail -n 30")[1])
            raise
        assert shown() == "nocturne:light", shown()
        expect_border("light")

    with step("the session's theme moves on and stays when kept"):
        machine.wait_for_unit("${id}-theme-session.service", "alice")
        state = session("state")
        assert state["theme"] == "nocturne", state
        assert state["system"] == "nocturne:light", state
        before = state["plate"]
        state = session("next")
        assert state["album"] == "nocturne" and state["plate"] != before, state
        print(f"the session moved on to {state['plate']}")
        expect_border("next")
        machine.succeed("${id}-theme current | grep -x nocturne:light")
        state = session("keep", '{"keep": true}')
        assert state["keep"], state
        machine.succeed("grep -q true /home/alice/.local/state/${id}/theme-session.json")

    with step("the album the desktop started with turns its plates"):
        state = session("plate", json.dumps({key: first[key] for key in ("album", "plate")}))
        assert [state[key] for key in ("album", "plate", "theme")] == [first[key] for key in ("album", "plate", "theme")], state
        expect_border("plate")
        state = session("next")
        assert state["album"] == first["album"] and state["plate"] != first["plate"], state
        expect_border("next-plate")
        memory("after the themes")

    with step("the theme picker opens and sets the machine's theme"):
        press("theme-picker")
        alice_until("qs -c ${id} ipc call theme ready | grep -qx true", timeout=300)
        picture("picker")
        before = as_alice("qs -c ${id} ipc call theme shown").strip()
        machine.send_key("right")
        alice_until(f"qs -c ${id} ipc call theme shown | grep -vqx {before}", timeout=300)
        picture("picker-next")
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call theme isOpen | grep -qx false", timeout=300)
        # The choice by hand goes through pkexec and the polkit rule, without a password
        state = session("set", '{"theme": "nocturne:dark", "plate": "sunset"}')
        assert [state[key] for key in ("theme", "variant", "plate")] == ["nocturne", "dark", "sunset"], state
        machine.succeed("${id}-theme current | grep -x nocturne:dark")
        expect_border("chosen")
        memory("after the picker")
        # Any other pkexec still asks
        machine.fail("runuser -u alice -- pkexec --disable-internal-agent true")

    with step("Settings opens at a page"):
        as_alice("${id}-settings hotkeys")
        alice_until("qs -c ${id} ipc call settings page | grep -qx hotkeys", timeout=120)
        picture("settings-hotkeys")
        as_alice("${id}-settings themes repositories")
        alice_until("qs -c ${id} ipc call settings page | grep -qx themes", timeout=300)
        assert as_alice("qs -c ${id} ipc call settings repositories").strip() == "0"
        # The row that was asked for, the last of its page, is in sight and stays there
        alice_until("qs -c ${id} ipc call settings row | grep -qx repositories", timeout=300)
        picture("settings-themes")
        assert as_alice("qs -c ${id} ipc call settings row").strip() == "repositories"
        memory("with Settings")
        # A default app chosen in Settings is stored, and History notes it
        as_alice("${id}-defaults set images org.gnome.Loupe.desktop")
        alice_until("${id}-history list | grep -q Loupe", timeout=60)
        # Escape closes the window where there is no page to go back to
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call settings isOpen | grep -qx false", timeout=300)

    with step("the lock screen locks and takes the password"):
        as_alice("qs -c ${id} ipc call lock lock")
        # Locked for the compositor, and the password field takes keys
        alice_until("qs -c ${id} ipc call lock ready | grep -qx true", timeout=300)
        picture("lock")
        machine.send_chars("wrong\n")
        alice_until("qs -c ${id} ipc call lock error | grep -q Wrong", timeout=300)
        machine.succeed("journalctl -b | grep -q 'strix-lock.*authentication failure'")
        picture("lock-wrong")
        assert "true" in as_alice("qs -c ${id} ipc call lock locked")
        alice_until("qs -c ${id} ipc call lock ready | grep -qx true", timeout=120)
        machine.send_chars("${password}\n")
        alice_until("qs -c ${id} ipc call lock locked | grep -qx false", timeout=300)
        memory("after the lock screen")
  '';

  # Every surface of the shell opened and left with Escape
  escape = ''
    with step("Escape leaves everything that opens"):
        def shell(*call):
            return as_alice("qs -c ${id} ipc call " + " ".join(shlex.quote(c) for c in call)).strip()

        def says(wanted, seconds, *call):
            """Whether the shell answers with this line in time"""
            words = " ".join(shlex.quote(c) for c in call)
            return soon(f"test \"$(runuser -u alice -- env {env} qs -c ${id} ipc call front {words})\" = {shlex.quote(wanted)}", seconds)

        def is_open(name, wanted=True, seconds=30):
            return says("true" if wanted else "false", seconds, "isOpen", name)

        def hears(name, seconds=60):
            """Whether it is really there and has the keys: drawn in software that takes a while"""
            return says("true", seconds, "hears", name)

        def front(name, seconds=30):
            """Whether that stands in front of the windows, "" for nothing"""
            return says(name, seconds, "current")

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
                if soon(f"grep -qx {line} /tmp/typed", 3):
                    return True
            who(f"no-keys-after-{line}")
            return False

        # Two windows: the terminal at the left with the pointer over it, and one with the keys that
        # only writes down what is typed
        press("terminal")
        alice_until("hyprctl -j clients | grep -q com.mitchellh.ghostty")
        typed = "hl.dsp.exec_cmd(\"foot -T typed sh -c 'stty -echo; cat > /tmp/typed'\")"
        as_alice("hyprctl dispatch " + shlex.quote(typed))
        alice_until("hyprctl -j clients | grep -q '\"title\": \"typed\"'", timeout=60)
        as_alice("hyprctl dispatch " + shlex.quote("hl.dsp.cursor.move({ x = 300, y = 500 })"))
        as_alice("hyprctl dispatch " + shlex.quote('hl.dsp.focus({ window = "title:^typed" })'))
        as_alice("hyprctl dispatch " + shlex.quote("hl.dsp.cursor.move({ x = 300, y = 500 })"))
        assert keys_back("nothing"), "the window does not take the keys to begin with"

        # The shell names them itself (Front), so a new one is tried without being written here
        surfaces = shell("front", "surfaces").splitlines()
        print("what opens:", surfaces)
        for name in ["search", "clipboard", "notifications", "sound", "session", "overview", "theme picker"]:
            assert name in surfaces, f"{name} is not among {surfaces}"
        stuck = []
        for name in surfaces:
            shell("front", "open", name)
            if not is_open(name):
                stuck.append(f"{name} did not open")
                continue
            if not hears(name):
                stuck.append(f"{name} never had the keys")
            steps = int(shell("front", "steps"))
            for left in range(steps, -1, -1):
                machine.send_key("esc")
                # One step back, and from the first one it closes
                if left:
                    says(str(left - 1), 3, "steps")
                else:
                    is_open(name, False, 3)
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
            shell("front", "open", name)
            assert front(name), f"{name} over {before}"
            assert shell("front", "isOpen", before) == "false", f"{before} stays under {name}"
            # The old one fades for a while, and only after it could the window behind take the keys
            machine.sleep(3)
            assert hears(name, 10), f"{name} lost the keys to the window behind"
            machine.send_key("esc")
            assert front("", 10), f"{name} does not hear Escape after {before}"

        # What ends the session asks first, and Escape is a no
        shell("front", "open", "search")
        assert hears("search")
        into_search("shut down")
        machine.send_key("ret")
        if not hears("session"):
            who("shut-down-not-asked")
            raise Exception(f"Search does not ask before it shuts down: {shell('front', 'current')}, {shell('search', 'text')}")
        machine.screenshot("shut-down-asks")
        steps = int(shell("front", "steps"))
        machine.send_key("esc")
        assert says(str(max(steps - 1, 0)), 10, "steps")
        machine.send_key("esc")
        assert front("")
        # So does a hotkey a person made for it, which starts it past the panel of Search
        as_alice("${id}-search activate action:restart")
        assert hears("session"), "a hotkey restarts without a question"
        alice_until("qs -c ${id} ipc call front steps | grep -qx 1", timeout=60)
        machine.send_key("esc")
        alice_until("qs -c ${id} ipc call front steps | grep -qx 0", timeout=60)
        machine.send_key("esc")
        assert front("")

        # The password for more rights, asked for by a program of the session
        asks = "hl.dsp.exec_cmd(\"sh -c 'pkexec true; echo $? > /tmp/asked'\")"
        as_alice("hyprctl dispatch " + shlex.quote(asks))
        alice_until("hyprctl -j layers | grep -q ${id}-authenticate", timeout=60)
        picture("authenticate")
        machine.send_key("esc")
        machine.wait_for_file("/tmp/asked", timeout=60)
        assert machine.succeed("cat /tmp/asked").strip() != "0"
        assert keys_back("password"), "the password window keeps the keys"
        machine.send_key("ctrl-d")
        alice_until("hyprctl -j clients | { ! grep -q '\"title\": \"typed\"'; }", timeout=60)
        memory("after everything was opened")
  '';

  whole = ''
    with step("nothing fell over on the way"):
        for unit in ["shell", "search", "theme-session", "files-portal"]:
            restarts = as_alice(f"systemctl --user show ${id}-{unit}.service -p NRestarts --value").strip()
            assert restarts == "0", f"${id}-{unit} was started again {restarts} times"
        machine.fail("coredumpctl --no-pager list")
        # The shell goes on after a mistake in its QML and only says so
        said = machine.succeed("journalctl -b --no-pager -o cat _UID=$(id -u alice)").splitlines()
        mistakes = [line for line in said if any(word in line for word in ["TypeError", "ReferenceError", "Unable to assign", "Cannot assign"])]
        assert not mistakes, "\n".join(mistakes)
  '';

  # The shell is made to fall over, and the pictures are compared
  end = ''
    # after the look at what fell over: here it is made to
    with step("a shell that falls over behind the lock takes it back, and opens nothing"):
        launched = "journalctl -b --no-pager -o cat _UID=$(id -u alice) | grep -c 'Launching config'"
        # Quickshell starts itself again after a crash, systemd after a kill
        for signal in ["SEGV", "KILL"]:
            as_alice("qs -c ${id} ipc call lock lock")
            alice_until("qs -c ${id} ipc call lock ready | grep -qx true")
            before = int(machine.succeed(launched))
            as_alice(f"systemctl --user kill -s {signal} ${id}-shell")
            assert "true" in as_alice("hyprctl -j locked")
            machine.wait_until_succeeds(f"[ $({launched}) -gt {before} ]", timeout=120)
            alice_until("qs -c ${id} ipc call lock ready | grep -qx true")
            assert "true" in as_alice("hyprctl -j locked")
            picture(f"lock-again-{signal.lower()}")
            machine.send_chars("${password}\n")
            alice_until("qs -c ${id} ipc call lock locked | grep -qx false")
            assert "false" in as_alice("hyprctl -j locked")

    # systemd gives up a unit that falls over five times in ten seconds; without the shell nobody
    # could enter the password any more
    with step("a shell that dies at every start behind the lock is started again until it stays"):
        def restarts():
            return int(as_alice("systemctl --user show ${id}-shell.service -P NRestarts").strip())

        as_alice("qs -c ${id} ipc call lock lock")
        alice_until("qs -c ${id} ipc call lock ready | grep -qx true")
        before = restarts()
        as_alice("sh -c 'for look in $(seq 80); do pid=$(systemctl --user show ${id}-shell.service -P MainPID); [ $pid = 0 ] || kill -KILL $pid; sleep 0.25; done'")
        died = restarts() - before
        assert "true" in as_alice("hyprctl -j locked")
        # and not as fast as it can: that would keep the machine busy with a shell that is broken
        assert 3 <= died <= 8, f"started again {died} times in 20 seconds"
        alice_until("qs -c ${id} ipc call lock ready | grep -qx true", timeout=120)
        assert "true" in as_alice("hyprctl -j locked")
        machine.send_chars("${password}\n")
        alice_until("qs -c ${id} ipc call lock locked | grep -qx false")

    with step("a shell that cannot start is tried now and then, and comes back once it can"):
        broken = "/run/user/$(id -u alice)/systemd/user/${id}-shell.service.d"
        machine.succeed(f"mkdir -p {broken}; printf '[Service]\\nExecStart=\\nExecStart=${lib.getExe' pkgs.quickshell "qs"} -c nowhere\\n' > {broken}/broken.conf")
        as_alice("systemctl --user daemon-reload")
        as_alice("systemctl --user restart ${id}-shell")
        machine.sleep(20)
        tried = restarts()
        assert 3 <= tried <= 8, f"started again {tried} times in 20 seconds"
        machine.succeed(f"rm -r {broken}")
        as_alice("systemctl --user daemon-reload")
        alice_until("qs -c ${id} ipc call lock locked | grep -qx false", timeout=120)

    import pathlib
    import subprocess

    # Without a picture to compare with this finds nothing, and must not read as if it had looked
    references = sorted(file.name for file in pathlib.Path("${references}").glob("*.png"))
    if not references:
        print("NOTHING IS COMPARED: tests/shots/desktop holds no reference picture. How the screens look is checked by nobody here")
    with step(f"the screens with a reference look as they did: {', '.join(references) or 'none has one'}"):
        compared = subprocess.run(
            ["${dev}/bin/dev", "shots", "compare", "${references}", str(machine.out_dir), str(machine.out_dir)],
            capture_output=True, text=True,
        )
        print(compared.stdout + compared.stderr)
        assert compared.returncode == 0, "a screen looks different than its reference: see the -diff.png files in the result"
  '';

  script =
    begin + { inherit desktop escape; }.${part} + whole + lib.optionalString (part == "desktop") end;
in
pkgs.testers.runNixOSTest {
  name = "${id}-${part}";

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
        ../modules/apps/neovim.nix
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
      # What the shell draws lies in this memory too, for want of a graphics card. At 1920x1080 about a
      # third stays free with everything opened once; `memory` prints it after the larger steps
      virtualisation.memorySize = 3072;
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
    RUN = "strix-os/${part}"
    STEPS = ${toString (lib.length (lib.splitString "with step(" script) - 1)}
    ${builtins.readFile ./step.py}
  ''
  + script;
}
