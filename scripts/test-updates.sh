#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
framework=$(bash scripts/prepare-sparkle.sh)
swiftc -swift-version 5 -module-cache-path .cache/module -F "$(dirname "$framework")" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks Sources/Thimlet/UpdateController.swift Tests/UpdateFixture.swift -o .build-checks/update-fixture
python3 Tests/UpdateIntegrationChecks.py --framework "$framework" --executable .build-checks/update-fixture "$@"
