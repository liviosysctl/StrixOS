# The shell of the desktop as Quickshell runs it: shell/qml with its shaders compiled. Qt reads
# `sky.frag.qsb` beside the QML that names it, and Quickshell loads nothing from outside this folder.
#
#   $out   the folder for /etc/xdg/quickshell/<id>
{
  lib,
  runCommand,
  qt6,
}:

let
  branding = import ../../branding.nix;
in
runCommand "${branding.id}-shell"
  {
    nativeBuildInputs = [ qt6.qtshadertools ];
    meta = {
      description = "The shell of ${branding.name} for Quickshell";
      platforms = lib.platforms.linux;
    };
  }
  ''
    cp -r ${../../shell/qml} $out
    chmod -R u+w $out
    for shader in $out/*.frag; do
      qsb --qt6 -o $shader.qsb $shader
      rm $shader
    done
  ''
