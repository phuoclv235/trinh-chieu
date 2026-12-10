#!/bin/bash
# Giải nén Zoom Meeting SDK cho macOS vào Vendor/ZoomSDK (không vào repo, xem .gitignore).
# Zoom chỉ cho tải SDK khi đã đăng nhập Marketplace: tải zip bằng trình duyệt rồi chạy
#   scripts/tai-zoom-sdk.sh ~/Downloads/zoom-sdk-macos-<phiên bản>.zip
set -euo pipefail
ZIP=${1:?Cần đường dẫn tệp zip SDK}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$ROOT/Vendor/ZoomSDK"
unzip -q -o "$ZIP" -d "$ROOT/Vendor/ZoomSDK"
ls -d "$ROOT"/Vendor/ZoomSDK/zoom-sdk-macos-*
