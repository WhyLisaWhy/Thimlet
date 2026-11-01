#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift package --disable-sandbox --scratch-path .build-deps --cache-path .cache/swiftpm resolve >&2
python3 scripts/locate_sparkle.py .build-deps
