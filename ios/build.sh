#!/bin/bash
# Build without a developer account. The resulting device package must be signed before installation.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-$PWD/build}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"
tmp="$(mktemp -d "$out/stage.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
app="$tmp/Payload/Folio.app"
mkdir -p "$app/Web" "$out/ModuleCache"
cp ios/Info.plist "$app/"
plutil -lint "$app/Info.plist"
cp -R assets css fonts icons js vendor index.html manifest.webmanifest LICENSE COPYRIGHT "$app/Web/"
for icon in '60@2x:120' '60@3x:180' '76:76' '76@2x:152' '83@2x:167'; do
  pixels="${icon#*:}"
  sips -z "$pixels" "$pixels" icons/icon-512.png --out "$app/AppIcon${icon%:*}.png" >/dev/null
done
# All static app files are bundled. No service worker or stale HTTP bundles on upgrades.
cp sw.js "$app/Web/"
stamp="$(cd "$app/Web" && find . -type f -exec shasum -a 256 {} + | LC_ALL=C sort | shasum -a 256 | cut -d' ' -f1)"
plutil -insert FolioAssets -string "$stamp" "$app/Info.plist"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos swiftc -O -whole-module-optimization -swift-version 5 -parse-as-library \
  -target arm64-apple-ios17.0 -module-cache-path "$out/ModuleCache" -sdk "$sdk" \
  -module-name Folio -Xlinker -no_adhoc_codesign ios/Folio.swift ios/LocalAssets.swift -o "$app/Folio"
xcrun lipo "$app/Folio" -verify_arch arm64
name="Folio-1.0.5-iOS-arm64.ipa"
(cd "$tmp" && /usr/bin/zip -q -X -r "$name" Payload)
unzip -tq "$tmp/$name"
mv "$tmp/$name" "$out/$name"
shasum -a 256 "$out/$name"
