#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

stage=$(mktemp -d "${TMPDIR:-/tmp}/trashfly-build.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
bundle="$stage/trashfly.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" build/ModuleCache

cp Resources/Info.plist "$contents/Info.plist"
cp Resources/AppIcon.icns "$contents/Resources/AppIcon.icns"
minimum=$(plutil -extract LSMinimumSystemVersion raw "$contents/Info.plist")
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -O -module-cache-path build/ModuleCache \
        -target "$arch-apple-macos$minimum" Sources/*.swift -o "$stage/trashfly-$arch"
done
xcrun lipo -create "$stage/trashfly-arm64" "$stage/trashfly-x86_64" -output "$contents/MacOS/trashfly"

app_signing=(--sign -)
if [[ -n "${APP_SIGNING_IDENTITY:-}${NOTARYTOOL_PROFILE:-}" ]]; then
    : "${APP_SIGNING_IDENTITY:?Set a Developer ID Application signing identity}"
    app_signing=(--timestamp --sign "$APP_SIGNING_IDENTITY")
fi
codesign --force --options runtime "${app_signing[@]}" --entitlements Resources/trashfly.entitlements "$bundle"
codesign --verify --strict --all-architectures "$bundle"

ditto "$bundle" build/trashfly.app
codesign --verify --strict --all-architectures build/trashfly.app
./scripts/build-dmg.sh
