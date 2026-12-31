#!/usr/bin/env bash
# Cất các khoá phát hành vào GitHub Secrets của repo, một lần (TU.1, chỉ macOS). Xem docs/phat-hanh.md mục 2.
#
# Cách dùng (Terminal, từ thư mục repo):   scripts/cai-khoa-phat-hanh.sh
#
# Cần trước: gh đã đăng nhập (brew install gh && gh auth login); tệp .p12 của chứng chỉ "Developer ID Application"
# đã xuất từ Keychain Access; mật khẩu ứng dụng của Apple ID; hai hồ sơ cấp phép Developer ID đã tải và bấm đúp.
#
# Không in giá trị khoá nào. Khoá đi thẳng từ máy này vào GitHub Secrets qua gh (mã hoá phía máy). Khoá bí mật
# Sparkle nằm trong Keychain của máy này (sao lưu được) và trong GitHub Secrets; tệp tạm bị xoá ngay.
set -euo pipefail

REPO_SLUG="phuoclv235/trinh-chieu"
SPARKLE_VERSION="2.10.1"
SPARKLE_SHA256="1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi
command -v gh >/dev/null || { echo "Chưa có gh. Chạy: brew install gh && gh auth login" >&2; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "gh chưa đăng nhập. Chạy: gh auth login" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
umask 077

put_secret() {  # put_secret <tên>   (giá trị đọc từ stdin)
  gh secret set "$1" --repo "$REPO_SLUG" >/dev/null
  echo "  ✓ $1"
}

echo "=== 1. Mã nhóm ==="
team="$(security find-identity -v -p codesigning | grep "Developer ID Application" \
  | sed -n 's/.*(\([A-Z0-9]\{10\}\))".*/\1/p' | sed -n 1p)"
if [[ -z "$team" ]]; then
  echo "Không thấy chứng chỉ Developer ID Application trong Keychain của máy này." >&2
  exit 1
fi
echo "Nhóm: $team"

echo "=== 2. Chứng chỉ Developer ID (.p12) ==="
read -r -p "Đường dẫn tệp .p12 (kéo thả tệp vào đây): " p12
p12="${p12%\"}"; p12="${p12#\"}"; p12="${p12%\'}"; p12="${p12#\'}"; p12="${p12% }"
[[ -f "$p12" ]] || { echo "Không thấy tệp $p12" >&2; exit 1; }
read -r -s -p "Mật khẩu đã đặt khi xuất tệp .p12: " p12_password
echo
# Thử mở tệp bằng mật khẩu vừa gõ trong một keychain tạm, để báo sai mật khẩu ngay tại đây.
check_keychain="$work/kiem.keychain-db"
security create-keychain -p tam "$check_keychain" >/dev/null
if ! security import "$p12" -k "$check_keychain" -P "$p12_password" -f pkcs12 >/dev/null 2>&1; then
  security delete-keychain "$check_keychain" >/dev/null 2>&1 || true
  echo "Không mở được tệp .p12: sai mật khẩu hoặc tệp hỏng." >&2
  exit 1
fi
security delete-keychain "$check_keychain" >/dev/null 2>&1 || true

echo "=== 3. Hồ sơ cấp phép Developer ID ==="
bundle_id="$(sed -n 's/^TC_APP_BUNDLE_ID *= *//p' "$(dirname "$0")/../App/Signing.base.xcconfig" | sed -n 1p)"
pb() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }
find_profile() {  # find_profile <application-identifier>  → đường dẫn hồ sơ Developer ID, tự quản, còn hạn, mới nhất
  local want="$1" best="" best_date="" file plist
  for file in "$HOME/Library/MobileDevice/Provisioning Profiles/"*.provisionprofile \
    "$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles/"*.provisionprofile; do
    [[ -f "$file" ]] || continue
    plist="$work/hoso.plist"
    security cms -D -i "$file" >"$plist" 2>/dev/null || continue
    [[ "$(pb "$plist" Entitlements:com.apple.application-identifier)" == "$want" ]] || continue
    [[ "$(pb "$plist" ProvisionsAllDevices)" == "true" ]] || continue
    [[ "$(pb "$plist" IsXcodeManaged)" == "true" ]] && continue
    local expires
    expires="$(plutil -extract ExpirationDate raw -o - "$plist" 2>/dev/null)"
    [[ "$expires" > "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ]] || continue
    if [[ -z "$best" || "$expires" > "$best_date" ]]; then best="$file"; best_date="$expires"; fi
  done
  printf '%s' "$best"
}
app_profile="$(find_profile "$team.$bundle_id")"
camera_profile="$(find_profile "$team.$bundle_id.Camera")"
if [[ -z "$app_profile" || -z "$camera_profile" ]]; then
  echo "Chưa có hồ sơ Developer ID tự tạo cho:" >&2
  [[ -z "$app_profile" ]] && echo "  - $bundle_id (ứng dụng)" >&2
  [[ -z "$camera_profile" ]] && echo "  - $bundle_id.Camera (camera ảo)" >&2
  echo "Tạo ở developer.apple.com › Certificates, IDs & Profiles › Profiles › + › Developer ID, tải về, bấm đúp," >&2
  echo "rồi chạy lại script này (docs/phat-hanh.md mục 2, bước 3)." >&2
  exit 1
fi
echo "Ứng dụng: $(basename "$app_profile")"
echo "Camera:   $(basename "$camera_profile")"

echo "=== 4. Apple ID để notarize ==="
read -r -p "Apple ID (email tài khoản nhà phát triển): " apple_id
read -r -s -p "Mật khẩu ứng dụng (dạng xxxx-xxxx-xxxx-xxxx, tạo ở account.apple.com): " app_password
echo
[[ -n "$apple_id" && -n "$app_password" ]] || { echo "Thiếu Apple ID hoặc mật khẩu ứng dụng." >&2; exit 1; }
echo "Kiểm thử mật khẩu với dịch vụ notarize…"
if ! xcrun notarytool history --apple-id "$apple_id" --password "$app_password" --team-id "$team" >/dev/null 2>&1; then
  echo "Apple không nhận Apple ID hoặc mật khẩu ứng dụng này." >&2
  exit 1
fi

echo "=== 5. Khoá ký cập nhật Sparkle ==="
curl -fsSL --retry 3 -o "$work/sparkle.tar.xz" \
  "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
echo "$SPARKLE_SHA256  $work/sparkle.tar.xz" | shasum -a 256 -c - >/dev/null
mkdir -p "$work/sparkle"
tar -xJf "$work/sparkle.tar.xz" -C "$work/sparkle" ./bin/generate_keys
# Có khoá trong Keychain rồi thì dùng lại (không tạo khoá mới, để các bản đã cài vẫn nhận bản sau).
# generate_keys -p in lỗi "No existing signing key found!" ra stdout khi chưa có khoá, nên chỉ nhận chuỗi đúng dạng khoá
# công khai EdDSA (base64, 44 ký tự).
sparkle_key_pattern='^[A-Za-z0-9+/]{43}=$'
public_key="$("$work/sparkle/bin/generate_keys" -p 2>/dev/null || true)"
if [[ ! "$public_key" =~ $sparkle_key_pattern ]]; then
  echo "Tạo khoá mới (macOS có thể hỏi quyền Keychain: bấm Cho phép)."
  "$work/sparkle/bin/generate_keys" >/dev/null
  public_key="$("$work/sparkle/bin/generate_keys" -p)"
  if [[ ! "$public_key" =~ $sparkle_key_pattern ]]; then
    echo "Không tạo được khoá Sparkle: $public_key" >&2
    exit 1
  fi
fi
"$work/sparkle/bin/generate_keys" -x "$work/sparkle-private"

echo "=== 6. Cất vào GitHub Secrets của $REPO_SLUG ==="
base64 -i "$p12" | put_secret MACOS_CERT_P12
printf '%s' "$p12_password" | put_secret MACOS_CERT_PASSWORD
base64 -i "$app_profile" | put_secret MACOS_PROFILE_APP
base64 -i "$camera_profile" | put_secret MACOS_PROFILE_CAMERA
printf '%s' "$team" | put_secret APPLE_TEAM_ID
printf '%s' "$apple_id" | put_secret NOTARY_APPLE_ID
printf '%s' "$app_password" | put_secret NOTARY_PASSWORD
put_secret SPARKLE_ED_PRIVATE_KEY <"$work/sparkle-private"
rm -f "$work/sparkle-private"

echo
echo "Xong. Gửi Claude dòng khoá công khai dưới đây (khoá công khai, gửi được, không phải bí mật):"
echo
echo "TC_SPARKLE_PUBLIC_KEY = $public_key"
echo
echo "Có thể xoá tệp .p12 khỏi máy: chứng chỉ gốc vẫn nằm trong Keychain."
