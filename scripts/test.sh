#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
checks=(Tests/BehaviorChecks.swift Tests/TestMain.swift)
flags=(-D CORE_CHECKS)
if [[ -f Tests/PersonalBoostCoreTests/FileOperationsChecks.swift ]]; then
  checks+=(Tests/PersonalBoostCoreTests/FileOperationsChecks.swift)
  flags+=(-D FILE_CHECKS)
fi
if [[ -f Tests/PreferenceChecks.swift ]]; then
  checks+=(Tests/PreferenceChecks.swift)
  flags+=(-D PREFERENCE_CHECKS)
fi
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" Sources/PersonalBoostCore/*.swift "${checks[@]}" "${flags[@]}" -o .build-checks/core-checks
.build-checks/core-checks
