#!/bin/bash
# Dựng bản thử TH.2 PR 0 (chỉ cần Command Line Tools). Kết quả: Tools/youtube-probe/youtube-probe
set -euo pipefail
cd "$(dirname "$0")"
swiftc -O -swift-version 5 -target arm64-apple-macos15.0 -o youtube-probe Sources/main.swift \
  -framework AppKit -framework WebKit
codesign --force --sign - youtube-probe
echo "Đã dựng: $(pwd)/youtube-probe"
