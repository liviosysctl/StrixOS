# fastfetch as the system card of the distro, for every user (/etc/xdg/fastfetch/config.jsonc): the
# owl of the distro as an image, beside it what this machine is, in four quiet groups. No symbols and
# no frames; how full memory and disk are stands as strokes of a ruler, as on the desktop. The colors
# are the terminal's, by number, so they follow the theme. In a narrow terminal the owl goes above
# the text.
# `fastfetch` is a wrapper that passes the owl in the colors of the picture on the desktop, which the
# session draws (mark.svg), else that of the machine's theme (tokens.json); without one it shows the
# default theme. Ghostty shows the image through the kitty image protocol, also over SSH. Whoever has
# an own fastfetch config gets it as is.
# The owls of the themes come from the logo package: a machine without it (a server) has the text alone.
{
  config,
  lib,
  pkgs,
  ...
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  # A server has no theme module, so no such option
  themed = config.${id}.theme.enable or false;
  theme = config.${id}.theme;
  look = theme.defaultLook;
  inherit (theme) logos;

  real = lib.getExe pkgs.fastfetch;
  wrapper = pkgs.writeShellScriptBin "fastfetch" ''
    own="''${XDG_CONFIG_HOME:-$HOME/.config}/fastfetch"
    if [ -e "$own/config.jsonc" ] || [ -e "$own/config.json" ]; then
      exec ${real} "$@"
    fi
    args=()
    # Ghostty and kitty read the owl straight from its file; over SSH that file is on the other
    # machine, so the picture itself goes through the connection. The console of the kernel shows
    # none.
    case "''${TERM:-}" in
      xterm-ghostty | xterm-kitty)
        if [ -n "''${SSH_CONNECTION:-}" ]; then
          args+=(--logo-type kitty)
        else
          args+=(--logo-type kitty-direct)
        fi
        ;;
      # Its font lacks the short strokes too
      linux | dumb) args+=(--logo-type none --bar-char-elapsed "|" --bar-char-total ".") ;;
    esac
    # Owl and text side by side need about 92 columns: in less (half a screen) the owl goes on top
    cols=$(${pkgs.coreutils}/bin/stty size 2>/dev/null </dev/tty | ${pkgs.coreutils}/bin/cut -d " " -f 2)
    if [ -n "$cols" ] && [ "$cols" -lt 92 ]; then
      args+=(--logo-position top --logo-padding-top 0)
    fi
    session="''${XDG_RUNTIME_DIR:-}/${id}"
    logo=""
    if [ -n "''${XDG_RUNTIME_DIR:-}" ] && [ -r "$session/theme/mark.svg" ]; then
      logo=$session/logo.png
      # Drawn once for every picture that comes
      if [ ! "$logo" -nt "$session/theme/mark.svg" ]; then
        ${lib.getExe' pkgs.librsvg "rsvg-convert"} -w 640 -o "$logo.new" "$session/theme/mark.svg" 2>/dev/null &&
          ${pkgs.coreutils}/bin/mv "$logo.new" "$logo"
      fi
    elif read -r name variant < <(${lib.getExe pkgs.jq} -er \
      '[.theme, .variant] | join(" ")' /run/${id}/theme/tokens.json 2>/dev/null); then
      logo=${logos}/$name-$variant.png
    fi
    [ -f "$logo" ] && args+=(--logo "$logo")
    exec ${real} "''${args[@]}" "$@"
  '';

  entry =
    type: key: extra:
    { inherit type key; } // extra;
in
lib.mkIf config.${id}.apps.terminal.enable {
  # The wrapper first: its bin/fastfetch wins over the one of the package
  environment.systemPackages = [
    (
      if themed then
        pkgs.symlinkJoin {
          name = "fastfetch-${id}";
          paths = [
            wrapper
            pkgs.fastfetch
          ];
          meta.mainProgram = "fastfetch";
        }
      else
        # Without the owl no image support either (ImageMagick and its codecs), and no shell
        # completions: they run Python, another 140 MB
        pkgs.fastfetch-unwrapped.overrideAttrs (old: {
          postInstall = (old.postInstall or "") + ''
            rm -r $out/share/bash-completion $out/share/zsh $out/share/fish
          '';
        })
    )
  ];

  environment.etc."xdg/fastfetch/config.jsonc".text = builtins.toJSON (
    {
      logo =
        if !themed then
          { type = "none"; }
        else
          {
            type = "auto";
            source = "${logos}/${look.theme or ""}-${look.variant or ""}.png";
            # In cells; the owl is not quite twice as wide as high, as a cell is high and narrow
            width = 32;
            # In the middle of the lines beside it
            padding = {
              top = 5;
              left = 2;
              right = 4;
            };
          };
    }
    // {
      display = {
        separator = "";
        key.width = 14;
        color.keys = "90";
        # How full something is, as strokes of a ruler, then the figures
        percent = {
          type = [ "bar" ];
          color = {
            green = "magenta";
            yellow = "magenta";
            red = "red";
          };
        };
        bar = {
          width = 24;
          char = {
            elapsed = "╷";
            total = "╷";
          };
          border = {
            left = "";
            right = "";
          };
          color = {
            elapsed = "auto";
            total = "90";
          };
        };
        size.binaryPrefix = "si";
        size.ndigits = 0;
      };
      modules = [
        # The name stands where the values do, in the color of the picture
        (entry "os" " " { format = "{#1;35}{name}{#} {version-id}"; })
        (entry "title" " " { format = "{#34}{host-name}{#}"; })
        "break"
        (entry "host" "Machine" { format = "{name}"; })
        (entry "cpu" "Processor" { format = "{name}, {cores-logical} threads"; })
        (entry "gpu" "Graphics" { format = "{name}"; })
        (entry "memory" "Memory" { format = "{percentage-bar}  {used} of {total}"; })
        (entry "disk" "Disk" {
          folders = "/";
          format = "{size-percentage-bar}  {size-used} of {size-total}";
        })
        "break"
        (entry "kernel" "Kernel" { format = "{release}"; })
        (entry "wm" "Desktop" { format = "{pretty-name} {version}"; })
        (entry "shell" "Shell" { format = "{pretty-name} {version}"; })
        (entry "terminal" "Terminal" { format = "{pretty-name} {version}"; })
        (entry "packages" "Packages" { format = "{all}"; })
        "break"
        (entry "uptime" "Awake for" { format = "{formatted}"; })
        (entry "command" "Installed" {
          # Birth time of /, the day of the installation
          text = "age=$(( ($(date +%s) - $(stat -c %W /)) / 86400 )); [ $age -gt 0 ] && echo $age days ago || echo today";
        })
        "break"
        # The colors in use here: the picture, its partner, done, look here, wrong
        {
          type = "custom";
          key = " ";
          format = "{#35}│││{#34}│││{#32}│││{#33}│││{#31}│││{#90}│││{#}";
        }
      ];
    }
  );
}
