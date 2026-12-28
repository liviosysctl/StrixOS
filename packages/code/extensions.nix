# The extensions that come with the editor. They lie in its own folder in the store, so nothing is installed into the
# profile of the person, and their version is that of the lock file.
{ vscode-extensions, openVsx }:
(with vscode-extensions; [
  # Nix, Rust, TOML, Lua, Kotlin
  jnoortheen.nix-ide
  rust-lang.rust-analyzer
  tamasfe.even-better-toml
  sumneko.lua
  mathiasfrohlich.kotlin
  # Shell scripts: checked and laid out
  timonwong.shellcheck
  mkhl.shfmt
  # The tools of a project (.envrc) and its rules for spaces (.editorconfig)
  mkhl.direnv
  editorconfig.editorconfig
  # A mistake is written beside its line
  usernamehw.errorlens
  anthropic.claude-code
])
++ map openVsx [
  # QML, by the makers of Qt
  {
    publisher = "theqtcompany";
    name = "qt-core";
    version = "1.17.1";
    hash = "13rcr99vymqcbxh0ddypsn59s6n6sy1v4wfc0p4c504jiqf8ra36";
  }
  {
    publisher = "theqtcompany";
    name = "qt-qml";
    version = "1.17.1";
    hash = "11hlwg5x17lffcakc4gf2wx87q8la946kcr2g20w2sfli0rfq06i";
  }
  # The shaders of StrixUI
  {
    publisher = "slevesque";
    name = "shader";
    version = "1.1.5";
    hash = "0a1pk51v9m0696cfklhya1p2li89knjn85vc5i7p5wplj7zr0fj3";
  }
]
