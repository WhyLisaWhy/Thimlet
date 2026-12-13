#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
arch="${ARCH:-$(uname -m)}"
case "$arch" in arm64|x86_64) ;; *) echo "ARCH must be arm64 or x86_64" >&2; exit 1 ;; esac
version=$(tr -d '\n' < VERSION)
output="${1:-$root/dist/Thimlet-$version-$arch.zip}"
output=$(python3 -c 'import os,sys; print(os.path.abspath(sys.argv[1]))' "$output")
if [[ -e "$output" || -L "$output" || -e "$output.sha256" || -L "$output.sha256" ]]; then
  echo "Refusing to replace an existing output or checksum: $output" >&2
  exit 1
fi
identity="${SIGN_IDENTITY:--}"
sign_args=(--identity "$identity")
# Local checkout only. Clean exports and CI have no private signing identity.
if [[ -z "${SIGN_IDENTITY:-}" && -e .git ]]; then
  if fingerprint=$(git config --local --get thimlet.selfSignedIdentity); then
    [[ "$fingerprint" =~ ^[a-fA-F0-9]{40}$ ]] || { echo "Invalid Thimlet signing fingerprint" >&2; exit 1; }
    sign_args=(--self-signed "$fingerprint")
  elif [[ $? != 1 ]]; then
    echo "Cannot read signing configuration" >&2
    exit 1
  fi
fi
if [[ -n "${NOTARY_PROFILE:-}" && "$identity" == - ]]; then
  echo "Notarization requires an explicitly supplied signing identity" >&2
  exit 1
fi
if [[ "${THIMLET_RELEASE:-0}" == 1 ]]; then
  pinned=$(python3 -c 'import sys; sys.path.insert(0, "scripts"); from release_identity import SIGNER; print(SIGNER)')
  if [[ "${sign_args[0]}" != --self-signed || "$(echo "${sign_args[1]}" | tr '[:lower:]' '[:upper:]')" != "$pinned" ]]; then
    echo "Public release requires the pinned Thimlet signing identity" >&2
    exit 1
  fi
fi
stage=$(mktemp -d /private/tmp/Thimlet-build.XXXXXX)
trap 'rm -rf "$stage"' EXIT
python3 scripts/export_source.py --source "$root" --output "$stage/source"
cd "$stage/source"
export CLANG_MODULE_CACHE_PATH="$stage/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
# Reuse SwiftPM's checksum-verified download cache; compilation remains isolated.
package_cache="$root/.cache/swiftpm"
mkdir -p "$package_cache"
# Swift Build can pass only --sysroot to Clang, leaving the deployment
# target in both version fields. Give the link driver the SDK explicitly.
sdk_path=$(xcrun --sdk macosx --show-sdk-path)
THIMLET_EXPECTED_SDK=$(xcrun --sdk macosx --show-sdk-version)
export THIMLET_EXPECTED_SDK
build=(swift build --disable-sandbox --scratch-path "$stage/build" --cache-path "$package_cache"
       --arch "$arch" -c release
       -Xswiftc -Osize -Xswiftc -whole-module-optimization
       -Xlinker -dead_strip
       -Xswiftc -Xclang-linker -Xswiftc -isysroot
       -Xswiftc -Xclang-linker -Xswiftc "$sdk_path")
"${build[@]}" -j 4
executable="$("${build[@]}" --show-bin-path)/Thimlet"
strip -x "$executable"
cat > "$stage/catalog.swift" <<'SWIFT'
import Foundation
@main struct Catalog {
    static func main() throws {
        let records = ServiceAction.allCases.map { ["id": $0.rawValue, "title": $0.title] }
        let data = try JSONSerialization.data(withJSONObject: records, options: [.sortedKeys])
        print(String(decoding: data, as: UTF8.self))
    }
}
SWIFT
swiftc -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" Sources/ThimletCore/ServiceCatalog.swift "$stage/catalog.swift" -o "$stage/catalog"
"$stage/catalog" > "$stage/catalog.json"
staged_app="$stage/Thimlet.app"
mkdir -p "$staged_app/Contents/Resources"
swiftc -O -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" Sources/Thimlet/Brand.swift scripts/MakeIcon.swift -lz -o "$stage/make-icon"
"$stage/make-icon" "$staged_app/Contents/Resources/AppIcon.icns"
framework=$(python3 scripts/locate_sparkle.py "$stage/build")
python3 scripts/make_bundle.py --executable "$executable" --catalog "$stage/catalog.json" --output "$staged_app" --arch "$arch" --framework "$framework"
python3 scripts/sign_bundle.py "$staged_app" "${sign_args[@]}"
if [[ "${THIMLET_RELEASE:-0}" == 1 ]]; then
  python3 -c 'import sys; sys.path.insert(0, "scripts"); from release_identity import verify_release_identity; verify_release_identity(sys.argv[1])' "$staged_app"
fi
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  ditto -c -k --keepParent "$staged_app" "$stage/notary.zip"
  xcrun notarytool submit "$stage/notary.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$staged_app"
  xcrun stapler validate "$staged_app"
fi
checks=(--arch "$arch")
if [[ "$arch" != "$(uname -m)" ]]; then checks+=(--structural); fi
python3 Tests/check_bundle.py "$staged_app" "${checks[@]}"
python3 scripts/deliver_bundle.py --app "$staged_app" --output "$output"
if [[ "$output" == *.zip ]]; then python3 scripts/check_archive.py "$output" --arch "$arch"; fi
