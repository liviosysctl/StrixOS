# ONLYOFFICE and the window of Strix with the chat: what only has to be evaluated, and the typefaces.
# Run with: nix flake check
{ self, pkgs }:

let
  inherit (pkgs) lib;
  branding = import ../branding.nix;
  inherit (branding) id;
  configs = self.nixosConfigurations;
  iso = configs."${id}-iso".config;
  reference = configs."${id}-reference".config;
  has = cfg: name: lib.any (p: lib.getName p == name) cfg.environment.systemPackages;
in
{
  # The Office opens the three kinds of the chat, may open a window at all (X11), starts dark and
  # asks for no help pages; the live system has none of it. In its typefaces every weight of Noto
  # Serif is a file of its own.
  office =
    let
      office = lib.findFirst (
        p: lib.getName p == "onlyoffice-desktopeditors"
      ) null reference.environment.systemPackages;
      opens = reference.xdg.mime.defaultApplications;
      kinds = [
        "spreadsheetml.sheet"
        "wordprocessingml.document"
        "presentationml.presentation"
      ];
      settings = reference.environment.etc."xdg/onlyoffice/DesktopEditors.conf".text;
    in
    assert office != null;
    assert lib.all (
      kind:
      opens."application/vnd.openxmlformats-officedocument.${kind}" == "onlyoffice-desktopeditors.desktop"
    ) kinds;
    assert lib.hasInfix "xwayland = { enabled = true }" reference.${id}.desktop.extraConfig;
    assert lib.hasInfix "UITheme=theme-night" settings && lib.hasInfix "helpUrl=file:" settings;
    assert !(has iso "onlyoffice-desktopeditors");
    pkgs.runCommand "check-office" { nativeBuildInputs = [ pkgs.fontconfig ]; } ''
      export HOME=$TMPDIR
      fc-scan --format '%{family[0]}, %{style[0]}, %{variable}\n' \
        ${office.typefaces}/share/fonts/truetype | sort | tee fonts
      for cut in Regular Bold Italic "Bold Italic"; do
        grep -qx "Noto Serif, $cut, False" fonts
      done
      grep -q "^Barlow, Regular," fonts
      grep -q "^Big Shoulders Display, " fonts
      if grep True fonts; then exit 1; fi
      grep -q "^Name=ONLYOFFICE$" ${office}/share/applications/onlyoffice-desktopeditors.desktop
      grep -q -- --system-title-bar ${office}/bin/onlyoffice-desktopeditors
      touch $out
    '';

  # The window comes from a private repository: a machine that did not ask for it is built without a
  # look into it. Everything here is one of those.
  chat =
    assert !reference.${id}.desktop.chat.enable && !(has reference "strix-desktop");
    assert !iso.${id}.desktop.chat.enable && !(has iso "strix-desktop");
    pkgs.runCommand "check-chat" { } "touch $out";
}
