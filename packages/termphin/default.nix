# Termphin, an SSH client (GPL-3.0-or-later, Flutter), built from the source of a tagged release.
# It is not in nixpkgs. What the upstream build does that this one does not:
#   - no Firebase project is defined (the build gets no FIREBASE_* values), so analytics, crash
#     reports, push and sign-in cannot start; the code for them is in the binary but has no target
#   - it does not update itself: self-update only runs from an AppImage or from the folder of the
#     upstream install script, and a store path is neither
#   - the server helper (termphin-agent) is off until it is turned on in Settings; upstream
#     would upload it to every server on the first connection
#   - the helper that ships inside the app (for "This computer" and for uploading to a server) is
#     built from its source at the release the app names, not the binary upstream committed
{
  lib,
  flutter,
  runCommand,
  rustPlatform,
  gzip,
  fetchFromGitHub,
  makeDesktopItem,
  copyDesktopItems,
  libsecret,
  libayatana-appindicator,
  jsoncpp,
  gtk3,
  libx11,
  libxi,
  pkg-config,
}:

let
  version = "1.20.0";

  # The helper that runs on this computer for the "This computer" sessions, built from the source
  # of the release the manifest names (0.26.0) instead of taking the binary upstream committed.
  agent = rustPlatform.buildRustPackage {
    pname = "termphin-agent";
    version = "0.26.0";
    src = fetchFromGitHub {
      owner = "Termphin";
      repo = "termphin-agent";
      tag = "v0.26.0";
      hash = "sha256-jHuPPI1FIA+ziK5qAYk7VCygnl/Ow2LyvJZR9/sW5t8=";
    };
    cargoHash = "sha256-PiaNumDNTqHZb/HgIYkR52Otk6VGQccLwR5Ub/xjMCI=";
    doCheck = false;
    meta.license = lib.licenses.mit;
  };
in
flutter.buildFlutterApplication (finalAttrs: {
  pname = "termphin";
  inherit version;

  src = fetchFromGitHub {
    owner = "Termphin";
    repo = "Termphin";
    tag = "v${version}";
    hash = "sha256-2ZTeIM6MpFw2Fsmg6kpRKPG6g3GfQac9ZxTtELzKfcs=";
  };

  pubspecLock = lib.importJSON ./pubspec.lock.json;

  postPatch = ''
    # The helper is off until the user turns it on.
    sed -i '/^final Setting<bool> remoteAgentSetting/,/^);/ s/fallback: true/fallback: false/' \
      lib/services/ssh/ssh_session_manager.dart
    grep -q 'fallback: false' lib/services/ssh/ssh_session_manager.dart

    # The helper binaries upstream committed are not used: this computer's is built above, and
    # the ones for other systems are dropped. The manifest names what is left.
    dir=assets/termphin-agent
    rm $dir/*.gz
    gzip -9n < ${agent}/bin/termphin-agent > $dir/termphin-agent-x86_64.gz
    sum=$(sha256sum $dir/termphin-agent-x86_64.gz | cut -d' ' -f1)
    printf 'version=%s\nprotocol=1\nx86_64.file=termphin-agent-x86_64.gz\nx86_64.sha256=%s\n' \
      ${agent.version} "$sum" > $dir/manifest.properties
  '';

  # The build hook of nativeapi calls pkg-config itself, and Flutter hands a hook only a few
  # variables: PKG_CONFIG_PATH is not among them. A pkg-config that carries the path makes it work.
  preBuild = ''
    mkdir -p "$TMPDIR/shim"
    {
      echo '#!/bin/sh'
      env | grep '^PKG_CONFIG' | sed "s/^/export /; s/=/='/; s/\$/'/"
      echo "exec $(command -v pkg-config) \"\$@\""
    } > "$TMPDIR/shim/pkg-config"
    chmod +x "$TMPDIR/shim/pkg-config"
    export PATH="$TMPDIR/shim:$PATH"
  '';

  nativeBuildInputs = [
    copyDesktopItems
    pkg-config
  ];
  buildInputs = [
    libsecret
    libayatana-appindicator
    jsoncpp
    gtk3
    libx11
    libxi
  ];

  desktopItems = [
    (makeDesktopItem {
      name = "dev.termphin.termphin";
      desktopName = "Termphin";
      genericName = "SSH client";
      comment = "SSH client with sessions that survive a dropped connection";
      exec = "termphin";
      icon = "termphin";
      categories = [
        "Network"
        "RemoteAccess"
      ];
      startupWMClass = "dev.termphin.termphin";
      keywords = [
        "ssh"
        "terminal"
        "server"
      ];
    })
  ];

  postInstall = ''
    install -Dm644 assets/icons/termphin_icon.png $out/share/icons/hicolor/1024x1024/apps/termphin.png
  '';

  passthru = {
    inherit agent;

    # Not part of the build: the import of the app itself takes a server list (StrixLAB's
    # termphin-servers.json) as it is. nix build --impure --expr with the list as the argument.
    serversImportCheck =
      servers:
      finalAttrs.finalPackage.overrideAttrs (old: {
        pname = "termphin-servers-import-check";
        doCheck = true;
        checkPhase = ''
          mkdir -p test/services/backup
          cp ${./servers-import-test.dart} test/services/backup/servers_import_test.dart
          flutter test --dart-define=SERVERS=${servers} test/services/backup/servers_import_test.dart
        '';
      });
  };

  meta = {
    description = "SSH client whose sessions survive a dropped connection";
    homepage = "https://termphin.dev";
    license = lib.licenses.gpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "termphin";
  };
})
