# The Rust compiler of Espressif for the Xtensa cores, and the linker it needs. Upstream Rust does not know them
{
  stdenv,
  fetchurl,
  autoPatchelfHook,
  zlib,
  ...
}:
let
  version = "1.100.0.0";
  gcc = "16.2.0_20261109";
  source = "https://github.com/esp-rs/rust-build/releases/download/v${version}";
in
{
  rust = stdenv.mkDerivation {
    pname = "rust-xtensa";
    inherit version;
    srcs = [
      (fetchurl {
        url = "${source}/rust-${version}-x86_64-unknown-linux-gnu.tar.xz";
        hash = "sha256-Wp+tPi+ELdcnGeR+ONWNdt+44mB0xkEIPgLX9mo0Cgw=";
      })
      (fetchurl {
        url = "${source}/rust-src-${version}.tar.xz";
        hash = "sha256-vsSi59kUwjc5H53aH1MJddkv2m+xWzx8zDBTyxFvnU4=";
      })
    ];
    sourceRoot = ".";
    nativeBuildInputs = [ autoPatchelfHook ];
    buildInputs = [
      stdenv.cc.cc.lib
      zlib
    ];
    installPhase = ''
      runHook preInstall
      bash rust-nightly-x86_64-unknown-linux-gnu/install.sh --prefix=$out --disable-ldconfig \
        --components=rustc,cargo,rustfmt-preview,clippy-preview,rust-std-x86_64-unknown-linux-gnu
      bash rust-src-nightly/install.sh --prefix=$out --disable-ldconfig
      runHook postInstall
    '';
    dontStrip = true;
  };

  linker = stdenv.mkDerivation {
    pname = "xtensa-esp-elf";
    version = gcc;
    src = fetchurl {
      url = "https://github.com/espressif/crosstool-NG/releases/download/esp-${gcc}/xtensa-esp-elf-${gcc}-x86_64-linux-gnu.tar.xz";
      hash = "sha256-CFCY0C1Wx7LIlCzLPJNLYQrbV6pbaH4/wfxOJrjy/kA=";
    };
    nativeBuildInputs = [ autoPatchelfHook ];
    buildInputs = [
      stdenv.cc.cc.lib
      zlib
    ];
    installPhase = ''
      runHook preInstall
      mkdir -p $out
      cp -r . $out/
      runHook postInstall
    '';
    autoPatchelfIgnoreMissingDeps = true;
    dontStrip = true;
  };
}
