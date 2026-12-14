#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
device=$1
app=build/share-fixture/ShareHost.app
mkdir -p "$app"
xcrun --sdk iphonesimulator swiftc -parse-as-library -target arm64-apple-ios18.0-simulator -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" Tests/Fixtures/ShareHost.swift -o "$app/ShareHost"
cat >"$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>ShareHost</string>
  <key>CFBundleExecutable</key><string>ShareHost</string>
  <key>CFBundleIdentifier</key><string>com.aaronmakhoffman.doitdone.sharefixture</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleSupportedPlatforms</key><array><string>iPhoneSimulator</string></array>
  <key>UILaunchScreen</key><dict/>
  <key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict>
</plist>
PLIST
codesign --force --sign - "$app"
xcrun simctl install "$device" "$app"
