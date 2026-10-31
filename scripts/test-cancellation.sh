#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
swiftc -swift-version 5 -module-cache-path .cache/module -parse-as-library Sources/PersonalBoostCore/*.swift Tests/CancellationChecks.swift -o .build-checks/cancellation-checks
.build-checks/cancellation-checks
