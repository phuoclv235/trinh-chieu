#!/bin/bash
# Giải nén Zoom Meeting SDK cho macOS vào Vendor/ZoomSDK (không vào repo, xem .gitignore).
# Zoom chỉ cho tải SDK khi đã đăng nhập Marketplace: tải zip bằng trình duyệt rồi chạy
#   scripts/tai-zoom-sdk.sh ~/Downloads/zoom-sdk-macos-<phiên bản>.zip
set -euo pipefail
ZIP=${1:?Cần đường dẫn tệp zip SDK}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="$ROOT/Vendor/ZoomSDK"
mkdir -p "$DEST"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
unzip -q -o "$ZIP" -d "$TMP"
# Tệp zip có thể bọc thêm thư mục ngoài (vd ZoomSDK/zoom-sdk-macos-…): tìm thư mục SDK ở mọi mức rồi đặt thẳng vào
# Vendor/ZoomSDK, đúng chỗ scripts/dung-zoom-bridge-kit.sh tìm.
found=0
while IFS= read -r dir; do
    name=$(basename "$dir")
    rm -rf "${DEST:?}/$name"
    mv "$dir" "$DEST/$name"
    found=1
done < <(find "$TMP" -maxdepth 4 -type d -name 'zoom-sdk-macos-*' -prune)
[ "$found" = 1 ] || { echo "Không thấy thư mục zoom-sdk-macos-* trong $ZIP"; exit 1; }
ls -d "$DEST"/zoom-sdk-macos-*/ZoomSDK
