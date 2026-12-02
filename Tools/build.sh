#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
bundle=$(bash Tools/build-final.sh | tail -1)
mkdir -p dist
archive="$PWD/dist/CueSpool.zip"
ditto -c -k --norsrc --keepParent "$bundle" "$archive"
printf '%s\n' "$bundle" "$archive"
