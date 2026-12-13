#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library Sources/Thimlet/KeepAwakeController.swift Tests/KeepAwakeChecks.swift -o .build-checks/keep-awake-checks
.build-checks/keep-awake-checks
