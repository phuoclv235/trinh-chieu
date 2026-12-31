#!/usr/bin/env bash
# Dựng bản Debug và chạy từ /Applications/TrinhChieu Dev.app (TZ.2, chỉ macOS).
#
# Camera ảo là tiện ích hệ thống: macOS chỉ cho cài khi ứng dụng chủ nằm trong /Applications và được ký bằng
# hồ sơ có quyền cài tiện ích. Cần `App/Signing.xcconfig` (chép từ `App/Signing.sample.xcconfig`, điền mã nhóm) và
# máy này đã đăng ký trong tài khoản nhà phát triển. Không tắt SIP, không dùng `systemextensionsctl developer on`.
#
# Cách dùng (từ thư mục repo):   scripts/run-in-applications.sh
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi

repo="$(cd "$(dirname "$0")/.." && pwd)"
derived="${TRINHCHIEU_DEV_DERIVED:-$HOME/TrinhChieuDo/dd-dev}"
dest="/Applications/TrinhChieu Dev.app"

if [[ ! -f "$repo/App/Signing.xcconfig" ]]; then
  echo "Thiếu App/Signing.xcconfig: chép App/Signing.sample.xcconfig thành App/Signing.xcconfig và điền mã nhóm." >&2
  exit 1
fi

echo "=== Dựng bản Debug đã ký ==="
(cd "$repo" && xcodegen generate --spec App/project.yml --project App >/dev/null)
xcodebuild -project "$repo/App/TrinhChieu.xcodeproj" -scheme TrinhChieu -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" -allowProvisioningUpdates build -quiet

built="$derived/Build/Products/Debug/TrinhChieu.app"
[[ -d "$built" ]] || { echo "Không thấy bản dựng ở $built" >&2; exit 1; }
codesign --verify --deep --strict "$built"

echo "=== Chép vào $dest ==="
if pgrep -f "$dest/Contents/MacOS/TrinhChieu" >/dev/null; then
  osascript -e 'tell application "TrinhChieu Dev" to quit' >/dev/null 2>&1 || true
  sleep 2
fi
rm -rf "$dest.moi"
ditto "$built" "$dest.moi"
rm -rf "$dest"
mv "$dest.moi" "$dest"
"$repo/scripts/don-tep-dung.sh" --tu-dong || true
open "$dest"
echo "Đã mở $dest. Cài camera ảo ở Cài đặt, Đầu ra."
