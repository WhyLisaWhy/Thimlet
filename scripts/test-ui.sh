#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
framework=$(bash scripts/prepare-sparkle.sh)
stage=$(mktemp -d /private/tmp/PersonalBoost-ui.XXXXXX)
trap 'rm -rf "$stage"' EXIT
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -emit-library -emit-module -module-name PersonalBoostCore Sources/PersonalBoostCore/*.swift -o "$stage/libPersonalBoostCore.dylib" -emit-module-path "$stage/PersonalBoostCore.swiftmodule"
app="$stage/PersonalBoostChecks.app"
mkdir -p "$app/Contents/MacOS"
sources=()
for source in Sources/PersonalBoost/*.swift; do
  if [[ "$source" != Sources/PersonalBoost/main.swift ]]; then sources+=("$source"); fi
done
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library -F "$(dirname "$framework")" -framework Sparkle -Xlinker -rpath -Xlinker "$(dirname "$framework")" -I "$stage" -L "$stage" -lPersonalBoostCore -Xlinker -rpath -Xlinker "$stage" "${sources[@]}" Tests/UIChecks.swift -o "$app/Contents/MacOS/PersonalBoostChecks"
python3 - "$app" <<'PY'
import plistlib,sys,uuid
from pathlib import Path
app=Path(sys.argv[1])
info=dict(CFBundleIdentifier='org.personalboost.uichecks.'+uuid.uuid4().hex,CFBundleExecutable='PersonalBoostChecks',CFBundleName='PersonalBoostChecks',CFBundlePackageType='APPL',CFBundleShortVersionString=Path('VERSION').read_text().strip(),LSUIElement=True)
(app/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
PY
"$app/Contents/MacOS/PersonalBoostChecks"
