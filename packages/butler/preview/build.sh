#!/bin/sh
# Builds the page with the program in it: preview/build.sh OUT.html (inside `nix develop ./firmware`)
set -e
cd "$(dirname "$0")"
cargo build --release
cargo build --release --lib --target wasm32-unknown-unknown
./target/release/page target/wasm32-unknown-unknown/release/strix_butler_preview.wasm page.html "$1"
