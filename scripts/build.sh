#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

stage=$(mktemp -d "${TMPDIR:-/tmp}/trashfly-build.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
bundle="$stage/payload/trashfly.app"
contents="$bundle/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources" build/ModuleCache

cp Resources/Info.plist "$contents/Info.plist"
cp Resources/AppIcon.icns "$contents/Resources/AppIcon.icns"
version=$(plutil -extract CFBundleShortVersionString raw "$contents/Info.plist")
minimum=$(plutil -extract LSMinimumSystemVersion raw "$contents/Info.plist")
for arch in arm64 x86_64; do
    xcrun swiftc -swift-version 5 -O -module-cache-path build/ModuleCache \
        -target "$arch-apple-macos$minimum" Sources/*.swift -o "$stage/trashfly-$arch"
done
xcrun lipo -create "$stage/trashfly-arm64" "$stage/trashfly-x86_64" -output "$contents/MacOS/trashfly"

app_signing=(--sign -)
installer_signing=()
if [[ -n "${APP_SIGNING_IDENTITY:-}${INSTALLER_SIGNING_IDENTITY:-}${NOTARYTOOL_PROFILE:-}" ]]; then
    : "${APP_SIGNING_IDENTITY:?Set a Developer ID Application signing identity}"
    : "${INSTALLER_SIGNING_IDENTITY:?Set a Developer ID Installer signing identity}"
    app_signing=(--timestamp --sign "$APP_SIGNING_IDENTITY")
    installer_signing=(--sign "$INSTALLER_SIGNING_IDENTITY")
fi
codesign --force --options runtime "${app_signing[@]}" --entitlements Resources/trashfly.entitlements "$bundle"
codesign --verify --strict --all-architectures "$bundle"

pkgbuild --analyze --root "$stage/payload" "$stage/components.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$stage/components.plist"
pkgbuild --root "$stage/payload" --component-plist "$stage/components.plist" \
    --identifier local.trashfly.companion.pkg --version "$version" --install-location /Applications \
    "$stage/trashfly-component.pkg"

mkdir -p "$stage/art"
sips -s format png -z 100 100 Resources/AppIcon.icns --out "$stage/art/trashfly.png" >/dev/null
installer="trashfly.pkg"
productbuild --distribution Installer/Distribution.xml --resources "$stage/art" --package-path "$stage" \
    ${installer_signing[@]+"${installer_signing[@]}"} "$stage/$installer"
if [[ -n "${NOTARYTOOL_PROFILE:-}" ]]; then
    xcrun notarytool submit "$stage/$installer" --keychain-profile "$NOTARYTOOL_PROFILE" --wait
    xcrun stapler staple "$stage/$installer"
    xcrun stapler validate "$stage/$installer"
fi
ditto "$bundle" build/trashfly.app
codesign --verify --strict --all-architectures build/trashfly.app
# Finder stores a custom file icon in the resource fork and FinderInfo flags.
# A macOS ZIP carries both across a plain HTTP download.
echo "read 'icns' (-16455) \"Resources/AppIcon.icns\";" > "$stage/icon.r"
xcrun Rez "$stage/icon.r" -o "$stage/$installer"
xcrun SetFile -a C "$stage/$installer"
ditto -c -k --rsrc --sequesterRsrc "$stage/$installer" "$stage/trashfly.pkg.zip"
mv -f "$stage/$installer" "build/trashfly-$version.pkg"
mv -f "$stage/trashfly.pkg.zip" "build/trashfly-$version.pkg.zip"
printf '%s\n' "$PWD/build/trashfly-$version.pkg" "$PWD/build/trashfly-$version.pkg.zip"
./scripts/build-dmg.sh
