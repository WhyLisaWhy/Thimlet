#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/test.sh
bash scripts/test-cancellation.sh
bash scripts/test-services.sh
bash scripts/test-ui.sh
bash scripts/test-updates.sh
bash scripts/test-screenshots.sh
bash scripts/test-runtime.sh
bash scripts/test-keep-awake.sh
python3 Tests/PackagingChecks.py
python3 Tests/ExportChecks.py
python3 Tests/ReleaseGuardChecks.py
