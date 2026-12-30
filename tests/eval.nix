# Checks that only evaluate and build nothing big.
# Run with: nix flake check
{ self, pkgs }:

let
  inherit (pkgs) lib;
  branding = import ../branding.nix;
  configs = self.nixosConfigurations;
  iso = configs."${branding.id}-iso".config;
  reference = configs."${branding.id}-reference";
  # The albums of StrixUI, each a theme
  albums = map (album: album.id) (lib.importJSON "${self.inputs.strixui}/design-system/albums.json");

  # A check passes if this derivation can be evaluated at all.
  ok = name: pkgs.runCommand "check-${name}" { } "touch $out";

  # An expression that must fail. tryEval catches throw and assert,
  # so also NixOS assertions and the unfree check.
  mustFail =
    name: expr:
    assert !(builtins.tryEval (builtins.deepSeq expr expr)).success;
    ok name;

  # The reference machine with one extra module, as drvPath
  toplevelWith =
    module: (reference.extendModules { modules = [ module ]; }).config.system.build.toplevel.drvPath;

  withApps = file: toplevelWith { ${branding.id}.apps.file = lib.mkForce file; };
in
{
  # The ISO evaluates (it is not built here)
  eval-iso = builtins.seq iso.system.build.isoImage.drvPath (ok "eval-iso");

  # The installer with its unit tests (answers, machine.nix, the disks to offer, the back end on its
  # socket), and the window with the same texts in every language
  installer =
    let
      installer = self.packages.${pkgs.stdenv.hostPlatform.system}.installer;
      window = pkgs.callPackage ../installer/gui { };
    in
    pkgs.runCommand "check-installer" { nativeBuildInputs = [ pkgs.jq ]; } ''
      ${lib.getExe installer} --version | grep -qx "${branding.name} .*"
      test -s ${window}/share/${branding.id}-installer/qml/Texts.js
      jq -e '(.en | keys) as $en | [.de, .fr, .it] | all(keys == $en)' ${../installer/gui/texts.json}
      touch $out
    '';

  # The live session: logged in at once, the installer's back end and window start with it,
  # the window floats, and the ISO leaves out what would push it over 2 GiB
  iso-live =
    let
      user = iso.systemd.user.services;
    in
    assert iso.services.greetd.settings.initial_session.user == "nixos";
    assert iso.${branding.id}.desktop.live;
    assert lib.elem "graphical-session.target" user."${branding.id}-installer".wantedBy;
    assert lib.elem "graphical-session.target" user."${branding.id}-installer-ui".wantedBy;
    assert lib.hasSuffix "-install --serve" user."${branding.id}-installer".serviceConfig.ExecStart;
    assert user."${branding.id}-installer-ui".serviceConfig.Restart == "always";
    assert lib.hasInfix "-c ${branding.id}-installer"
      user."${branding.id}-installer-ui".serviceConfig.ExecStart;
    assert lib.hasInfix "^Installer$" iso.${branding.id}.desktop.extraConfig;
    assert !iso.programs.firefox.enable;
    assert !(lib.any (p: lib.hasPrefix "zen-beta" (p.name or "")) iso.environment.systemPackages);
    assert !iso.system.installer.channel.enable;
    assert !iso.services.speechd.enable;
    assert !(user ? hypridle);
    ok "iso-live";

  # Guest tools must never end up on the installer medium
  iso-clean =
    assert !iso.virtualisation.vmware.guest.enable;
    assert !iso.virtualisation.virtualbox.guest.enable;
    ok "iso-clean";

  # SSH is on, with keys, a password only over Tailscale, never for root, started by
  # systemd for each connection. On the live system it runs too (nixpkgs installer
  # profile), logging in needs a password set with passwd.
  ssh-on =
    let
      cfg = reference.config.services.openssh;
    in
    assert cfg.enable;
    assert cfg.startWhenNeeded;
    assert cfg.openFirewall;
    assert cfg.settings.PermitRootLogin == "no";
    assert !cfg.settings.PasswordAuthentication;
    assert lib.hasInfix "Match Address 100.64.0.0/10" cfg.extraConfig;
    assert iso.services.openssh.enable;
    ok "ssh-on";

  # The link to the phone: its service in the session, the two units the phone may start and
  # nothing else in the rule of polkit, sshd telling it of logins without standing in their way,
  # zsh telling it of commands that ran long, and the macro keys the distro ships. Without
  # `update`, the units and the rule go.
  phone-link =
    let
      cfg = reference.config;
      inherit (branding) id;
      without = (reference.extendModules { modules = [ { ${id}.link.update = false; } ]; }).config;
      # The phone's units do the same as the desktop's: they tell how it goes and how it ended
      same =
        phones: desktops:
        let
          of = name: cfg.systemd.services."${id}-${name}";
          work = name: { inherit ((of name).serviceConfig) ExecStart ExecStopPost; };
        in
        work phones == work desktops && !(of phones).restartIfChanged;
      hook = cfg.security.pam.services.sshd.rules.session."${id}-link";
    in
    assert cfg.systemd.user.services ? "${id}-link";
    assert same "link-update" "update";
    assert same "link-generation@" "generation@";
    assert lib.hasInfix "${id}-link-(update|generation@[0-9]+)" cfg.security.polkit.extraConfig;
    assert !(without.systemd.services ? "${id}-link-update");
    assert !(lib.hasInfix "${id}-link-(update" without.security.polkit.extraConfig);
    assert hook.control == "optional" && lib.last hook.args == "ssh-login";
    assert lib.hasInfix "${id}-link done" cfg.programs.zsh.interactiveShellInit;
    assert cfg.environment.etc ? "xdg/${id}/macros.toml";
    ok "phone-link";

  # One program holds the sign-in to the homelab: exactly one unit of the user starts <id>-lab, none
  # of the system does, and the live system has none
  homelab =
    let
      cfg = reference.config;
      inherit (branding) id;
      starts =
        services:
        lib.attrNames (
          lib.filterAttrs (
            _: service:
            lib.any (lib.hasInfix "${id}-lab") (
              lib.toList (service.serviceConfig.ExecStart or "") ++ [ (service.script or "") ]
            )
          ) services
        );
    in
    assert starts cfg.systemd.user.services == [ "${id}-lab" ];
    assert starts cfg.systemd.services == [ ];
    assert lib.hasSuffix " serve" cfg.systemd.user.services."${id}-lab".serviceConfig.ExecStart;
    assert !(iso.systemd.user.services ? "${id}-lab");
    ok "homelab";

  # The keyring is oo7, not GNOME's: it opens with the login and changes with passwd, and the
  # agent for SSH keys is OpenSSH's. The live system has none of it.
  keyring =
    let
      cfg = reference.config;
    in
    assert cfg.services.oo7.enable;
    assert !cfg.services.gnome.gnome-keyring.enable;
    assert !cfg.services.gnome.gcr-ssh-agent.enable;
    assert cfg.security.pam.services.greetd.oo7.enable;
    assert cfg.security.pam.services.passwd.oo7.enable;
    assert cfg.programs.ssh.startAgent;
    assert !iso.services.oo7.enable;
    ok "keyring";

  # <id>-keys behind Settings › Keys: the program, the user service that hands the SSH agent its
  # keys after the login, the boot service that writes the tokens for Nix, and the policy that
  # names what the password is asked for. The live system has none of it.
  keys =
    let
      cfg = reference.config;
      inherit (branding) id;
      keys = lib.findFirst (p: lib.getName p == "${id}-keys") null cfg.environment.systemPackages;
    in
    assert keys != null;
    assert builtins.pathExists "${keys}/share/polkit-1/actions/${id}.keys.policy";
    assert lib.hasSuffix "ssh load" cfg.systemd.user.services."${id}-keys-ssh".serviceConfig.ExecStart;
    assert lib.hasSuffix "machine export"
      cfg.systemd.services."${id}-keys-export".serviceConfig.ExecStart;
    assert !(iso.systemd.services ? "${id}-keys-export");
    ok "keys";

  # What nixos-facter found (/etc/nixos/facter.json) turns the drivers on: NVIDIA's open modules
  # with the newest driver for a desktop with an RTX 5070, which draws the desktop; PRIME offload
  # on a laptop, which draws it with Intel's graphics; the 580 series with the closed modules for a
  # GTX 1080. NVIDIA stays out of the initrd; DHCP per interface, fprintd and the IPU6 camera stay
  # off although the reports have what would turn them on. The assertions of NixOS hold and the
  # driver's packages evaluate, so no unfree name is missing; the whole system is not evaluated
  # three times more, which would not fit into the memory of CI next to the other checks.
  hardware-detect =
    let
      inherit (branding) id;
      ready =
        cfg:
        let
          nv = cfg.hardware.nvidia;
          failed = map (a: a.message) (lib.filter (a: !a.assertion) cfg.assertions);
          drivers = [
            nv.package
          ]
          ++ cfg.boot.extraModulePackages
          ++ lib.optional nv.nvidiaSettings nv.package.settings;
        in
        assert lib.assertMsg (failed == [ ]) (lib.concatLines failed);
        builtins.deepSeq (map (p: p.drvPath) drivers) true;
      machine =
        report: reference.extendModules { modules = [ { hardware.facter.reportPath = report; } ]; };
      desktop = (machine ./fixtures/facter-desktop-nvidia.json).config;
      laptop = machine ./fixtures/facter-laptop-hybrid.json;
      old = (machine ./fixtures/facter-nvidia-old.json).config;
      nvidia = desktop.hardware.nvidia;
      prime = laptop.config.hardware.nvidia.prime;
      detected = laptop.options.hardware.facter.detected;
      newest = desktop.boot.kernelPackages.nvidiaPackages.production.version;
    in
    assert !reference.config.${id}.hardware.nvidia.enable;
    assert desktop.${id}.hardware.nvidia.enable;
    assert lib.elem "nvidia" desktop.services.xserver.videoDrivers;
    assert nvidia.open && nvidia.package.version == newest && nvidia.powerManagement.enable;
    assert !nvidia.prime.offload.enable && !nvidia.nvidiaPersistenced;
    assert desktop.environment.sessionVariables.__GLX_VENDOR_LIBRARY_NAME == "nvidia";
    assert desktop.environment.sessionVariables.LIBVA_DRIVER_NAME == "nvidia";
    assert lib.elem "i915" desktop.boot.initrd.kernelModules;
    assert !lib.any (m: lib.hasPrefix "nvidia" m || m == "nouveau") desktop.boot.initrd.kernelModules;
    assert !(desktop.networking.interfaces ? enp5s0);
    assert desktop.hardware.cpu.intel.updateMicrocode;
    assert prime.offload.enable && prime.offload.enableOffloadCmd;
    assert prime.nvidiaBusId == "PCI:1@0:0:0" && prime.intelBusId == "PCI:0@0:2:0";
    assert !(laptop.config.environment.sessionVariables ? __GLX_VENDOR_LIBRARY_NAME);
    assert detected.fingerprint.enable.default && !laptop.config.services.fprintd.enable;
    assert detected.camera.ipu6.enable.default && !laptop.config.hardware.ipu6.enable;
    assert detected.dhcp.enable.default && !(laptop.config.networking.interfaces ? wlp0s20f3);
    assert !old.hardware.nvidia.open && lib.hasPrefix "580." old.hardware.nvidia.package.version;
    assert !old.hardware.nvidia.powerManagement.enable;
    assert ready desktop && ready laptop.config && ready old;
    ok "hardware-detect";

  # The terminal for real: fzf, bat, delta and less take their colors, and the prompt says what is so
  terminal-look =
    let
      cfg = reference.config;
      set = name: "export ${name}=${lib.escapeShellArg cfg.environment.variables.${name}}";
    in
    pkgs.runCommand "check-terminal-look"
      {
        nativeBuildInputs =
          lib.filter (
            p:
            lib.elem (lib.getName p) [
              "bat"
              "delta"
              "eza"
              "fzf"
            ]
          ) cfg.environment.systemPackages
          ++ [
            pkgs.zsh
            pkgs.bashInteractive
            pkgs.git
            pkgs.less
            pkgs.ncurses
            pkgs.tmux
          ];
      }
      ''
        export HOME=$TMPDIR/home GIT_CONFIG_GLOBAL=${cfg.environment.etc.gitconfig.source}
        mkdir $HOME
        ${lib.concatMapStringsSep "\n        " set [
          "BAT_CACHE_PATH"
          "BAT_THEME"
          "EZA_COLORS"
          "FZF_DEFAULT_OPTS"
          "LESS"
        ]}
        zsh -f ${./terminal.zsh} ${../shell/terminal} | tee $out
      '';

  # Over SSH from Ghostty or kitty, TERM must be known on both systems
  terminfo-ghostty-kitty =
    let
      has =
        cfg: name:
        lib.any (
          p: (p.outputName or "") == "terminfo" && lib.hasPrefix name (p.name or "")
        ) cfg.environment.systemPackages;
    in
    assert has reference.config "ghostty";
    assert has reference.config "kitty";
    assert has iso "ghostty";
    assert has iso "kitty";
    ok "terminfo-ghostty-kitty";

  # systemd tools print no emoji, also under sudo
  no-emoji =
    let
      off =
        cfg:
        (cfg.environment.variables.SYSTEMD_EMOJI or null) == "0"
        && lib.hasInfix ''env_keep += "SYSTEMD_EMOJI"'' cfg.security.sudo.extraConfig;
    in
    assert off reference.config;
    assert off iso;
    ok "no-emoji";

  # hostnamectl is wrapped (its chassis emoji ignores SYSTEMD_EMOJI), and
  # localed can find the keymap, so localectl shows it
  systemd-tools =
    let
      fixed =
        cfg:
        lib.any (p: lib.getName p == "hostnamectl") cfg.environment.systemPackages
        && cfg.systemd.services.systemd-localed.environment ? SYSTEMD_KEYMAP_DIRECTORIES;
    in
    assert fixed reference.config;
    assert fixed iso;
    ok "systemd-tools";

  # Every album of StrixUI, with the colors of each plate, passes the engine's check, and the engine's own
  # tests pass (they run while it is built), the theme repositories' included
  themes =
    (import ../lib/themes.nix {
      inherit pkgs;
      inherit (self.inputs) strixui;
      builtin = "${self.inputs.strixui}/design-system/themes";
    }).dir;

  # What the shell says about an update and about apps that come and go
  job-words = pkgs.runCommand "check-job-words" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
    node ${./job-words.js} ${../shell/qml/JobWords.js}
    touch $out
  '';

  # The look: what .unslop-anything/chart.md rules out and a program can see, over every surface of the
  # shell, the greeter and the installer, and the check itself with small examples
  look =
    let
      source = lib.fileset.toSource {
        root = ../.;
        fileset = lib.fileset.unions [
          ./look
          ./look.js
          ./look-test.js
          ./look-baseline.txt
          ../shell
          ../installer/gui/qml
          ../installer/gui/texts.json
        ];
      };
    in
    pkgs.runCommand "check-look" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
      node ${source}/tests/look-test.js
      node ${source}/tests/look.js
      touch $out
    '';

  # The design system on the machine, and its QML module loads in Quickshell:
  # every component of the gallery, Strix.Shell, the theme from the engine's
  # tokens. Any QML warning or error fails the check.
  ui =
    let
      cfg = reference.config;
      ui = cfg.${branding.id}.ui.package;
      themes = cfg.system.build.themes;
      engine = lib.getExe cfg.${branding.id}.theme.package;
    in
    assert lib.elem ui cfg.fonts.packages;
    assert lib.hasSuffix "/qml" cfg.environment.sessionVariables.QML_IMPORT_PATH;
    pkgs.runCommand "check-ui"
      {
        nativeBuildInputs = [
          pkgs.quickshell
          pkgs.gnugrep
        ];
      }
      ''
        export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR/run QT_QPA_PLATFORM=offscreen
        mkdir -p -m 0700 $XDG_RUNTIME_DIR
        THEMES_DIR=${themes} ${engine} show nocturne:light > tokens.json
        cp ${./ui-load.qml} shell.qml
        TOKENS=$PWD/tokens.json GALLERY=file://${ui}/share/${branding.id}-ui/qml/gallery.qml \
          QML_IMPORT_PATH=${ui}/share/${branding.id}-ui/qml \
          timeout 60 quickshell -p $PWD/shell.qml > log.txt 2>&1 || true
        cat log.txt
        grep -q "STRIX-RESULT gallery=1 theme=nocturne:light" log.txt
        if grep -E "ERROR|WARN.*qml|\.qml:[0-9]+" log.txt; then
          echo "QML problems, see above"
          exit 1
        fi
        echo ok > $out
      '';

  # The desktop: the Hyprland configuration of the reference machine, every part
  # checked by Hyprland itself (--verify-config), with the colors the engine writes;
  # the session, the login and the theme follower are there
  desktop =
    let
      check =
        name: cfg:
        let
          hypr = cfg.${branding.id}.desktop.hyprlandConfig;
          themes = cfg.system.build.themes;
          engine = lib.getExe cfg.${branding.id}.theme.package;
        in
        ''
          mkdir ${name}
          cp -L ${hypr}/hyprland.lua ${hypr}/machine.lua ${hypr}/bindings.lua ${hypr}/theme.lua ${name}/
          # theme.lua reads the session's colors, which the session service writes
          mkdir -p $XDG_RUNTIME_DIR/${branding.id}/theme
          THEMES_DIR=${themes} ${engine} render hyprland nocturne > $XDG_RUNTIME_DIR/${branding.id}/theme/hyprland.lua
          for part in machine theme bindings hyprland; do
            log=$(Hyprland --verify-config -c $PWD/${name}/$part.lua 2>&1) || { echo "$log"; echo "FAIL ${name} $part.lua"; exit 1; }
            echo "$log" | grep -q "config ok" || { echo "$log"; echo "FAIL ${name} $part.lua"; exit 1; }
            echo "ok   ${name} $part.lua"
          done
        '';
      reference' = reference.config;
    in
    assert reference'.programs.hyprland.withUWSM;
    # The theme picker (and the Store) call /run/wrappers/bin/pkexec
    assert reference'.security.wrappers.pkexec.enable;
    # The shell and Search start programs by name: they need the session's PATH
    assert lib.hasInfix "/run/current-system/sw/bin"
      reference'.systemd.user.services."${branding.id}-shell".environment.PATH;
    assert lib.hasInfix "/run/current-system/sw/bin"
      reference'.systemd.user.services."${branding.id}-search".environment.PATH;
    # Zen is the browser, the only one
    assert !reference'.programs.firefox.enable;
    assert reference'.xdg.mime.defaultApplications."x-scheme-handler/https" == "zen-beta.desktop";
    assert lib.any (p: lib.hasPrefix "zen-beta" (p.name or "")) reference'.environment.systemPackages;
    assert reference'.${branding.id}.desktop.greeter == "strix";
    assert
      reference'.environment.sessionVariables.HYPRLAND_CONFIG
      == "/etc/xdg/${branding.id}/hypr/hyprland.lua";
    assert reference'.systemd.user.services ? "${branding.id}-theme-session";
    assert lib.hasInfix "org.freedesktop.policykit.exec" reference'.security.polkit.extraConfig;
    # The laptop: power profiles, Bluetooth off until asked, the lid suspends unless docked
    assert reference'.services.power-profiles-daemon.enable;
    assert reference'.hardware.bluetooth.enable;
    assert !reference'.hardware.bluetooth.powerOnBoot;
    assert reference'.${branding.id}.desktop.lid == "suspend";
    assert reference'.services.logind.settings.Login.HandleLidSwitch == "suspend";
    assert reference'.services.logind.settings.Login.HandleLidSwitchDocked == "ignore";
    assert reference'.environment.etc."xdg/${branding.id}/lid".text == "suspend\n";
    # GTK apps take the colors of the plate
    assert lib.any (lib.hasInfix "gtk-4.0/gtk.css") reference'.systemd.user.tmpfiles.rules;
    # and so does Zen, which is told to read the stylesheets of its profile
    assert reference'.systemd.user.services ? "${branding.id}-zen-colors";
    assert reference'.systemd.user.paths ? "${branding.id}-zen-colors";
    # and its shape and settings from the file the theme engine reads
    assert lib.hasSuffix "browser.toml"
      reference'.systemd.user.services."${branding.id}-theme-session".environment.BROWSER_BASE;
    assert lib.any (p: lib.getName p == "adw-gtk3") reference'.environment.systemPackages;
    pkgs.runCommand "check-desktop"
      {
        nativeBuildInputs = [
          reference'.programs.hyprland.package
          pkgs.gnugrep
        ];
      }
      ''
        export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR/run
        mkdir -p -m 0700 $XDG_RUNTIME_DIR
        ${check "reference" reference'}
        test "$(grep -c '^hl.bind' reference/bindings.lua)" -ge 50
        echo ok > $out
      '';

  # The shell loads in Quickshell on a Wayland compositor (Weston without a screen): every file of
  # shell/qml, the QML module of StrixUI, no QML error, also in every page of Settings, the welcome,
  # the news and the frame times once they are opened. PipeWire, Hyprland and D-Bus
  # are missing here, their warnings are expected. Widgets of a kind that is gone are passed over.
  shell =
    let
      cfg = reference.config;
      ui = cfg.${branding.id}.ui.package;
      butler = cfg.${branding.id}.desktop.butler.package;
      # The pages of Settings, as Search knows them
      settingsPages = map (page: page.id) (lib.importTOML ../shell/settings.toml).page;
    in
    assert cfg.environment.etc ? "xdg/quickshell/${branding.id}";
    assert cfg.environment.etc ? "xdg/quickshell/${branding.id}-greeter";
    assert lib.hasSuffix "-greeter" cfg.services.greetd.settings.default_session.command;
    assert cfg.systemd.user.services ? "${branding.id}-shell";
    assert cfg.security.pam.services ? "${branding.id}-lock";
    assert cfg.${branding.id}.search.enable;
    assert cfg.systemd.user.services ? "${branding.id}-clipboard";
    assert cfg.services.upower.enable;
    pkgs.runCommand "check-shell"
      {
        nativeBuildInputs = [
          pkgs.quickshell
          pkgs.weston
          pkgs.gnugrep
          pkgs.coreutils
          pkgs.git
        ];
      }
      ''
        export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR/run
        mkdir -p -m 0700 $XDG_RUNTIME_DIR $TMPDIR/xdg/quickshell
        cp -rL ${
          cfg.environment.etc."xdg/quickshell/${branding.id}".source
        } $TMPDIR/xdg/quickshell/${branding.id}
        # The greeter's folder as the system has it: shell/greeter with what it shares with the lock
        cp -rL ${
          cfg.environment.etc."xdg/quickshell/${branding.id}-greeter".source
        } $TMPDIR/xdg/quickshell/${branding.id}-greeter
        # A note between widgets that are gone
        mkdir -p $HOME/.config/${branding.id}
        cp ${./fixtures/widgets-gone.json} $HOME/.config/${branding.id}/widgets.json
        weston --backend=headless --socket=wl-check --width=1280 --height=800 > weston.log 2>&1 &
        for _ in $(seq 50); do [ -S $XDG_RUNTIME_DIR/wl-check ] && break; sleep 0.2; done
        export WAYLAND_DISPLAY=wl-check XDG_CONFIG_DIRS=$TMPDIR/xdg QT_QPA_PLATFORM=wayland
        QML_IMPORT_PATH=${ui}/share/${branding.id}-ui/qml:${butler}/share/${branding.id}-ui/qml \
          timeout 40 qs -c ${branding.id} > log.txt 2>&1 &
        shell=$!
        # What is only built when it opens: every page of Settings, the welcome, the news, the
        # frame times. Their mistakes land in the same log
        sleep 10
        for _ in $(seq 10); do
          widgets=$(qs -c ${branding.id} ipc call widgets count 2>> calls.txt | tail -n 1 || true)
          [ "$widgets" = 1 ] && break
          sleep 1
        done
        [ "$widgets" = 1 ] || { cat log.txt calls.txt; echo "$widgets widgets are left, not the one note"; exit 1; }
        for page in ${lib.concatStringsSep " " settingsPages}; do
          qs -c ${branding.id} ipc call settings open "$page" "" >> calls.txt 2>&1 || true
          sleep 0.5
        done
        for call in "welcome open" "news open" "frames toggle" "play toggle"; do
          qs -c ${branding.id} ipc call $call >> calls.txt 2>&1 || true
          sleep 0.5
        done
        wait $shell || true
        unset WAYLAND_DISPLAY XDG_CONFIG_DIRS QT_QPA_PLATFORM
        # the login, as greetd would start it (without greetd here)
        WAYLAND_DISPLAY=wl-check XDG_CONFIG_DIRS=$TMPDIR/xdg QT_QPA_PLATFORM=wayland \
          QML_IMPORT_PATH=${ui}/share/${branding.id}-ui/qml GREETER_STATE=$TMPDIR \
          timeout 15 qs -c ${branding.id}-greeter > greeter.txt 2>&1 || true
        # Workshop, a window of its own: first with nothing in it, then with runs, a card of each kind and a
        # session, and each time with every tile enlarged. One that is not reached is a fault too. Drawn without a
        # graphics card: there is none here, and a window that cannot be drawn closes
        export QT_QUICK_BACKEND=software
        export WAYLAND_DISPLAY=wl-check QT_QPA_PLATFORM=wayland XDG_STATE_HOME=$TMPDIR/state
        workshop=$TMPDIR/xdg/quickshell/${branding.id}/Workshop.qml
        program=${lib.getExe (pkgs.callPackage ../packages/workshop { })}
        look() {
          QML_IMPORT_PATH=${ui}/share/${branding.id}-ui/qml WORKSHOP_HELPER=$program \
            timeout 30 qs -p $workshop >> workshop.txt 2>&1 &
          window=$!
          sleep 4
          for page in tests waiting sessions past usage; do
            qs -p $workshop ipc call workshop page $page || { cat workshop.txt; exit 1; }
            sleep 1
          done
          qs -p $workshop ipc call workshop machine one
          sleep 1
          kill $window
          wait $window || true
        }
        look
        cp -r ${./fixtures/workshop} garden
        chmod -R u+w garden
        mkdir -p $HOME/.claude/projects/garden
        mv garden/session.jsonl $HOME/.claude/projects/garden/a-session.jsonl
        (
          cd garden
          git init -q
          git add .
          git -c user.name=a -c user.email=a@b commit -qm "Begin"
          $program run working
          ! $program run rollout
          $program usage < usage.json
        )
        for card in garden/cards/*.json; do
          $program ask < $card > /dev/null 2>&1 &
        done
        look
        unset WAYLAND_DISPLAY QT_QPA_PLATFORM QT_QUICK_BACKEND XDG_STATE_HOME
        kill %1 || true
        for log in log.txt greeter.txt workshop.txt; do
          cat $log
          grep -q "Configuration Loaded" $log
          if grep -E "Failed to load|\.qml\[[0-9]+|\.qml:[0-9]+|is not a type|ReferenceError|TypeError|Cannot assign" $log; then
            echo "QML problems in $log, see above"
            exit 1
          fi
        done
        echo ok > $out
      '';

  # The search service with its unit tests (golden queries, the 5 ms budget, the socket), and the
  # system menu checked by it: unique ids, groups that exist, no emoji
  search =
    let
      search = pkgs.callPackage ../packages/search { };
    in
    pkgs.runCommand "check-search" { } ''
      ${lib.getExe search} check
      touch $out
    '';

  # The user service evaluates on the reference machine
  search-module =
    let
      cfg = (reference.extendModules { modules = [ { ${branding.id}.search.enable = true; } ]; }).config;
      unit = cfg.systemd.user.services."${branding.id}-search";
    in
    assert lib.hasSuffix "-search serve" unit.serviceConfig.ExecStart;
    builtins.seq cfg.system.build.toplevel.drvPath (ok "search-module");

  # The splash follows the theme: one Plymouth theme per variant, the default
  # one set, the initrd unit that picks the stored one, /etc pointing at /run
  theme-splash =
    let
      cfg = reference.config;
      names = map (p: p.name) cfg.boot.plymouth.themePackages;
      unit = "${branding.id}-theme-boot";
    in
    assert cfg.boot.plymouth.theme == "${branding.id}-nocturne-dark";
    assert lib.all (name: lib.elem name names) (map (album: "${branding.id}-${album}-dark") albums);
    assert lib.all (name: lib.elem name names) (map (album: "${branding.id}-${album}-light") albums);
    assert cfg.boot.initrd.systemd.services ? ${unit};
    assert lib.elem "plymouth-start.service" cfg.boot.initrd.systemd.services.${unit}.before;
    assert
      cfg.environment.etc."plymouth/plymouthd.conf".source == "/run/${branding.id}/theme/plymouthd.conf";
    assert cfg.systemd.services."${branding.id}-theme".environment ? EFI_VARIABLE;
    ok "theme-splash";

  # Tab completion of the theme command in bash, zsh and fish, and bash finds it
  theme-completion =
    assert lib.elem "/share/bash-completion" reference.config.environment.pathsToLink;
    pkgs.runCommand "check-theme-completion"
      {
        nativeBuildInputs = with pkgs; [
          bash
          zsh
          fish
        ];
      }
      ''
        export HOME=$TMPDIR
        ${lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.dev} completion ${
          reference.config.${branding.id}.theme.package
        } ${branding.id}-theme | tee $out
      '';

  # Another default theme changes the splash, its default variant is used. A theme that is not
  # there (any more), in the configuration of a machine that named one before it was retired, means
  # the first album, light or dark as it was written, with one warning and never an error
  theme-default =
    let
      with' =
        default:
        (reference.extendModules { modules = [ { ${branding.id}.theme.default = default; } ]; }).config;
      gone = with' "retired:light";
      about = lib.filter (lib.hasInfix "theme.default") gone.warnings;
    in
    assert (with' "nocturne:light").boot.plymouth.theme == "${branding.id}-nocturne-light";
    assert (with' "nocturne").boot.plymouth.theme == "${branding.id}-nocturne-dark";
    assert !lib.any (lib.hasInfix "theme.default") (with' "nocturne").warnings;
    assert (with' "retired").boot.plymouth.theme == "${branding.id}-nocturne-dark";
    assert gone.boot.plymouth.theme == "${branding.id}-nocturne-light";
    assert gone.systemd.services."${branding.id}-theme".environment.DEFAULT_THEME == "nocturne:light";
    assert lib.length about == 1;
    assert lib.hasInfix "there is no theme \"retired\"" (lib.head about);
    builtins.seq gone.system.build.toplevel.drvPath (ok "theme-default");

  # Theme repositories: mkSystem finds themes.json beside apps.json, the copied
  # themes join the albums and pass the engine's check. A theme with an album's id, a
  # missing folder or a bad id is left out with a warning, never an error.
  theme-repos =
    let
      machine = self.lib.mkSystem {
        modules = [ ../hosts/reference ];
        apps = ./fixtures/repos/apps.json;
      };
      cfg = machine.config;
      names = map (p: p.name) cfg.boot.plymouth.themePackages;
    in
    assert reference.config.${branding.id}.theme.repos.file == null;
    assert cfg.${branding.id}.theme.repos.file != null;
    assert lib.elem "${branding.id}-lucifer-dark" names;
    # Every album in its dark and its light variant, and the theme of the repository
    assert lib.length names == 2 * lib.length albums + 1;
    cfg.system.build.themes;

  # strix-update with the theme repositories: when it fetches, when it rebuilds, that a theme
  # repository never stops an update; --themes alone. The unit tests of the tools run while they
  # are built (packages/tools)
  update-tool = reference.config.system.build.distroTools.update;

  # The mirror of the update is a copy on GitHub, nothing else
  update-mirror-is-github = mustFail "update-mirror-is-github" (toplevelWith {
    ${branding.id}.update.mirror = "git+ssh://forgejo@example.org/apps/StrixOS.git";
  });
  update-mirror-reaches-the-tool =
    let
      machine = reference.extendModules {
        modules = [ { ${branding.id}.update.mirror = "github:liviosysctl/StrixOS"; } ];
      };
      update = machine.config.system.build.distroTools.update;
    in
    assert lib.hasInfix "github:liviosysctl/StrixOS" update.buildCommand;
    # ssh by its path: the service has none on its PATH, and Forgejo would seem unreachable
    assert lib.hasInfix "/bin/ssh -o BatchMode=yes" update.buildCommand;
    builtins.seq update.drvPath (ok "update-mirror-reaches-the-tool");

  # What changes the system is a service that nothing starts by itself, that a switch never
  # restarts, and that says how it ended even when it was killed; the check of the session is the
  # same program, so it knows every source the update knows
  update-jobs =
    let
      cfg = reference.config;
      server = configs."${branding.id}-server-reference".config;
      units = lib.genAttrs [
        "update"
        "update@"
        "generation@"
        "store-install@"
        "store-remove@"
      ] (name: cfg.systemd.services."${branding.id}-${name}");
      command = name: units.${name}.serviceConfig.ExecStart;
    in
    assert lib.all (
      unit:
      unit.wantedBy == [ ]
      && !unit.restartIfChanged
      && lib.hasSuffix " --ended" unit.serviceConfig.ExecStopPost
    ) (lib.attrValues units);
    assert lib.hasSuffix "${branding.id}-apps add --service %I" (command "store-install@");
    assert lib.hasSuffix "${branding.id}-apps remove --service %I" (command "store-remove@");
    assert lib.hasSuffix "${branding.id}-generations switch --service %i" (command "generation@");
    assert lib.hasSuffix "${branding.id}-update check"
      cfg.systemd.user.services."${branding.id}-update-check".serviceConfig.ExecStart;
    assert !(server.systemd.services ? "${branding.id}-store-install@");
    ok "update-jobs";

  # strix-store: the package list is fetched by a service of the machine, started by its timer
  # only (after each boot and weekly), never by a target that would wait for it; a server has
  # neither the tool nor the service
  store-tool =
    let
      cfg = reference.config;
      server = configs."${branding.id}-server-reference".config;
      unit = cfg.systemd.services."${branding.id}-store-index";
    in
    assert
      unit.serviceConfig.ExecStart == "${lib.getExe cfg.system.build.distroTools.store} index --if-stale";
    assert cfg.systemd.timers."${branding.id}-store-index".timerConfig.OnCalendar == "weekly";
    assert cfg.systemd.timers."${branding.id}-store-index".timerConfig.OnBootSec == "5min";
    assert unit.wantedBy == [ ];
    assert !(server.systemd.services ? "${branding.id}-store-index");
    cfg.system.build.distroTools.store;

  # What cannot be the name of a theme stops the build, and so does a variant an album lacks
  theme-default-unreadable = mustFail "theme-default-unreadable" (toplevelWith {
    ${branding.id}.theme.default = "No theme";
  });
  theme-default-unknown-variant = mustFail "theme-default-unknown-variant" (toplevelWith {
    ${branding.id}.theme.default = "nocturne:sepia";
  });

  # The ISO: console colors and the command, but no splash and so no EFI variable
  theme-iso =
    let
      service = iso.systemd.services."${branding.id}-theme";
    in
    assert service.wantedBy == [ "multi-user.target" ];
    assert !(service.environment ? EFI_VARIABLE);
    assert !(iso.boot.initrd.systemd.services ? "${branding.id}-theme-boot");
    assert lib.elem iso.${branding.id}.theme.package iso.environment.systemPackages;
    ok "theme-iso";

  # Search finds every album by its name, and none that is gone
  theme-menu =
    pkgs.runCommand "check-theme-menu"
      {
        wanted = lib.concatMapStrings (album: "theme-${album}\n") albums;
        passAsFile = [ "wanted" ];
      }
      ''
        menu=${reference.config.${branding.id}.search.package}/share/${branding.id}-search/menu.toml
        sed -n 's/^id = "\(theme-[a-z0-9-]*\)"$/\1/p' "$menu" | grep -v -x -e theme-picker -e theme-variant | sort > found
        sort "$wantedPath" | diff - found
        touch $out
      '';

  # The test machine goes through mkSystem like a real installation
  eval-reference = builtins.seq reference.config.system.build.toplevel.drvPath (ok "eval-reference");

  # Hibernation without a swap file must be refused
  storage-hibernation-needs-swap = mustFail "storage-hibernation-needs-swap" (toplevelWith {
    ${branding.id}.storage.swapSize = lib.mkForce null;
  });

  # A package that no longer exists: only a warning, the update goes on
  apps-unknown-is-warning = builtins.seq (withApps ./fixtures/apps-unknown.json) (
    ok "apps-unknown-is-warning"
  );

  # An unknown apps.json format is refused
  apps-wrong-version = mustFail "apps-wrong-version" (withApps ./fixtures/apps-v2.json);

  # Unfree packages only with the unfree field
  apps-unfree-with-field = builtins.seq (withApps ./fixtures/apps-unfree.json) (
    ok "apps-unfree-with-field"
  );
  apps-unfree-needs-field = mustFail "apps-unfree-needs-field" (
    withApps ./fixtures/apps-unfree-unmarked.json
  );
  # Steam from the store: its unfree steam-unwrapped is allowed with it, and it is set up as the
  # program NixOS knows (32-bit graphics), not only installed
  apps-steam-is-a-program =
    let
      machine = reference.extendModules {
        modules = [ { ${branding.id}.apps.file = lib.mkForce ./fixtures/apps-steam.json; } ];
      };
    in
    assert machine.config.programs.steam.enable;
    assert machine.config.hardware.graphics.enable32Bit;
    # and it speaks X11 only: Xwayland on again
    assert lib.hasInfix "xwayland = { enabled = true }"
      machine.config.${branding.id}.desktop.extraConfig;
    builtins.seq machine.config.system.build.toplevel.drvPath (ok "apps-steam-is-a-program");

  # Termphin is not in nixpkgs: apps.json finds it through the package of this repository (so
  # `<id>-apps add termphin` works), and the option installs it. Neither is on by default.
  apps-termphin =
    let
      names = machine: map lib.getName machine.config.environment.systemPackages;
      viaApps = reference.extendModules {
        modules = [ { ${branding.id}.apps.file = lib.mkForce ./fixtures/apps-termphin.json; } ];
      };
      viaOption = reference.extendModules {
        modules = [ { ${branding.id}.apps.termphin.enable = true; } ];
      };
    in
    assert !(builtins.elem "termphin" (names reference));
    assert builtins.elem "termphin" (names viaApps);
    assert builtins.elem "termphin" (names viaOption);
    ok "apps-termphin";

  # GRUB: as the fallback path, the other systems found by boot-menu (not
  # os-prober) after its own entries, the menu hidden unless another system is there, drawn in the selected theme (one GRUB
  # theme per variant, the default one also on the ISO)
  grub =
    let
      cfg = reference.config;
      grub = cfg.boot.loader.grub;
      install = grub.extraInstallCommands;
    in
    assert grub.enable && grub.efiSupport && grub.efiInstallAsRemovable;
    assert !grub.useOSProber;
    assert lib.hasInfix "source $prefix/${branding.id}/others.cfg" grub.extraEntries;
    assert !grub.extraEntriesBeforeNixOS;
    assert grub.timeoutStyle == "hidden";
    assert !cfg.boot.loader.systemd-boot.enable;
    assert lib.hasInfix "/bin/boot-menu --esp /boot --dir /boot/grub/${branding.id}" install;
    assert lib.hasInfix "${branding.id}-grub-theme" install;
    # The installer makes the boot entry, NixOS writes none
    assert !cfg.boot.loader.efi.canTouchEfiVariables;
    # No picture of NixOS before a video mode is set, no search that probes every disk
    assert grub.splashImage == null && grub.fsIdentifier == "provided";
    assert lib.hasInfix "theme/theme.txt" grub.extraConfig;
    # Boot counting: GRUB sources the count, and a start that came up is marked as good
    assert lib.hasInfix "source $prefix/${branding.id}/trial.cfg" grub.extraConfig;
    assert lib.hasInfix "--tries 2" install;
    assert lib.hasInfix " good --dir /boot/grub/${branding.id}"
      cfg.systemd.services."${branding.id}-boot-good".serviceConfig.ExecStart;
    assert
      cfg.systemd.paths."${branding.id}-grub-theme".pathConfig.PathChanged
      == "/run/${branding.id}/theme/tokens.json";
    assert lib.hasSuffix "${branding.id}-nocturne-dark" iso.isoImage.grubTheme.name;
    # What runs after GRUB is installed finds its tools with no PATH at all, as under
    # switch-to-configuration. There is no ESP here, so the scripts may fail, but never for a
    # missing command.
    pkgs.runCommand "check-grub" { } ''
      cat > install.sh <<'EOF'
      ${install}
      EOF
      env -i ${pkgs.runtimeShell} install.sh > log.txt 2>&1 || true
      cat log.txt
      if grep -q "command not found" log.txt; then
        echo "a script run after the GRUB install needs a PATH"
        exit 1
      fi
      touch $out
    '';

  # What the desktop keeps and brings back: backups (a timer that asks every hour, the main user
  # may start one), the history of Settings (a path unit, nothing in memory), the apps of the
  # last session, the sounds and the scheduler of a desktop, none of it on a server
  desktop-extras =
    let
      cfg = reference.config;
      server = configs."${branding.id}-server-reference".config;
    in
    assert cfg.${branding.id}.backup.enable && !server.${branding.id}.backup.enable;
    assert cfg.systemd.timers ? "${branding.id}-backup-auto";
    assert lib.hasSuffix "-backup run"
      cfg.systemd.services."${branding.id}-backup".serviceConfig.ExecStart;
    assert lib.hasInfix "${branding.id}-backup.service" cfg.security.polkit.extraConfig;
    assert lib.elem "/home" cfg.${branding.id}.backup.paths;
    assert cfg.systemd.user.paths ? "${branding.id}-history";
    assert cfg.systemd.user.services ? "${branding.id}-session";
    assert cfg.systemd.user.services ? "${branding.id}-session-restore";
    assert lib.hasInfix "-sounds"
      cfg.systemd.user.services."${branding.id}-shell".environment.STRIX_SOUNDS;
    assert cfg.services.scx-loader.enable && !server.services.scx-loader.enable;
    assert cfg.environment.etc ? "${branding.id}/changelog.md";
    ok "desktop-extras";

  # The binary cache is only used once its public key is in modules/core/cache.nix
  cache =
    let
      settings = reference.config.nix.settings;
      used = settings ? extra-substituters && settings.extra-substituters != [ ];
    in
    assert used -> lib.all (url: lib.hasPrefix "https://" url) settings.extra-substituters;
    assert used -> settings.extra-trusted-public-keys != [ ];
    ok "cache";

  # Files opens folders and archives, answers the dialogs of other programs and "show in folder",
  # and nothing else on the machine does; what Hyprland's portal is asked for stays as it was. The
  # live session has no file manager.
  files =
    let
      cfg = reference.config;
      inherit (branding) id;
      files = cfg.${id}.files.package;
      opens = cfg.xdg.mime.defaultApplications;
      portals = cfg.environment.etc."xdg/xdg-desktop-portal/hyprland-portals.conf".text;
      unit = cfg.systemd.user.services."${id}-files-portal";
    in
    assert lib.all (type: opens.${type} == "${id}-files.desktop") (
      [ "inode/directory" ] ++ files.archives
    );
    assert lib.hasInfix "default=hyprland;gtk\n" portals;
    assert lib.hasInfix "org.freedesktop.impl.portal.FileChooser=${id}\n" portals;
    assert lib.hasInfix "/run/current-system/sw/bin" unit.environment.PATH;
    assert lib.elem files cfg.services.dbus.packages;
    assert
      !lib.any (
        p:
        lib.elem (lib.getName p) [
          "nautilus"
          "file-roller"
        ]
      ) (cfg.environment.systemPackages ++ cfg.services.dbus.packages);
    assert !iso.${id}.files.enable && !(iso.systemd.user.services ? "${id}-files-portal");
    pkgs.runCommand "check-files" { nativeBuildInputs = [ pkgs.desktop-file-utils ]; } ''
      desktop-file-validate ${files}/share/applications/*.desktop
      # The service the bus starts is the one of the session
      grep -hx "SystemdService=${id}-files-portal.service" ${files}/share/dbus-1/services/*.service | wc -l | grep -qx 2
      grep -qx "DBusName=${unit.serviceConfig.BusName}" ${files}/share/xdg-desktop-portal/portals/${id}.portal
      touch $out
    '';

  # Workshop is there for who asks for it, with the sentence its password window says
  workshop =
    let
      inherit (branding) id;
      with' = reference.extendModules { modules = [ { ${id}.desktop.workshop.enable = true; } ]; };
      has =
        machine: lib.any (p: lib.getName p == "${id}-workshop") machine.config.environment.systemPackages;
      package = pkgs.callPackage ../packages/workshop { };
    in
    assert has with' && !has reference;
    pkgs.runCommand "check-workshop" { nativeBuildInputs = [ pkgs.desktop-file-utils ]; } ''
      desktop-file-validate ${package}/share/applications/*.desktop
      grep -q 'id="${id}.workshop.yes"' ${package}/share/polkit-1/actions/${id}.workshop.policy
      touch $out
    '';

  # Text and code open in the editor. EDITOR is that editor in the desktop, for a person, and micro
  # everywhere else; a line to begin at is handed on.
  editor =
    let
      cfg = reference.config;
      inherit (branding) id;
      opens = cfg.xdg.mime.defaultApplications;
      edit = lib.findFirst (p: lib.getName p == "${id}-edit") null cfg.environment.systemPackages;
    in
    assert cfg.environment.variables.EDITOR == "${id}-edit";
    assert lib.all (type: opens.${type} == "${id}-code.desktop") cfg.${id}.code.package.mimeTypes;
    pkgs.runCommand "check-editor"
      {
        nativeBuildInputs = [
          edit
          pkgs.socat
          (pkgs.writeShellScriptBin "${id}-code" ''printf '<%s>' "$@"'')
        ];
      }
      ''
        export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR WAYLAND_DISPLAY=screen
        socat UNIX-LISTEN:screen,fork /dev/null &
        for _ in $(seq 50); do [ -S screen ] && break; sleep 0.1; done
        same() { [ "$1" = "$2" ] || { echo "$1 is not $2"; exit 1; }; }
        same "$(${id}-edit 'a b.txt')" "<--wait><a b.txt>"
        same "$(${id}-edit +12 a.txt b.txt)" "<--wait><--goto><a.txt:12><b.txt>"
        # micro says that it has no terminal here
        micro() { "$@" ${id}-edit a.txt < /dev/null 2>&1 | tee said.txt; grep -q "Micro could not" said.txt; }
        micro env SSH_CONNECTION=1
        micro env WAYLAND_DISPLAY=gone
        micro env -u WAYLAND_DISPLAY
        kill %1
        touch $out
      '';

  # Neovim is off where the desktop has its editor, stays beside it when it is asked for, and is the
  # editor again without it. It follows the theme through its colorscheme files.
  neovim =
    let
      inherit (branding) id;
      machine = module: (reference.extendModules { modules = [ { ${id} = module; } ]; }).config;
      beside = machine { neovim.enable = true; };
      alone = machine {
        neovim.enable = true;
        code.enable = false;
      };
      opens = cfg: cfg.xdg.mime.defaultApplications."text/plain";
    in
    assert !reference.config.programs.neovim.enable;
    assert beside.programs.neovim.enable && beside.environment.variables.EDITOR == "${id}-edit";
    assert opens beside == "${id}-code.desktop";
    assert alone.environment.variables.EDITOR == "nvim" && opens alone == "${id}-neovim.desktop";
    assert alone.environment.etc ? "xdg/nvim/colors/${id}.lua";
    assert alone.environment.etc ? "xdg/nvim/plugin/${id}.lua";
    assert alone.environment.etc ? "xdg/nvim/plugin/${id}-editor.lua";
    assert alone.environment.etc ? "xdg/nvim/plugin/${id}-languages.lua";
    assert alone.environment.etc ? "xdg/nvim/${id}/cheatsheet.txt";
    assert alone.programs.neovim.configure.packages.${id}.start != [ ];
    ok "neovim";
}
