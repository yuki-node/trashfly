#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/trashfly.app
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
stage=$(mktemp -d "${TMPDIR:-/tmp}/trashfly-dmg.XXXXXXXX")
mounted=false
cleanup() {
    if "$mounted"; then hdiutil detach "$stage/mount" || return; fi
    rm -rf -- "$stage"
}
trap cleanup EXIT

mkdir "$stage/files" "$stage/mount"
ditto "$app" "$stage/files/trashfly.app"
ln -s /Applications "$stage/files/Applications"
cp Resources/AppIcon.icns "$stage/files/.VolumeIcon.icns"
hdiutil create -quiet -volname trashfly -fs HFS+ -format UDRW -srcfolder "$stage/files" "$stage/writable.dmg"
hdiutil attach -quiet -nobrowse -mountpoint "$stage/mount" "$stage/writable.dmg"
mounted=true
xcrun SetFile -a C "$stage/mount"
hdiutil detach -quiet "$stage/mount"
mounted=false
hdiutil convert -quiet "$stage/writable.dmg" -format UDZO -o "$stage/trashfly.dmg"

# Finder keeps the local file icon in its resource fork. The volume icon travels inside the image.
echo "read 'icns' (-16455) \"Resources/AppIcon.icns\";" > "$stage/icon.r"
xcrun Rez "$stage/icon.r" -o "$stage/trashfly.dmg"
xcrun SetFile -a C "$stage/trashfly.dmg"
mv -f "$stage/trashfly.dmg" "build/trashfly-$version.dmg"
printf '%s\n' "$PWD/build/trashfly-$version.dmg"
