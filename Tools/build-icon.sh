#!/bin/bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
  printf 'Usage: %s /absolute/path/Icon.icns\n' "$0" >&2
  exit 2
fi

output="$1"
root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/cassette-icon.XXXXXX")"
trap 'rm -r -- "$scratch"' EXIT
iconset="$scratch/Cassette.iconset"
master="$scratch/master.png"
mkdir "$iconset"
sips -s format png "$root/Resources/Icon/signal.svg" --out "$master" >/dev/null
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$master" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  double=$((size * 2))
  sips -z "$double" "$double" "$master" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil --convert icns --output "$output" "$iconset"
