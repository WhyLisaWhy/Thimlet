#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -emit-library -emit-module -module-name ThimletCore Sources/ThimletCore/*.swift -o .build-checks/libThimletCore.dylib -emit-module-path .build-checks/ThimletCore.swiftmodule
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library -D SERVICE_ADAPTER_CHECKS -I .build-checks -L .build-checks -lThimletCore -Xlinker -rpath -Xlinker @executable_path Sources/Thimlet/FinderBridge.swift Sources/Thimlet/SystemPreferences.swift Sources/Thimlet/FileTools.swift Sources/Thimlet/ServicesProvider.swift Sources/Thimlet/ComparisonWindow.swift Tests/ServiceAdapterChecks.swift -o .build-checks/service-checks
.build-checks/service-checks
