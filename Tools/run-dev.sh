#!/bin/bash
set -euo pipefail
cd -- "$(dirname -- "$0")/.."
mkdir -p .build
xcrun swiftc -O -whole-module-optimization -swift-version 5 -target arm64-apple-macosx14.0 \
  Sources/*.swift -o .build/BGMWorkbench-dev
exec "$PWD/.build/BGMWorkbench-dev"
