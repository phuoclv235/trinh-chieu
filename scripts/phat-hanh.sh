#!/usr/bin/env bash
# Phát hành một bản TrinhChieu có tự cập nhật (TU.1, chỉ macOS): dựng Release, ký Developer ID, notarize, đóng .dmg,
# ký EdDSA cho Sparkle, viết appcast.xml và ghi chú phát hành. Không tải gì lên GitHub: bước đó do
# .github/workflows/phat-hanh.yml làm.
#
# ĐÂY LÀ BƯỚC "DEPLOY": chỉ chạy khi Phuoc gõ "Deploy" (CLAUDE.md mục 3).
#
# Cách dùng:   scripts/phat-hanh.sh <phiên-bản>        ví dụ: scripts/phat-hanh.sh 0.9.0
#
# Biến môi trường (CI đặt từ GitHub Secrets; không biến nào được in ra):
#   TC_TEAM_ID                 mã nhóm Apple Developer (bắt buộc)
#   TC_PROFILE_APP, TC_PROFILE_CAMERA
#                              tên hai hồ sơ cấp phép Developer ID (ứng dụng, tiện ích camera). Có thì ký thủ công
#                              (CI); trống thì ký tự động bằng tài khoản Xcode của máy (như scripts/release-local.sh).
#   TC_KEYCHAIN                keychain chứa chứng chỉ (CI dùng keychain tạm). Trống: keychain mặc định.
#   NOTARY_APPLE_ID, NOTARY_PASSWORD
#                              Apple ID và mật khẩu ứng dụng để notarize; hoặc NOTARY_PROFILE: hồ sơ notarytool đã lưu
#                              trong Keychain của máy (xcrun notarytool store-credentials).
#   SPARKLE_ED_PRIVATE_KEY     khoá bí mật EdDSA của Sparkle (base64). Trống: sign_update lấy từ Keychain của máy.
#   TC_OUT                     thư mục kết quả (mặc định ~/TrinhChieuDo/phat-hanh/<phiên-bản>)
#
# Kết quả trong TC_OUT: TrinhChieu-<phiên-bản>.dmg (đã ký, notarize, staple), appcast.xml, ghi-chu.md.
set -euo pipefail

SPARKLE_VERSION="2.10.1"  # cùng bản với App/project.yml
SPARKLE_SHA256="1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27"
REPO_SLUG="phuoclv235/trinh-chieu"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi
if [[ $# -ne 1 || ! "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Cách dùng: scripts/phat-hanh.sh <phiên-bản dạng 1.2.3>" >&2
  exit 2
fi
version="$1"
tag="v$version"
repo="$(cd "$(dirname "$0")/.." && pwd)"
team="${TC_TEAM_ID:?Thiếu TC_TEAM_ID}"
out="${TC_OUT:-$HOME/TrinhChieuDo/phat-hanh/$version}"
work="$out/.lam"
mkdir -p "$work"

bundle_id="$(sed -n 's/^TC_APP_BUNDLE_ID *= *//p' "$repo/App/Signing.base.xcconfig" | sed -n 1p)"
public_key="$(sed -n 's/^TC_SPARKLE_PUBLIC_KEY *= *//p' "$repo/App/Signing.base.xcconfig" | sed -n 1p)"
[[ -n "$bundle_id" ]] || { echo "Không đọc được TC_APP_BUNDLE_ID" >&2; exit 1; }
if [[ -z "$public_key" ]]; then
  echo "Chưa có TC_SPARKLE_PUBLIC_KEY trong App/Signing.base.xcconfig: bản phát hành sẽ không tự cập nhật được." >&2
  exit 1
fi
if git -C "$repo" rev-parse -q --verify "refs/tags/$tag" >/dev/null; then
  echo "Thẻ $tag đã có: chọn phiên bản khác." >&2
  exit 1
fi
build="$(git -C "$repo" rev-list --count HEAD)"
commit="$(git -C "$repo" rev-parse --short HEAD)"
echo "Phát hành $version (số bản $build, commit $commit)"

keychain_args=()
[[ -n "${TC_KEYCHAIN:-}" ]] && keychain_args=(--keychain "$TC_KEYCHAIN")

# Danh tính ký "Developer ID Application" của đúng nhóm (mã băm, để không nhầm khi máy có nhiều chứng chỉ).
identity="$(security find-identity -v -p codesigning ${TC_KEYCHAIN:+"$TC_KEYCHAIN"} \
  | grep "Developer ID Application" | grep "($team)" | awk 'NR == 1 {print $2}')"
[[ -n "$identity" ]] || { echo "Không thấy chứng chỉ Developer ID Application của nhóm $team." >&2; exit 1; }

notarize() {  # notarize <tệp .zip hoặc .dmg>
  local file="$1" result="$work/notarize.json" status id
  if [[ -n "${NOTARY_APPLE_ID:-}" ]]; then
    xcrun notarytool submit "$file" --apple-id "$NOTARY_APPLE_ID" --password "${NOTARY_PASSWORD:?Thiếu NOTARY_PASSWORD}" \
      --team-id "$team" --wait --timeout 30m --output-format json >"$result"
  else
    xcrun notarytool submit "$file" --keychain-profile "${NOTARY_PROFILE:?Thiếu NOTARY_APPLE_ID hoặc NOTARY_PROFILE}" \
      --wait --timeout 30m --output-format json >"$result"
  fi
  status="$(plutil -extract status raw -o - "$result" 2>/dev/null || echo "?")"
  id="$(plutil -extract id raw -o - "$result" 2>/dev/null || echo "?")"
  echo "Notarize $(basename "$file"): $status ($id)"
  if [[ "$status" != "Accepted" ]]; then
    if [[ -n "${NOTARY_APPLE_ID:-}" ]]; then
      xcrun notarytool log "$id" --apple-id "$NOTARY_APPLE_ID" --password "$NOTARY_PASSWORD" --team-id "$team" || true
    else
      xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" || true
    fi
    exit 1
  fi
}

echo "=== Dựng bản Release (archive) ==="
(cd "$repo" && xcodegen generate --spec App/project.yml --project App >/dev/null)
archive="$work/TrinhChieu.xcarchive"
settings=(
  "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build" "TC_UPDATE_CHANNEL=release"
  "DEVELOPMENT_TEAM=$team" "TC_APP_ENTITLEMENTS=TrinhChieu/TrinhChieu-Signed.entitlements"
)
export_profiles=""
if [[ -n "${TC_PROFILE_APP:-}" && -n "${TC_PROFILE_CAMERA:-}" ]]; then
  # Ký thủ công. Hồ sơ theo từng target qua biến lồng: gói Swift (Sparkle, lõi) ra chuỗi rỗng, không nhận hồ sơ.
  settings+=(
    "CODE_SIGN_STYLE=Manual" "CODE_SIGN_IDENTITY=Developer ID Application"
    'PROVISIONING_PROFILE_SPECIFIER=$(TC_PROFILE_$(TARGET_NAME))'
    "TC_PROFILE_TrinhChieu=$TC_PROFILE_APP" "TC_PROFILE_TrinhChieuCamera=$TC_PROFILE_CAMERA"
  )
  [[ -n "${TC_KEYCHAIN:-}" ]] && settings+=("OTHER_CODE_SIGN_FLAGS=--keychain $TC_KEYCHAIN")
  signing_style="manual"
  export_profiles="<key>provisioningProfiles</key><dict>
    <key>$bundle_id</key><string>$TC_PROFILE_APP</string>
    <key>$bundle_id.Camera</key><string>$TC_PROFILE_CAMERA</string>
  </dict>"
  provisioning=()
else
  signing_style="automatic"
  provisioning=(-allowProvisioningUpdates)
fi
xcodebuild -project "$repo/App/TrinhChieu.xcodeproj" -scheme TrinhChieu -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$archive" ${provisioning[@]+"${provisioning[@]}"} \
  -derivedDataPath "$("$repo/scripts/don-tep-dung.sh" --thu-muc-dung)" \
  "${settings[@]}" archive -quiet

# Tệp ký hiệu (dSYM) để dịch địa chỉ trong báo cáo treo, crash ra tên hàm (vụ đứng 0.9.4 không dịch được).
if [[ -d "$archive/dSYMs" ]]; then
  ditto -c -k --keepParent "$archive/dSYMs" "$out/TrinhChieu-$version-dSYM.zip"
fi

echo "=== Xuất bản ký Developer ID ==="
cat >"$work/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>$signing_style</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
  <key>teamID</key><string>$team</string>
  $export_profiles
</dict>
</plist>
PLIST
rm -rf "$work/xuat"
xcodebuild -exportArchive -archivePath "$archive" -exportOptionsPlist "$work/ExportOptions.plist" \
  -exportPath "$work/xuat" ${provisioning[@]+"${provisioning[@]}"} -quiet
app="$work/xuat/TrinhChieu.app"
codesign --verify --deep --strict "$app"
# Màn chắn (TR.3): tiến trình phụ phải cùng danh tính ký và bật Hardened Runtime, không thì notarize từ chối hoặc
# macOS chặn mở nó lúc Hệ thống vừa sập.
curtain="$app/Contents/Helpers/TrinhChieuCurtain.app"
[[ -d "$curtain" ]] || { echo "Thiếu Màn chắn: $curtain" >&2; exit 1; }
codesign --verify --strict "$curtain"
app_team="$(codesign -dv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
curtain_team="$(codesign -dv "$curtain" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
# CI-68: đọc hết đầu ra codesign vào biến rồi mới so. `codesign | grep -q` dưới pipefail: grep -q thoát ngay khi
# khớp, codesign còn ghi thì dính SIGPIPE, cả ống lệnh bị coi là lỗi dù Màn chắn ký đúng.
curtain_info="$(codesign -dv "$curtain" 2>&1)"
if [[ -z "$app_team" || "$app_team" != "$curtain_team" ]] || ! grep -q 'flags=.*runtime' <<<"$curtain_info"; then
  echo "Màn chắn ký sai: nhóm '$curtain_team' (ứng dụng '$app_team') hoặc thiếu Hardened Runtime" >&2
  exit 1
fi
got_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
got_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")"
got_channel="$(/usr/libexec/PlistBuddy -c 'Print :TCUpdateChannel' "$app/Contents/Info.plist")"
got_key="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$app/Contents/Info.plist")"
if [[ "$got_version" != "$version" || "$got_build" != "$build" || "$got_channel" != "release" \
  || "$got_key" != "$public_key" ]]; then
  echo "Info.plist sai: $got_version ($got_build), kênh $got_channel" >&2
  exit 1
fi

echo "=== Notarize ứng dụng (vài phút) ==="
ditto -c -k --keepParent "$app" "$work/TrinhChieu-notarize.zip"
notarize "$work/TrinhChieu-notarize.zip"
xcrun stapler staple "$app"
spctl --assess --type execute --verbose "$app"

echo "=== Đóng .dmg ==="
dmg="$out/TrinhChieu-$version.dmg"
staging="$work/dmg"
rm -rf "$staging" "$dmg"
mkdir -p "$staging"
ditto "$app" "$staging/TrinhChieu.app"
ln -s /Applications "$staging/Applications"
hdiutil create -volname "TrinhChieu $version" -srcfolder "$staging" -fs HFS+ -format UDZO -ov "$dmg" -quiet
codesign --force --sign "$identity" --timestamp ${keychain_args[@]+"${keychain_args[@]}"} "$dmg"
notarize "$dmg"
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg"

echo "=== Ký cập nhật Sparkle ==="
sparkle="$work/sparkle-$SPARKLE_VERSION"
if [[ ! -x "$sparkle/bin/sign_update" ]]; then
  mkdir -p "$sparkle"
  curl -fsSL --retry 3 -o "$work/sparkle.tar.xz" \
    "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
  echo "$SPARKLE_SHA256  $work/sparkle.tar.xz" | shasum -a 256 -c - >/dev/null
  tar -xJf "$work/sparkle.tar.xz" -C "$sparkle" ./bin/sign_update
fi
if [[ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]]; then
  signature="$(printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$sparkle/bin/sign_update" --ed-key-file - "$dmg")"
else
  signature="$("$sparkle/bin/sign_update" "$dmg")"
fi
[[ "$signature" == *'sparkle:edSignature="'*'length="'* ]] || { echo "sign_update trả kết quả lạ" >&2; exit 1; }

echo "=== Ghi chú phát hành ==="
"$repo/scripts/ghi-chu-phat-hanh.sh" "$version" "$out/ghi-chu.md" "$work/ghi-chu.html"

url="https://github.com/$REPO_SLUG/releases/download/$tag/TrinhChieu-$version.dmg"
cat >"$out/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>TrinhChieu</title>
    <item>
      <title>Phiên bản $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description><![CDATA[$(cat "$work/ghi-chu.html")]]></description>
      <enclosure url="$url" type="application/octet-stream" $signature/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$out/appcast.xml"

rm -rf "$work"
"$repo/scripts/don-tep-dung.sh" --tu-dong || true
echo "Xong: $dmg, $out/appcast.xml, $out/ghi-chu.md, $out/TrinhChieu-$version-dSYM.zip"
