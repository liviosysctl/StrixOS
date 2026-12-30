#!/bin/sh
# Builds the firmware and writes it to the display: firmware/flash.sh [PORT]
# With `image OUT.bin` it writes a file instead, whole from address 0.
set -e
cd "$(dirname "$0")"
port=${1:-$(ls /dev/ttyACM* 2>/dev/null | head -1)}
export port file="${2:-}"
exec nix develop .#chip -c sh -ec '
cargo build --release
E=target/xtensa-esp32s3-none-elf/release/strix-desk-firmware
# A compiler once put the pieces of Reset in another order: the program never began, and the chip only started over
xtensa-esp32s3-elf-objdump -d --no-show-raw-insn "$E" | sed -n "/<Reset>:/,/^$/p" | grep -q "<main>" || { echo "Reset does not reach main, nothing is written" >&2; exit 1; }
FLASH="--chip esp32s3 --flash-size 16mb --flash-mode qio --flash-freq 80mhz"
if [ "$port" = image ]; then
    exec espflash save-image $FLASH --merge "$E" "$file"
fi
exec espflash flash $FLASH --port "$port" --non-interactive "$E"'
