#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" Sources/PersonalBoost/ScreenshotWatcher.swift Tests/ScreenshotWatcherChecks.swift -o .build-checks/screenshot-checks
.build-checks/screenshot-checks
