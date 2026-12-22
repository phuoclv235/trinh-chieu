#!/bin/bash
# Dựng bản thử TK.1 PR 0 (chỉ cần Command Line Tools). Kết quả: Tools/channel-probe/channel-probe
set -euo pipefail
cd "$(dirname "$0")"
swiftc -O -swift-version 5 -o channel-probe Sources/main.swift \
  -framework AVFoundation -framework CoreAudio -framework AudioToolbox
echo "Đã dựng: $(pwd)/channel-probe"
