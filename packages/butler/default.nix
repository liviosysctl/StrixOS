# The butler of the desktop: his drawing, his moods and his life at rest in Rust (core), and the module that brings him into
# QML (`import StrixLiving`, qml). The small display on the desk is drawn by the same core.
#
#   bin/<id>-taby                   tells that display what he does (line); the shell starts it
#   share/<id>-ui/qml/StrixLiving   beside the modules of the design system (packages/ui), for QML_IMPORT_PATH
{
  lib,
  stdenv,
  rustPlatform,
  cmake,
  ninja,
  qt6,
}:

let
  branding = import ../../branding.nix;
  inherit (branding) id;
  cargo = lib.importTOML ./Cargo.toml;
  inherit (cargo.workspace.package) version;

  face = rustPlatform.buildRustPackage {
    pname = "${id}-butler-face";
    inherit version;
    src = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./Cargo.toml
        ./Cargo.lock
        ./core
        ./face
        ./line
      ];
    };
    cargoLock.lockFile = ./Cargo.lock;
  };
in
stdenv.mkDerivation {
  pname = "${id}-butler";
  inherit version;
  src = ./qml;

  nativeBuildInputs = [
    cmake
    ninja
  ];
  buildInputs = [ qt6.qtdeclarative ];
  # Loaded by Quickshell, which has its Qt already
  dontWrapQtApps = true;

  cmakeFlags = [
    "-DBUTLER_FACE=${face}/lib/libstrix_butler_face.a"
    "-DQML_DIR=share/${id}-ui/qml"
  ];

  postInstall = ''
    install -Dm755 ${face}/bin/taby $out/bin/${id}-taby
  '';

  doInstallCheck = true;
  installCheckPhase = ''
    for file in qmldir strixliving.qmltypes libstrixliving.so; do
      test -s $out/share/${id}-ui/qml/StrixLiving/$file || { echo "missing: $file"; exit 1; }
    done
  '';

  passthru = { inherit face; };
  meta = {
    description = "The butler of ${branding.name} as a module for QML";
    license = lib.licenses.mit;
    platforms = lib.platforms.linux;
  };
}
