# What every app looks like before the theme colors it: the pointer, the symbols, the fonts, dark
# GTK and Qt, and the icons of the distro. GTK and Qt apps then take the colors of the session's
# theme from its files.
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

  # The pointer: Bibata; the ISO keeps the one GTK brings, for its size
  cursorTheme = if cfg.live then "Adwaita" else "Bibata-Modern-Classic";

  # Two icons in the colors of the default theme: the owl is that of the system, under the name
  # os-release gives (LOGO=), and on a small plate that of the apps of the distro, <id>-app. Each
  # has a drawing for small sizes and one for the smallest (packages/logo).
  inherit (config.${id}.theme) logos defaultLook;
  icons = pkgs.runCommand "${id}-icons" { nativeBuildInputs = [ pkgs.librsvg ]; } ''
    look=${logos}/${defaultLook.theme or ""}-${defaultLook.variant or ""}
    icons=$out/share/icons/hicolor
    # On its plate the owl is a quarter smaller, so it takes the smallest drawing up to 32 pixels
    for icon in ${id}:mark:-mid ${id}-app:app:-small; do
      IFS=: read -r name drawing at32 <<<"$icon"
      drawing=$look-$drawing
      install -Dm444 $drawing.svg $icons/scalable/apps/$name.svg
      for size in 16:-small 22:-small 24:-small 32:$at32 48:-mid 64:-mid 128: 256: 512:; do
        IFS=: read -r size piece <<<"$size"
        mkdir -p $icons/''${size}x$size/apps
        rsvg-convert -w $size -h $size -o $icons/''${size}x$size/apps/$name.png $drawing$piece.svg
      done
    done
  '';
in
{
  config = lib.mkIf cfg.enable {
    # For programs that show the icon of the system; without it they get the snowflake of NixOS
    system.nixos.extraOSReleaseArgs.LOGO = id;

    environment.sessionVariables = {
      XCURSOR_THEME = cursorTheme;
      XCURSOR_SIZE = "24";
    };

    programs.dconf = {
      enable = true;
      # Both variants of an album have light text on dark: GTK and libadwaita apps follow. adw-gtk3
      # makes GTK 3 apps look like libadwaita and read the same named colors, so both take the
      # colors of the plate from gtk.css
      profiles.user.databases = [
        {
          settings."org/gnome/desktop/interface" = {
            color-scheme = "prefer-dark";
            gtk-theme = "adw-gtk3-dark";
            cursor-theme = cursorTheme;
            icon-theme = if cfg.live then "Adwaita" else "Papirus-Dark";
            # The typefaces of the shell. Its text is 17 px large; apps are denser, 11 pt are 15 px
            font-name = "Barlow 11";
            document-font-name = "Barlow 12";
            monospace-font-name = "IBM Plex Mono 11";
          };
        }
      ];
    };

    # Noto for text in every script; IBM Plex Mono with the Nerd Font icons (BlexMono) for the terminal and its
    # prompt
    fonts.packages = [
      pkgs.noto-fonts
      pkgs.nerd-fonts.blex-mono
    ]
    # Chinese, Japanese and Korean, which Noto keeps apart: without them a page in those scripts is
    # boxes. Large, so not on the ISO.
    ++ lib.optionals (!cfg.live) [ pkgs.noto-fonts-cjk-sans ];

    # What an app or a web page gets that only asks for "sans-serif" or "monospace": the typefaces of
    # the shell (they come with the design system, ui.nix). A letter they lack comes from the font
    # after them, then from any other that has it. BlexMono is IBM Plex Mono with the icons, and the
    # only one of the two with a bold.
    fonts.fontconfig.defaultFonts = {
      sansSerif = [
        "Barlow"
        "Noto Sans"
      ];
      monospace = [
        "BlexMono Nerd Font Mono"
        "IBM Plex Mono"
      ];
    };

    environment.systemPackages =
      with pkgs;
      [
        adwaita-icon-theme
        adw-gtk3
        icons
      ]
      ++ lib.optionals (!cfg.live) [ bibata-cursors ];

    # Qt apps, the shell among them, take the look from qt6ct and qt5ct: the palette of the
    # session's theme (below), the symbols of GTK, and the desktop's own dialog to choose a file
    qt = lib.mkIf (!cfg.live) {
      enable = true;
      platformTheme = "qt5ct";
    };

    # Both read the colors of the session's theme from its files, through what is made here at a
    # login and only where the user has nothing of their own: the link from GTK's gtk.css (apps
    # read it when they start) and the settings of qt6ct and qt5ct, which name the palette by its
    # whole path and the typefaces of the shell.
    systemd.user.tmpfiles.rules = [
      "L %h/.config/gtk-3.0/gtk.css - - - - %t/${id}/theme/gtk3.css"
      "L %h/.config/gtk-4.0/gtk.css - - - - %t/${id}/theme/gtk4.css"
    ]
    ++ lib.optionals (!cfg.live) (
      # The weight of the font's description differs: Qt 5 counts a regular as 50, Qt 6 as 400
      lib.mapAttrsToList
        (
          version: font:
          "f %h/.config/qt${version}ct/qt${version}ct.conf 0644 - - - "
          + "[Appearance]\\ncolor_scheme_path=%t/${id}/theme/qt${version}.conf\\n"
          + "custom_palette=true\\nicon_theme=Papirus-Dark\\nstyle=Fusion\\n"
          + "standard_dialogs=xdgdesktopportal\\n"
          + "[Fonts]\\ngeneral=\"Barlow,${font}\"\\nfixed=\"IBM Plex Mono,${font}\"\\n"
        )
        {
          "6" = "11,-1,5,400,0,0,0,0,0,0,0,0,0,0,1";
          "5" = "11,-1,5,50,0,0,0,0,0";
        }
    );
  };
}
