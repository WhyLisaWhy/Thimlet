#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -emit-library -emit-module -module-name PersonalBoostCore Sources/PersonalBoostCore/*.swift -o .build-checks/libPersonalBoostCore.dylib -emit-module-path .build-checks/PersonalBoostCore.swiftmodule
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library -I .build-checks -L .build-checks -lPersonalBoostCore -Xlinker -rpath -Xlinker @executable_path Sources/PersonalBoost/FinderBridge.swift Sources/PersonalBoost/BackgroundRuntime.swift Sources/PersonalBoost/ScreenshotWatcher.swift Sources/PersonalBoost/ScreenshotMarkupController.swift Tests/RuntimeTimerChecks.swift -o .build-checks/runtime-checks
.build-checks/runtime-checks
