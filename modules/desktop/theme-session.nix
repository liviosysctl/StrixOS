# The session has its own theme on top of the machine's (Q14): the user service
# <id>-theme-session (`<id>-theme session`) shows another plate of its album every 10 minutes
# unless kept, each in its own colors. It writes tokens.json and a file for every program that
# follows the theme into $XDG_RUNTIME_DIR/<id>/theme and calls the hook below with the names of
# those that changed: a plate usually costs a word to Ghostty and btop, and Hyprland, which draws
# grounds and not the accent, reads its colors again only with another album or variant. The
# folders of Files take the color of Papirus nearest to the plate's, the pointer the one of its
# album (both built with the system, picked by the hook). Choosing a theme by hand in the picker
# sets the machine's theme through pkexec; polkit lets the active local session do that, and only
# that, without a password.
{
  config,
  lib,
  pkgs,
  distroFlake,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cfg = config.${id}.desktop;

  themeCommand = lib.getExe config.${id}.theme.package;

  # How often the session changes its theme: theme-cycle of the design system (600s)
  tokens = lib.importJSON "${distroFlake.inputs.strixui}/design-system/tokens.json";
  tokenCycle =
    (lib.findFirst (t: t.name == "theme-cycle") { value = "600s"; } tokens.duration.tokens).value;

  cyclePeriod = cfg.themeCycle;

  # The symbols of Files and every GTK app: Papirus, and for each color its folders come in a small
  # theme on top of it. The engine names the one nearest to the accent (`folders` in tokens.json).
  iconThemes = pkgs.runCommand "${id}-icons" { } ''
    papirus=${pkgs.papirus-icon-theme}/share/icons
    for color in ${toString folderColors}; do
      theme=$out/share/icons/${branding.name}-$color
      mkdir -p $theme
      sed -e "s/^Name=.*/Name=${branding.name} $color/" -e 's/^Inherits=.*/Inherits=Papirus-Dark,Adwaita,hicolor/' \
        $papirus/Papirus-Dark/index.theme >$theme/index.theme
      found=0
      for file in $papirus/Papirus/*/places/folder-$color*.svg; do
        size=''${file#$papirus/Papirus/}
        size=''${size%%/*}
        name=''${file##*/}
        mkdir -p $theme/$size/places
        ln -s $file $theme/$size/places/folder''${name#folder-$color}
        found=1
      done
      [ $found = 1 ] || { echo "Papirus has no folders in $color"; exit 1; }
    done
  '';
  # Those the engine picks from (FOLDERS in packages/theme-engine/src/adapters.rs)
  folderColors = [
    "blue"
    "bluegrey"
    "brown"
    "carmine"
    "darkcyan"
    "deeporange"
    "green"
    "grey"
    "indigo"
    "nordic"
    "orange"
    "palebrown"
    "paleorange"
    "pink"
    "red"
    "teal"
    "violet"
  ];

  # The pointer of every album: Bibata with a body in a deep shade of the album's accent and a rim
  # in its text color, made by the theme engine (cursor). The hook shows the one of the album; a
  # theme from a repository keeps Bibata.
  bibata = "${pkgs.bibata-cursors}/share/icons/Bibata-Modern-Classic";
  cursorThemes = pkgs.runCommand "${id}-cursors" { } (
    lib.concatMapStrings (album: ''
      ${themeCommand} cursor ${album} ${bibata} $out/share/icons/${branding.name}-${album}-cursor \
        --themes ${config.system.build.themes} --name ${lib.escapeShellArg "${branding.name} ${album}"}
    '') (map (album: album.id) config.${id}.theme.albums)
  );
  # After every change of the session's colors, with the names of the files that changed: only the
  # programs that read one of them hear of it
  sessionHook = pkgs.writeShellScript "${id}-theme-reload" ''
    changed=" $* "
    read_tokens() {
      ${lib.getExe pkgs.jq} -r '"\(.theme // "") \(.folders // "")"' "$XDG_RUNTIME_DIR/${id}/theme/tokens.json" 2>/dev/null
    }
    read -r theme folders <<<"$(read_tokens)"
    # What GTK apps read, only where it is another one: they load every symbol anew. Returns
    # whether it was.
    setting() {
      [ "$(${lib.getExe pkgs.dconf} read "/org/gnome/desktop/interface/$1")" != "'$2'" ] || return 1
      ${lib.getExe pkgs.dconf} write "/org/gnome/desktop/interface/$1" "'$2'" || true
    }
    # They read their colors anew at SIGUSR2. One that is just starting has no handler for it yet,
    # and the signal would end it: it is asked a moment later, for it has read the colors before.
    # nixpkgs runs them through a wrapper, so the process is .ghostty-wrappe
    reread() {
      for try in 1 2 3 4 5 6 7 8 9 10; do
        mapfile -t asked < <(${pkgs.procps}/bin/pkill -e -H -USR2 -u "$UID" "^\.?$1")
        [ "''${#asked[@]}" -lt "$(${pkgs.procps}/bin/pgrep -c -u "$UID" "^\.?$1")" ] || break
        sleep 1
      done
    }
    icons=Papirus-Dark
    if [ -n "$folders" ] && [ -d "${iconThemes}/share/icons/${branding.name}-$folders" ]; then
      icons="${branding.name}-$folders"
    fi
    setting icon-theme "$icons" || true
    cursor=Bibata-Modern-Classic
    if [ -n "$theme" ] && [ -d "/run/current-system/sw/share/icons/${branding.name}-$theme-cursor" ]; then
      cursor="${branding.name}-$theme-cursor"
    fi
    pointer=0
    if setting cursor-theme "$cursor"; then pointer=1; fi

    case $changed in *" ghostty "* | *" ghostty.glsl "* | *" ghostty-selection.glsl "*)
      reread ghostty &
    esac
    case $changed in *" btop.theme "*)
      reread btop &
    esac
    # Hyprland's socket may not answer in time while it is busy (software rendering): try for
    # up to two minutes; this runs beside the session service and holds nothing up
    case $changed in *" hyprland.lua "*)
      pointer=1
      for try in 1 2 3 4 5 6 7 8 9 10; do
        ${config.programs.hyprland.package}/bin/hyprctl reload && break
        echo "hyprctl reload failed ($try)"
        sleep 3
      done
    esac
    # Hyprland draws the pointer for every app; a reload keeps the one it had
    if [ $pointer = 1 ]; then
      ${config.programs.hyprland.package}/bin/hyprctl setcursor "$cursor" 24 || true
    fi
    wait
  '';
in
{
  options.${id}.desktop = {
    themeCycle = lib.mkOption {
      type = lib.types.strMatching "[0-9]+s";
      default = tokenCycle;
      defaultText = lib.literalExpression ''"600s" (theme-cycle of StrixUI)'';
      description = "How often the session moves on to another plate of its album, unless it is kept.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = lib.optionals (!cfg.live) [
      pkgs.papirus-icon-theme
      iconThemes
      cursorThemes
    ];

    # The session's theme (Q14, Q15): its own colors, another plate every period unless kept, the
    # socket for the theme picker
    systemd.user.services."${id}-theme-session" = {
      description = "The theme of the session: another plate of its album every ${cyclePeriod} unless kept";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      wantedBy = [ "graphical-session.target" ];
      before = [ "${id}-shell.service" ];
      environment = {
        SESSION_DIR = "%t/${id}/theme";
        SESSION_STATE = "%S/${id}/theme-session.json";
        SESSION_SOCKET = "%t/${id}/theme.sock";
        CYCLE_PERIOD = cyclePeriod;
        # The albums of the design system: the plates the session turns
        ALBUMS_FILE = "${distroFlake.inputs.strixui}/design-system/albums.json";
        SESSION_HOOK = "${sessionHook}";
        PKEXEC = "/run/wrappers/bin/pkexec";
        THEME_COMMAND = themeCommand;
        # The prompt's configuration, written again in the colors of the plate (modules/apps/prompt.nix)
        PROMPT_BASE = "${../../shell/starship.toml}";
        # The shape and the settings of Zen: the file of ${branding.name}, then the user's own
        BROWSER_BASE = "${../../shell/browser.toml}";
        BROWSER_USER = "%E/${id}/browser.toml";
      };
      serviceConfig = {
        Type = "notify";
        ExecStart = "${themeCommand} session";
        Restart = "on-failure";
        RestartSec = 1;
      };
    };

    # The theme picker sets the machine's theme through pkexec: the active local session may run
    # exactly `<id>-theme set <theme>` without a password. Every other pkexec still asks.
    # nixpkgs no longer installs the setuid pkexec by itself.
    security.polkit.enablePkexecWrapper = true;
    security.polkit.extraConfig = ''
      polkit.addRule(function (action, subject) {
        if (action.id == "org.freedesktop.policykit.exec" &&
            action.lookup("program") == "${themeCommand}" &&
            /^\S+ set [a-z0-9:-]+$/.test(action.lookup("command_line") || "") &&
            subject.local && subject.active) {
          return polkit.Result.YES;
        }
      });
    '';
  };
}
