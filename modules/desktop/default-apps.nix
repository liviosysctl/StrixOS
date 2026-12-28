# What opens a file: text and code in the editor (code.nix), pictures in Loupe, videos in mpv,
# Amberol for music; folders and archives are in files.nix. And what a program in the terminal gets
# when it asks for an editor (EDITOR). The live session of the ISO has none of them.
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
  inherit (config.${id}) code neovim;

  # git commit, crontab -e, sudoedit: the editor of the desktop, which comes back when the file is
  # closed there, and micro where there is no desktop to open a window on (over SSH, on a tty) or
  # where a window has no business (as root, behind sudo)
  editCommand = pkgs.writeShellApplication {
    name = "${id}-edit";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      window() {
        ${lib.boolToString code.enable} && [ "$(id -u)" -ne 0 ] &&
          [ -z "''${SSH_CONNECTION:-}" ] && [ -n "''${WAYLAND_DISPLAY:-}" ] || return 1
        case $WAYLAND_DISPLAY in
          /*) [ -S "$WAYLAND_DISPLAY" ] ;;
          *) [ -S "''${XDG_RUNTIME_DIR:-}/$WAYLAND_DISPLAY" ] ;;
        esac
      }

      if window; then
        # +LINE before a file, as less and others say where to begin
        goto=() places=() line=
        for word in "$@"; do
          case $word in
            +[0-9]*) goto=(--goto) line=''${word#+} ;;
            *) places+=("$word''${line:+:$line}") line= ;;
          esac
        done
        exec ${id}-code --wait "''${goto[@]}" "''${places[@]}"
      fi

      # The sixteen colours of the terminal, which are those of the plate, unless micro is set up
      settings=''${MICRO_CONFIG_HOME:-''${XDG_CONFIG_HOME:-$HOME/.config}/micro}/settings.json
      [ -e "$settings" ] || set -- -colorscheme simple "$@"
      exec ${lib.getExe pkgs.micro} "$@"
    '';
  };

  # Neovim beside the editor or in place of it (<id>.neovim.enable): text from Files goes to it in a
  # Ghostty window
  neovimWindow = pkgs.makeDesktopItem {
    name = "${id}-neovim";
    desktopName = "Neovim";
    comment = "Edit text in Neovim";
    exec = "ghostty -e nvim %F";
    icon = "nvim";
    categories = [
      "Utility"
      "TextEditor"
    ];
    mimeTypes = text;
    # Only for opening files; app lists and Search show Neovim's own entry
    noDisplay = true;
  };
  text = [
    "text/plain"
    "text/markdown"
    "text/x-nix"
    "application/json"
    "application/toml"
    "application/x-shellscript"
  ];

  # mpv with the colors of the session's theme (mpv.conf of the theme engine), for the app and
  # the command alike
  mpvThemed = pkgs.writeShellScriptBin "mpv" ''
    for dir in ''${XDG_RUNTIME_DIR:+"$XDG_RUNTIME_DIR/${id}/theme"} /run/${id}/theme; do
      if [ -r "$dir/mpv.conf" ]; then
        exec ${lib.getExe pkgs.mpv} --include="$dir/mpv.conf" "$@"
      fi
    done
    exec ${lib.getExe pkgs.mpv} "$@"
  '';
in
{
  config = lib.mkIf cfg.enable {
    # An AppImage runs with a double click or by its name, like any other program
    programs.appimage = lib.mkIf (!cfg.live) {
      enable = true;
      binfmt = true;
    };

    # Ahead of the nano of NixOS, behind a choice in machine.nix, as programs.neovim.defaultEditor
    environment.sessionVariables.EDITOR = lib.mkIf (!cfg.live && (code.enable || !neovim.enable)) (
      lib.mkOverride 900 "${id}-edit"
    );

    xdg.mime.defaultApplications = lib.mkIf (!cfg.live) (
      lib.optionalAttrs neovim.enable (lib.genAttrs text (_: "${id}-neovim.desktop"))
      // lib.optionalAttrs code.enable (
        lib.genAttrs (lib.unique (text ++ code.package.mimeTypes)) (_: "${id}-code.desktop")
      )
      // lib.genAttrs [
        "image/png"
        "image/jpeg"
        "image/gif"
        "image/webp"
        "image/svg+xml"
        "image/avif"
        "image/bmp"
        "image/tiff"
      ] (_: "org.gnome.Loupe.desktop")
      // lib.genAttrs [
        "video/mp4"
        "video/x-matroska"
        "video/webm"
        "video/quicktime"
        "video/x-msvideo"
        "audio/x-wav"
      ] (_: "mpv.desktop")
    );

    environment.systemPackages = lib.optionals (!cfg.live) (
      with pkgs;
      [
        editCommand
        micro
        amberol
        loupe
        mpv
        (lib.hiPrio mpvThemed)
      ]
      ++ lib.optional neovim.enable neovimWindow
    );
  };
}
