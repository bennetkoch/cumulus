#!/bin/bash
# Run the same StoreKit test in a disposable macOS host, separate from the
# installed app and any iOS simulator runtime. Only SKTestSession can buy.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
mkdir -p .build
host="$(mktemp -d "$PWD/.build/store-host.XXXXXXXX")"
mkdir -p "$host"/{Reader,CumulusUITests,StoreHost.xcodeproj/xcshareddata/xcschemes}
cp -R Phone/CumulusStoreTests "$host/"
cat > "$host/Reader/App.swift" <<'SWIFT'
import AppKit
import SwiftUI
import KonturCore

@main struct LocalHost: App {
    @StateObject private var store=CumulusBilling()
    var body: some Scene { Settings { EmptyView().environmentObject(store) } }
}
SWIFT
python3 - "$host" <<'PY'
from pathlib import Path
import sys,re,xml.etree.ElementTree as ET
source=Path("Phone/KonturPhone.xcodeproj")
proj=Path(sys.argv[1])/"StoreHost.xcodeproj"
s=(source/"project.pbxproj").read_text().replace("KonturPhone","StoreHost")
s=s.replace('com.bennetkoch.cumulus','local.cumulus.storehost').replace("relativePath = ..;","relativePath = ../..;")
s=s.replace("iphoneos iphonesimulator","macosx").replace("SDKROOT = iphoneos","SDKROOT = macosx")
s=s.replace("IPHONEOS_DEPLOYMENT_TARGET = 17.0","MACOSX_DEPLOYMENT_TARGET = 14.0")
s=s.replace("TARGETED_DEVICE_FAMILY = 1;","")
s=s.replace("StoreHost.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/StoreHost","StoreHost.app/Contents/MacOS/StoreHost")
s=re.sub(r"^            (?:INFOPLIST_|ASSETCATALOG_|SUPPORTS_MACCATALYST).*?\n","",s,flags=re.M)
s=s.replace("GENERATE_INFOPLIST_FILE = YES;","GENERATE_INFOPLIST_FILE = YES; CODE_SIGN_IDENTITY = \"-\";")
(proj/"project.pbxproj").write_text(s)
xml=ET.fromstring((source/"xcshareddata/xcschemes/KonturPhone.xcscheme").read_text().replace("KonturPhone","StoreHost"))
for node in xml.iter():
 for item in list(node):
  if item.tag in ("BuildActionEntry","TestableReference") and item.find("BuildableReference").get("BlueprintName")=="CumulusUITests":
   node.remove(item)
ET.ElementTree(xml).write(proj/"xcshareddata/xcschemes/StoreHost.xcscheme",encoding="utf-8",xml_declaration=True)
PY
xcodebuild test -project "$host/StoreHost.xcodeproj" -scheme StoreHost \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath "$host/Derived" \
  -parallel-testing-enabled NO -jobs 3 -only-testing:CumulusStoreTests ONLY_ACTIVE_ARCH=YES ARCHS="$(uname -m)"
