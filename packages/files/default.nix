# Files, the file window of the desktop: <id>-files opens it (shell/qml/Files.qml, run by
# Quickshell), and it is the window behind the dialogs of every other program and behind "show in
# folder". Two crates belong to it:
#
#   helper/   what the window asks for: folders, copies, the trash. One process per window
#   portal/   <id>-files itself, and <id>-files-portal, which programs reach over the session bus
#
#   $out/bin/<id>-files              [FOLDER|FILE|ADDRESS...] | --show PATH... | --ask FILE
#   $out/libexec/<id>-files-portal   started by the session bus (modules/desktop/files.nix)
#   $out/share                       the desktop entry, the services of the bus, the portal
#
# The programs the window starts for the person (the terminal, the editor, whatever opens a file)
# come from the session's PATH; what it needs itself is behind that. The unit tests of both crates
# and those of the portal on a bus of its own run while building.
{
  lib,
  callPackage,
  rustPlatform,
  runCommand,
  makeWrapper,
  makeDesktopItem,
  pkg-config,
  _7zz,
  bzip2,
  coreutils,
  dbus,
  ffmpegthumbnailer,
  git,
  glib,
  gzip,
  libarchive,
  poppler-utils,
  qt6,
  quickshell,
  udisks,
  wl-clipboard,
  xdg-utils,
  xz,
  zstd,
  # The folder with Files.qml
  shell ? callPackage ../shell { },
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;

  crate =
    folder: more: attrs:
    let
      cargo = lib.importTOML (folder + "/Cargo.toml");
    in
    rustPlatform.buildRustPackage (
      {
        pname = cargo.package.name;
        inherit (cargo.package) version;
        src = lib.fileset.toSource {
          root = folder;
          fileset = lib.fileset.unions (
            [
              (folder + "/Cargo.toml")
              (folder + "/Cargo.lock")
              (folder + "/src")
            ]
            ++ more
          );
        };
        cargoLock.lockFile = folder + "/Cargo.lock";
        meta = {
          inherit (cargo.package) description;
          license = lib.licenses.mit;
          platforms = lib.platforms.linux;
          mainProgram = cargo.package.name;
        };
      }
      // attrs
    );

  # What the helper starts: thumbnails, archives, phones and shares, sticks, the clipboard.
  # bsdtar (libarchive) reads nearly every archive, 7-Zip the 7z with a password. A file that is
  # packed alone (.gz, .xz, .zst, .bz2) gets the program of its kind and not bsdcat, which also
  # undoes what it recognises further in: of a letter with a file in it, it leaves only that file
  helperTools = [
    _7zz
    bzip2
    coreutils
    ffmpegthumbnailer
    git
    glib
    gzip
    libarchive
    poppler-utils
    udisks
    wl-clipboard
    xz
    zstd
  ];

  helper = crate ./helper [ ] {
    # The tests pack and unpack for real, and the trash looks where the home is
    nativeCheckInputs = helperTools;
    preCheck = ''
      export HOME=$TMPDIR/home
      mkdir $HOME
    '';
  };

  portal =
    crate ./portal
      [
        # tests/window.sh stands in for the window, data/ is what the bus reads
        ./portal/data
        ./portal/tests
      ]
      {
        nativeBuildInputs = [ pkg-config ];
        buildInputs = [ dbus ];
        nativeCheckInputs = [ dbus ];
      };

  # What it opens beside folders. An archive is shown in its folder, with the look into it: the
  # kinds the helper calls one (helper/src/main.rs)
  archives = [
    "application/zip"
    "application/x-tar"
    "application/gzip"
    "application/x-gzip"
    "application/x-compressed-tar"
    "application/x-xz"
    "application/x-xz-compressed-tar"
    "application/x-bzip"
    "application/x-bzip2"
    "application/x-bzip-compressed-tar"
    "application/x-bzip2-compressed-tar"
    "application/zstd"
    "application/x-zstd-compressed-tar"
    "application/x-7z-compressed"
    "application/vnd.rar"
  ];

  entry = makeDesktopItem {
    name = "${id}-files";
    desktopName = "Files";
    comment = "Folders, drives, phones and the trash";
    exec = "${id}-files %U";
    icon = "${id}-files";
    startupNotify = true;
    startupWMClass = "${id}-files";
    keywords = [
      "folder"
      "file manager"
      "explorer"
      "disk"
      "drive"
      "filesystem"
    ];
    categories = [
      "System"
      "FileManager"
    ];
    mimeTypes = [
      "inode/directory"
      "x-scheme-handler/trash"
    ]
    ++ archives;
    actions.trash = {
      name = "Trash";
      exec = "${id}-files trash:";
    };
  };
in
runCommand "${id}-files"
  {
    nativeBuildInputs = [ makeWrapper ];
    passthru = { inherit archives helper portal; };
    meta = {
      description = "The file window of ${branding.name}";
      license = lib.licenses.mit;
      platforms = lib.platforms.linux;
      mainProgram = "${id}-files";
    };
  }
  ''
    test -s ${shell}/Files.qml || { echo "the shell has no Files.qml"; exit 1; }

    makeWrapper ${lib.getExe helper} $out/libexec/${id}-files-helper \
      --prefix PATH : ${lib.makeBinPath helperTools}

    # Set and not only given as a default: a terminal opened from the window of an older version
    # hands down that one's
    makeWrapper ${lib.getExe portal} $out/bin/${id}-files \
      --inherit-argv0 \
      --set FILES_WINDOW ${shell}/Files.qml \
      --set FILES_HELPER $out/libexec/${id}-files-helper \
      --set-default QML_IMPORT_PATH /run/current-system/sw/share/${id}-ui/qml \
      --prefix QT_PLUGIN_PATH : ${qt6.qtimageformats}/${qt6.qtbase.qtPluginPrefix} \
      --suffix PATH : ${
        lib.makeBinPath [
          quickshell
          glib
          wl-clipboard
          xdg-utils
        ]
      }

    makeWrapper ${lib.getExe portal} $out/libexec/${id}-files-portal \
      --argv0 ${id}-files-portal \
      --set-default FILES_COMMAND $out/bin/${id}-files

    mkdir -p $out/share/dbus-1/services $out/share/xdg-desktop-portal/portals
    cp -r ${entry}/share/applications $out/share/
    # The bus wants the name of a file to be the name in it
    fill() {
      substitute ${./portal/data}/$1 $2 \
        --subst-var-by id ${id} \
        --subst-var-by program $out/libexec/${id}-files-portal
    }
    fill dbus-manager.service $out/share/dbus-1/services/org.freedesktop.FileManager1.service
    fill dbus-portal.service $out/share/dbus-1/services/org.freedesktop.impl.portal.desktop.${id}.service
    fill files.portal $out/share/xdg-desktop-portal/portals/${id}.portal
    ! grep -r '@[a-z]*@' $out/share
  ''
