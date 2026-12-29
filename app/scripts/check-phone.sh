#!/bin/bash
# Build both SDK variants with no signing identity, no real device and no project mutation.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
command -v xcodebuild >/dev/null
export COPYFILE_DISABLE=1
scratch=$(mktemp -d "${TMPDIR:-/tmp}/Kontur-iOS.XXXXXXXX")
trap 'test -z "$scratch" || /bin/rm -rf -- "$scratch"' EXIT
src="$scratch/src"
mkdir -p "$src/Phone/KonturPhone.xcodeproj"
cp Package.swift "$src/"
cp -R Sources Tests "$src/"
cp -R Phone/{Reader,Configuration.plist,CumulusStoreTests,CumulusUITests} "$src/Phone/"
cp Phone/KonturPhone.xcodeproj/project.pbxproj "$src/Phone/KonturPhone.xcodeproj/"
cp -R Phone/KonturPhone.xcodeproj/xcshareddata "$src/Phone/KonturPhone.xcodeproj/"
cd "$src"
build() {
    xcodebuild -quiet -project Phone/KonturPhone.xcodeproj -scheme KonturPhone \
        -configuration "$1" -destination "generic/platform=$2" -derivedDataPath "$scratch/derived" \
        -jobs 3 -disableAutomaticPackageResolution -skipPackageUpdates CODE_SIGNING_ALLOWED=NO build
    test -x "$scratch/derived/Build/Products/$1-$3/KonturPhone.app/KonturPhone"
    printf 'Built %s for %s without signing.\n' "$1" "$2"
}
build Debug 'iOS Simulator' iphonesimulator
build Release iOS iphoneos
