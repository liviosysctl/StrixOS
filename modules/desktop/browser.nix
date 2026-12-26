# The browser: Zen, in the colors of the session's theme and the shape of shell/browser.toml.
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

  # The browser: Zen, the only one installed (flake input zen-browser, not in nixpkgs)
  # It reads userChrome.css of the profile, where the colors of the theme arrive (see the
  # <id>-zen-colors service); Zen leaves that switched off by itself.
  raw = distroFlake.inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
    extraPolicies.Preferences."toolkit.legacyUserProfileCustomizations.stylesheets" = {
      Value = true;
      Status = "default";
    };
    # A new tab shows the home page (browser.startup.homepage, e.g. from ~/.config/strix/browser.toml)
    # when that is a page of its own and not Firefox's start; Alt+Home opens it as ever. Firefox
    # keeps the address of a new tab out of its settings, so autoconfig sets it at every start, in
    # the spelling the tab gets in the end (https://name/ and not https://name): only then does Zen
    # know the page as its new tab and leave the address bar empty for typing.
    # On a release channel it runs in a sandbox that knows neither Services nor modules, unless
    # this is off; the file is ours alone, in the store.
    extraAutoConfig = ''
      pref("general.config.sandbox_enabled", false);
    '';
    extraPrefs = ''
      try {
        Services.obs.addObserver(function strixNewTab() {
          Services.obs.removeObserver(strixNewTab, "browser-delayed-startup-finished");
          const home = Services.prefs.getStringPref("browser.startup.homepage", "").split("|")[0];
          if (/^(https?|file):/.test(home)) {
            const { AboutNewTab } = ChromeUtils.importESModule("resource:///modules/AboutNewTab.sys.mjs");
            AboutNewTab.newTabURL = Services.io.newURI(home).spec;
          }
        }, "browser-delayed-startup-finished");
      } catch (e) {}
    '';
  };
  # Zen looks for autoconfig and policies beside the file it runs from. The wrapper of nixpkgs copies
  # the executable for that reason, but only one that is called like the application, zen-beta.
  # Zen's is called zen: it stayed a link into the package without autoconfig, and extraPrefs was
  # never read. The policies come from that package, the wrapper has none of its own; without them
  # Zen would leave the stylesheets out, so the build stops when they are missing.
  zen = raw.overrideAttrs (old: {
    buildCommand = old.buildCommand + ''
      cd "$out"/lib/zen-*
      package=$(dirname "$(readlink -f zen)")
      cp --remove-destination "$package/zen" zen
      cp --remove-destination "$package/zen-bin" zen-bin
      ln -sf "$package/distribution/policies.json" distribution/policies.json
      grep -q legacyUserProfileCustomizations distribution/policies.json
      test -s mozilla.cfg
    '';
  });
in
{
  config = lib.mkIf cfg.enable {
    # Links, web pages and PDFs open in Zen; the live session of the ISO has no browser
    xdg.mime.defaultApplications = lib.mkIf (!cfg.live) (
      lib.genAttrs [
        "text/html"
        "application/xhtml+xml"
        "application/pdf"
        "x-scheme-handler/http"
        "x-scheme-handler/https"
      ] (_: "zen-beta.desktop")
    );

    environment.sessionVariables.BROWSER = lib.mkIf (!cfg.live) "zen-beta";

    environment.systemPackages = lib.optionals (!cfg.live) [ zen ];

    # Video is decoded by the graphics card where it can be. Mesa brings the drivers for that
    # for most cards; Intel's newer ones need this one.
    hardware.graphics.extraPackages = lib.mkIf (!cfg.live) [ pkgs.intel-media-driver ];

    # Zen takes the colors of the plate from the session's zen-userChrome.css and zen-userContent.css,
    # linked into chrome/ of every profile, and its settings from zen-user.js, linked as user.js.
    # As with GTK, a file of the user's own stays. Zen makes its profile at its first start, so
    # the path unit links it then; Zen reads the files when it starts, so they show from the
    # next start on.
    systemd.user.services."${id}-zen-colors" = {
      description = "Give Zen the colors of the session's theme";
      wantedBy = [ "default.target" ];
      serviceConfig.Type = "oneshot";
      path = [
        pkgs.coreutils
        pkgs.gnused
      ];
      script = ''
        [ -w "$HOME" ] || exit 0
        for ini in "$HOME/.config/zen/profiles.ini" "$HOME/.zen/profiles.ini"; do
          [ -r "$ini" ] || continue
          sed -n 's/^Path=//p' "$ini" | while IFS= read -r path; do
            case "$path" in
              /*) profile=$path ;;
              *) profile=''${ini%/*}/$path ;;
            esac
            [ -d "$profile" ] || continue
            mkdir -p "$profile/chrome"
            for name in chrome/userChrome.css chrome/userContent.css user.js; do
              target="$XDG_RUNTIME_DIR/${id}/theme/zen-''${name##*/}"
              file="$profile/$name"
              if [ -L "$file" ] && [ "$(readlink "$file")" = "$target" ]; then
                continue
              fi
              if [ -e "$file" ] || [ -L "$file" ]; then
                echo "$file is the user's own, left alone"
                continue
              fi
              ln -s "$target" "$file"
            done
          done
        done
      '';
    };
    systemd.user.paths."${id}-zen-colors" = {
      description = "Link the colors into a new Zen profile";
      wantedBy = [ "default.target" ];
      pathConfig.PathChanged = [
        "%h/.config/zen/profiles.ini"
        "%h/.zen/profiles.ini"
      ];
    };
  };
}
