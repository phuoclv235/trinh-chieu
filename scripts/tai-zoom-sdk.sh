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
# Hai thư mục cùng tên ở hai mức thì dừng trước khi xoá hay dời gì (bản sau sẽ đè bản trước mà vẫn báo xong).
dirs=$(find "$TMP" -maxdepth 4 -type d -name 'zoom-sdk-macos-*' -prune)
[ -n "$dirs" ] || { echo "Không thấy thư mục zoom-sdk-macos-* trong $ZIP"; exit 1; }
dup=$(printf '%s\n' "$dirs" | xargs -I{} basename {} | sort | uniq -d)
[ -z "$dup" ] || { echo "Trùng thư mục SDK trong $ZIP: $dup"; exit 1; }
installed=()
while IFS= read -r dir; do
    name=$(basename "$dir")
    rm -rf "${DEST:?}/$name"
    mv "$dir" "$DEST/$name"
    installed+=("$DEST/$name/ZoomSDK")
done <<< "$dirs"
# Chỉ kiểm thư mục vừa cài: thư mục cũ còn trong Vendor/ZoomSDK không được làm script báo lỗi.
ls -d "${installed[@]}"
