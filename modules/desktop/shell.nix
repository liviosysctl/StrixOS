# The shell: Quickshell with shell/qml (packages/shell), installed as /etc/xdg/quickshell/<id> and started by the
# user service <id>-shell (`qs -c <id>`); it imports the QML module of StrixUI. With it come the
# commands it starts (settings, capture, monitor), the clipboard history and the sounds of the
# desktop. The first login shows the welcome (Welcome.qml) unless `welcome` is off.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.desktop;

  ui = config.${id}.ui.package;
  shell = pkgs.callPackage ../../packages/shell { };

  # The commands of the desktop (packages/desk)
  desk = pkgs.callPackage ../../packages/desk { };

  # Screenshots, a recording, the colour picker: <id>-capture region|window|screen|record|colour.
  # slurp chooses only where the shell does not answer
  captureCommand = desk.command "capture" (
    with pkgs;
    [
      grim
      slurp
      wl-clipboard
      libnotify
      wf-recorder
      # The trash (gio)
      glib
      # Drawing on a screenshot, and reading the words in one (the languages of the installer)
      satty
      (tesseract.override {
        enableLanguages = [
          "eng"
          "deu"
          "fra"
          "ita"
        ];
      })
      config.programs.hyprland.package
    ]
  );

  # What the panel of the clipboard history asks for: <id>-clipboard (Clipboard.qml)
  clipboardCommand = desk.command "clipboard" (
    with pkgs;
    [
      cliphist
      wl-clipboard
      coreutils
    ]
  );

  # The system monitor of the bar's load figures: <id>-monitor (btop in Ghostty)
  monitorCommand = desk.command "monitor" (
    with pkgs;
    [
      btop
      ghostty
      uwsm
      config.programs.hyprland.package
    ]
  );

  # The containers of the owner's Incus servers in the terminal: <id>-instances, with the servers and
  # the certificate of the client (`incus remote add`)
  instancesCommand = desk.command "instances" (
    with pkgs;
    [
      incus.client
      coreutils
      ghostty
      uwsm
      xdg-utils
    ]
  );

  # For Settings: which app opens what, what the disk holds, the printers
  defaultsCommand = desk.command "defaults" [ pkgs.uwsm ];
  storageCommand = desk.command "storage" [ pkgs.snapper ];
  printersCommand = desk.command "printers" [ pkgs.cups ];
  # Settings at a page and a row, for Search and people: <id>-settings [PAGE [ROW]]
  settingsCommand = pkgs.writeShellScriptBin "${id}-settings" ''
    exec ${lib.getExe' pkgs.quickshell "qs"} -c ${id} ipc call settings open "''${1:-home}" "''${2:-}"
  '';
  # Settings among the apps, like any other
  settingsEntry = pkgs.makeDesktopItem {
    name = "${id}-settings";
    desktopName = "Settings";
    comment = "Themes, network, sound, display, input, power, hotkeys, account, time, apps, storage, printers";
    exec = "${id}-settings";
    icon = "${id}-app-settings";
    categories = [ "Settings" ];
  };

  # The store and the update, for Search, the bar and the notifications: <id>-app [store [APP]|update].
  # They are parts of the window "Strix" (chat.nix). A machine without it has them in a terminal, the
  # interfaces of <id>-store and <id>-update, and among the apps as "Apps and updates".
  windowed = cfg.chat.enable && !cfg.live;
  appCommand = pkgs.writeShellScriptBin "${id}-app" (
    if windowed then
      ''exec ${lib.getExe cfg.chat.package} "$@"''
    else
      ''
        part=''${1:-store}
        case $part in
        store | update) ;;
        *)
          echo "${id}-app [store [APP]|update]" >&2
          exit 2
          ;;
        esac
        if ! command -v "${id}-$part" > /dev/null; then
          exec ${lib.getExe pkgs.libnotify} --app-name=${branding.name} --icon=${id} -- "Not in the live session" \
            "The store and the update come with the installed system."
        fi
        class="${id}.$part"
        if hyprctl -j clients 2> /dev/null | ${lib.getExe pkgs.gnugrep} -qF "\"class\": \"$class\""; then
          exec hyprctl dispatch "hl.dsp.focus({ window = \"class:^$class\$\" })" > /dev/null
        fi
        exec uwsm app -- ghostty --class="$class" -e "${id}-$part"
      ''
  );
  appEntry = pkgs.makeDesktopItem {
    name = "${id}-app";
    desktopName = "Apps and updates";
    comment = "Apps to install, and the update of the system";
    exec = "${id}-app";
    icon = "${id}-app-update";
    categories = [ "System" ];
  };

  qmlPath = "/run/current-system/sw/share/${id}-ui/qml";

  # The sounds of the desktop, a set for each album (packages/sounds)
  sounds = pkgs.callPackage ../../packages/sounds {
    albums = map (album: album.id) config.${id}.theme.albums;
  };

  # PATH for user services that start programs: the user's profiles, the setuid wrappers, the system
  sessionPath = lib.concatStringsSep ":" [
    "%h/.nix-profile/bin"
    "/etc/profiles/per-user/%u/bin"
    "/run/wrappers/bin"
    "/run/current-system/sw/bin"
  ];
in
{
  config = lib.mkIf cfg.enable {
    environment.etc."xdg/quickshell/${id}".source = shell;

    # The search service behind Search and the cheat sheet
    ${id}.search.enable = true;

    # The password of the lock screen
    security.pam.services."${id}-lock" = { };

    environment.systemPackages =
      with pkgs;
      [
        settingsCommand
        settingsEntry
        appCommand
        captureCommand
        monitorCommand
        instancesCommand
        defaultsCommand
        storageCommand
        printersCommand
        btop
        libnotify
        quickshell
        wl-clipboard
        grim
        slurp
        hyprpicker
        brightnessctl
        playerctl
        cava
      ]
      ++ lib.optionals (!cfg.live) [
        cliphist
        clipboardCommand
      ]
      ++ lib.optional (!cfg.live && !windowed) appEntry;

    # The sound as bars for the clock of the desktop and the media player (Spectrum.qml): cava
    # reads PipeWire and writes one line of 48 numbers (0 to 100) per frame
    environment.etc."xdg/${id}/cava.conf".text = ''
      [general]
      bars = 48
      framerate = 30
      autosens = 1
      [input]
      method = pipewire
      source = auto
      [output]
      method = raw
      raw_target = /dev/stdout
      data_format = ascii
      ascii_max_range = 100
      bar_delimiter = 59
      frame_delimiter = 10
      [smoothing]
      noise_reduction = 77
    '';

    # Drawing on a picture (<id>-capture annotate and draw). Enter, and the buttons to copy and to
    # save, do both and close it; Escape leaves without keeping anything
    environment.etc."xdg/${id}/satty.toml".source = (pkgs.formats.toml { }).generate "satty.toml" {
      general = {
        early-exit = true;
        initial-tool = "arrow";
        copy-command = "wl-copy";
        save-after-copy = true;
        actions-on-enter = [
          "save-to-clipboard"
          "exit"
        ];
        actions-on-escape = [ "exit" ];
        corner-roundness = 12;
        # A picture as large as the screen is shown as large as fits beside the tools
        resize.mode = "smart";
        # The message of <id>-capture says where the picture is
        disable-notifications = true;
        no-window-decoration = true;
      };
      font.family = "Barlow";
      # Seen on light and on dark pictures: red, amber, green, blue, black, white
      color-palette.palette = [
        "#e5484dff"
        "#f5a524ff"
        "#30a46cff"
        "#3b82f6ff"
        "#111113ff"
        "#ffffffff"
      ];
    };

    systemd.user.services."${id}-shell" = {
      description = "The shell of ${branding.name}: wallpaper, bar, lock screen, search, notifications";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      # Never given up: behind the lock screen only the shell takes the password
      startLimitIntervalSec = 0;
      environment = {
        # Programs started from here (Search, the bar, the keys) need the session's commands on
        # PATH: NixOS gives a user service only a handful of tools
        PATH = lib.mkForce sessionPath;
        QML_IMPORT_PATH = qmlPath;
        STRIX_SOUNDS = "${sounds}/share/${id}-sounds";
        STRIX_ASSISTANT = branding.assistant;
        # The welcome at the first login (Welcome.qml); not on the ISO, and off for tests
        STRIX_WELCOME = if cfg.welcome && !cfg.live then "1" else "0";
      };
      # Theme.qml finds the wallpapers next to the module, the path must not be resolved
      restartTriggers = [
        ui
        cfg.butler.package
        shell
      ];
      serviceConfig = {
        ExecStart = "${lib.getExe' pkgs.quickshell "qs"} -c ${id}";
        Restart = "on-failure";
        # 1 s, then longer each time, half a minute from the ninth on
        RestartSec = 1;
        RestartSteps = 8;
        RestartMaxDelaySec = 30;
        # Apps started from the bar, Search and Settings outlive a restart of the shell (an update
        # restarts it)
        KillMode = "process";
      };
    };

    # The clipboard history behind Super V: text and pictures, kept by cliphist. What is marked as a
    # password (x-kde-passwordManagerHint, `wl-copy --sensitive`) is left out: wl-paste says so in
    # CLIPBOARD_STATE, and `cliphist store` then stores nothing
    systemd.user.services."${id}-clipboard" = lib.mkIf (!cfg.live) {
      description = "Keep a history of the clipboard";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      path = [
        pkgs.wl-clipboard
        pkgs.cliphist
      ];
      script = ''
        wl-paste --type text --watch cliphist store &
        exec wl-paste --type image --watch cliphist store
      '';
      serviceConfig = {
        Restart = "on-failure";
        RestartSec = 2;
      };
    };
  };
}
