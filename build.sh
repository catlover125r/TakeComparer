#!/bin/bash
# Builds TakeComparer.app and installs it to /Applications

set -e

SDK=$(xcrun --sdk macosx --show-sdk-path)

swiftc -sdk "$SDK" \
  -target arm64-apple-macosx13.0 \
  -O TakeComparer.swift \
  -o /tmp/TakeComparer

rm -rf /Applications/TakeComparer.app
mkdir -p /Applications/TakeComparer.app/Contents/MacOS
cp /tmp/TakeComparer /Applications/TakeComparer.app/Contents/MacOS/TakeComparer
chmod +x /Applications/TakeComparer.app/Contents/MacOS/TakeComparer
cp Info.plist /Applications/TakeComparer.app/Contents/Info.plist
xattr -cr /Applications/TakeComparer.app

echo "Installed to /Applications/TakeComparer.app"
