#!/bin/bash
# Dựng bản thử TH.1 PR 0 (chỉ cần Command Line Tools). Kết quả: Tools/web-probe/web-probe
set -euo pipefail
cd "$(dirname "$0")"
swiftc -O -swift-version 5 -target arm64-apple-macos15.0 -o web-probe Sources/main.swift \
  -framework AppKit -framework WebKit -framework ScreenCaptureKit -framework CoreAudio -framework AudioToolbox \
  -framework CoreMedia -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker Info.plist
codesign --force --sign - web-probe
echo "Đã dựng: $(pwd)/web-probe"
