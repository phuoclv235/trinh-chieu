#!/usr/bin/env bash
# Bản ký Developer ID và notarize để cài lên máy khác (Mac mini của buổi nhóm). TZ.2, chỉ macOS.
#
# ĐÂY LÀ BƯỚC "DEPLOY": chỉ chạy khi Phuoc gõ "Deploy" (CLAUDE.md mục 3).
#
# Cần trước:
#   - App/Signing.xcconfig có DEVELOPMENT_TEAM (xem App/Signing.sample.xcconfig).
#   - Chứng chỉ "Developer ID Application" của nhóm trong Keychain.
#   - Hồ sơ notarytool lưu trong Keychain, tạo một lần bằng:
#       xcrun notarytool store-credentials <tên-hồ-sơ> --apple-id <email> --team-id <mã-nhóm>
#     (mật khẩu ứng dụng nhập vào lúc đó, chỉ nằm trong Keychain; không ghi vào repo).
#
# Cách dùng:   scripts/release-local.sh <tên-hồ-sơ-notarytool>
# Kết quả:     ~/TrinhChieuDo/phat-hanh/<ngày-giờ>/TrinhChieu.app (đã staple) và TrinhChieu.zip
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi
if [[ $# -ne 1 ]]; then
  echo "Cách dùng: scripts/release-local.sh <tên-hồ-sơ-notarytool>" >&2
  exit 2
fi
profile="$1"
repo="$(cd "$(dirname "$0")/.." && pwd)"
[[ -f "$repo/App/Signing.xcconfig" ]] || { echo "Thiếu App/Signing.xcconfig" >&2; exit 1; }

out="$HOME/TrinhChieuDo/phat-hanh/$(date +%Y%m%d-%H%M%S)"
archive="$out/TrinhChieu.xcarchive"
mkdir -p "$out"

echo "=== Archive bản Release ==="
(cd "$repo" && xcodegen generate --spec App/project.yml --project App >/dev/null)
xcodebuild -project "$repo/App/TrinhChieu.xcodeproj" -scheme TrinhChieu -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$archive" -allowProvisioningUpdates \
  -derivedDataPath "$("$repo/scripts/don-tep-dung.sh" --thu-muc-dung)" archive -quiet

echo "=== Xuất bản ký Developer ID ==="
team="$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' "$repo/App/Signing.xcconfig" | sed -n 1p)"
cat > "$out/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$team</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$out/ExportOptions.plist" \
  -exportPath "$out" -allowProvisioningUpdates -quiet
app="$out/TrinhChieu.app"
codesign --verify --deep --strict "$app"

echo "=== Notarize (vài phút) ==="
ditto -c -k --keepParent "$app" "$out/TrinhChieu-notarize.zip"
xcrun notarytool submit "$out/TrinhChieu-notarize.zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$app"
spctl --assess --type execute --verbose "$app"
rm -f "$out/TrinhChieu-notarize.zip"
ditto -c -k --keepParent "$app" "$out/TrinhChieu.zip"
echo "Xong: $app và $out/TrinhChieu.zip. Chép TrinhChieu.app vào /Applications của máy đích."
