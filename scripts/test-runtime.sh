#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -emit-library -emit-module -module-name ThimletCore Sources/ThimletCore/*.swift -o .build-checks/libThimletCore.dylib -emit-module-path .build-checks/ThimletCore.swiftmodule
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library -I .build-checks -L .build-checks -lThimletCore -Xlinker -rpath -Xlinker @executable_path Sources/Thimlet/FinderBridge.swift Sources/Thimlet/BackgroundRuntime.swift Sources/Thimlet/ScreenshotWatcher.swift Sources/Thimlet/ScreenshotMarkupController.swift Tests/RuntimeTimerChecks.swift -o .build-checks/runtime-checks
.build-checks/runtime-checks
