#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build-checks .cache/module
export CLANG_MODULE_CACHE_PATH="$PWD/.cache/module"
framework=$(bash scripts/prepare-sparkle.sh)
stage=$(mktemp -d /private/tmp/Thimlet-ui.XXXXXX)
trap 'rm -rf "$stage"' EXIT
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -emit-library -emit-module -module-name ThimletCore Sources/ThimletCore/*.swift -o "$stage/libThimletCore.dylib" -emit-module-path "$stage/ThimletCore.swiftmodule"
app="$stage/ThimletChecks.app"
mkdir -p "$app/Contents/MacOS"
sources=()
for source in Sources/Thimlet/*.swift; do
  if [[ "$source" != Sources/Thimlet/main.swift ]]; then sources+=("$source"); fi
done
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -parse-as-library -F "$(dirname "$framework")" -framework Sparkle -Xlinker -rpath -Xlinker "$(dirname "$framework")" -I "$stage" -L "$stage" -lThimletCore -Xlinker -rpath -Xlinker "$stage" "${sources[@]}" Tests/UIChecks.swift -o "$app/Contents/MacOS/ThimletChecks"
python3 - "$app" <<'PY'
import plistlib,sys,uuid
from pathlib import Path
app=Path(sys.argv[1])
info=dict(CFBundleIdentifier='org.thimlet.uichecks.'+uuid.uuid4().hex,CFBundleExecutable='ThimletChecks',CFBundleName='ThimletChecks',CFBundlePackageType='APPL',CFBundleShortVersionString=Path('VERSION').read_text().strip(),LSUIElement=True)
(app/'Contents/Info.plist').write_bytes(plistlib.dumps(info))
PY
result=0
"$app/Contents/MacOS/ThimletChecks" > "$stage/checks.log" 2>&1 || result=$?
cat "$stage/checks.log"
if [[ "$result" != 0 ]]; then exit "$result"; fi
if ! grep -qx 'ALL ISOLATED UI CHECKS PASSED' "$stage/checks.log"; then
  echo 'UI checks exited without completing the full suite' >&2
  exit 1
fi
