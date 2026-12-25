#!/bin/sh
# pointers.sh [OUT]: draws the pointers of the staff into shell/qml/cursors, or OUT if given, from
# pointers.py. It takes about two minutes. Run it after changing pointers.py; what it draws is kept
# in the repository.
set -eu
here=$(dirname "$(realpath "$0")")
repo=$(dirname "$(dirname "$here")")
out=$(realpath "${1:-$repo/shell/qml/cursors}")
python=$(nix build --no-link --print-out-paths --impure --expr "with (builtins.getFlake \"git+file://$repo\").inputs.nixpkgs.legacyPackages.\${builtins.currentSystem}; python3.withPackages (p: [ p.numpy p.pillow ])")
"$python/bin/python3" "$here/pointers.py" "$out"
