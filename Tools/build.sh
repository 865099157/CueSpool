#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
bundle=$(bash Tools/build-final.sh | tail -1)
mkdir -p dist
archive="$PWD/dist/CueSpool-macOS.zip"
ditto -c -k --norsrc --noextattr --keepParent "$bundle" "$archive"
printf '%s\n' "$bundle" "$archive"
