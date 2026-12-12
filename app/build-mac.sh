#!/bin/sh
# usage: ./build-mac.sh
# Ad-hoc signed Release build of the Mac app, zipped to $BUILD_ROOT/mac/HDrezka-mac.zip (default BUILD_ROOT: the repo's
# .build), log in $BUILD_ROOT/mac-release.log. Signing stays on (project.yml signs ad hoc): an unsigned app doesn't
# launch on Apple Silicon, so unlike build-ipa.sh this passes no CODE_SIGNING_ALLOWED=NO.
cd "$(dirname "$0")" || exit 1
BUILD_ROOT=${BUILD_ROOT:-$(cd .. && pwd)/.build}
OUT=$BUILD_ROOT/mac
./regen.sh || exit 1
rm -rf "$OUT" && mkdir -p "$OUT" || exit 1
xcodebuild archive -project HDrezka.xcodeproj -scheme HDrezkaMac -configuration Release -destination 'generic/platform=macOS' \
  -archivePath "$OUT/HDrezka.xcarchive" -derivedDataPath "$BUILD_ROOT/dd-mac-release" -clonedSourcePackagesDirPath "$BUILD_ROOT/spm" \
  -disableAutomaticPackageResolution HDREZKA_CI_BUILD="${HDREZKA_CI_BUILD:-0}" > "$BUILD_ROOT/mac-release.log" 2>&1 || {
  grep -E 'error:' "$BUILD_ROOT/mac-release.log" | sort -u | tail -40; tail -3 "$BUILD_ROOT/mac-release.log"; exit 1
}
ditto -c -k --keepParent "$OUT/HDrezka.xcarchive/Products/Applications/HDrezka.app" "$OUT/HDrezka-mac.zip" || exit 1
echo "$OUT/HDrezka-mac.zip"
