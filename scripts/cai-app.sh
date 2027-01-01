#!/usr/bin/env bash
# Dựng bản Release mới nhất của nhánh main và cài vào /Applications/TrinhChieu.app (chỉ macOS).
#
# Cách dùng (Terminal, từ thư mục repo):   scripts/cai-app.sh
# Hoặc bấm đúp tệp "Cập nhật TrinhChieu.command" trong thư mục repo.
#
# Dựng trong một bản sao riêng của main (~/TrinhChieuDo/ban-dung), nên không đụng việc đang làm dở trong repo.
# Ứng dụng đang mở sẽ được đóng trước khi thay; thư viện và cài đặt của bạn giữ nguyên.
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi

repo="$(cd "$(dirname "$0")/.." && pwd)"
work="${TRINHCHIEU_BUILD_DIR:-$HOME/TrinhChieuDo/ban-dung}"
derived="$work/.dd"
dest="/Applications/TrinhChieu.app"

echo "=== Lấy main mới nhất ==="
git -C "$repo" fetch --quiet origin main
if [[ -d "$work/.git" || -f "$work/.git" ]]; then
  # Bản sao này chỉ để dựng, không ai sửa tay: mọi tệp lạ trong đó là tệp sinh ra (Package.resolved, dự án XcodeGen,
  # Signing.xcconfig chép vào). Dọn hết trừ thư mục dựng .dd (giữ để dựng nhanh), rồi lấy đúng main. Không đụng repo
  # chính của bạn.
  if [[ ! -f "$work/.git" || "$(cd "$work" && pwd -P)" == "$(cd "$repo" && pwd -P)" \
    || "$(git -C "$work" rev-parse --show-toplevel)" != "$(cd "$work" && pwd -P)" ]]; then
    echo "$work không phải bản sao dựng riêng; dừng để không xoá nhầm." >&2
    exit 1
  fi
  git -C "$work" reset --quiet --hard
  git -C "$work" clean -fdxq -e .dd
  git -C "$work" checkout --quiet --force --detach origin/main
else
  git -C "$repo" worktree add --detach "$work" origin/main
fi
commit="$(git -C "$work" rev-parse --short HEAD)"
echo "Commit $commit: $(git -C "$work" log -1 --format=%s)"

# Có tệp ký riêng của máy này (TZ.2, không nằm trong repo) thì dùng nó: bản cài ký bằng nhóm của bạn và cài được
# camera ảo. Không có thì ký cục bộ như trước, mọi thứ khác vẫn chạy.
signing=()
if [[ -f "$repo/App/Signing.xcconfig" ]]; then
  cp "$repo/App/Signing.xcconfig" "$work/App/Signing.xcconfig"
  signing=(-allowProvisioningUpdates)
  echo "Ký bằng App/Signing.xcconfig"
else
  rm -f "$work/App/Signing.xcconfig"
fi

echo "=== Dựng bản Release (vài phút) ==="
(cd "$work" && xcodegen generate --spec App/project.yml --project App >/dev/null)
xcodebuild -project "$work/App/TrinhChieu.xcodeproj" -scheme TrinhChieu -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" ${signing[@]+"${signing[@]}"} build -quiet

built="$derived/Build/Products/Release/TrinhChieu.app"
[[ -d "$built" ]] || { echo "Không thấy bản dựng ở $built" >&2; exit 1; }

echo "=== Cài vào $dest ==="
# Đóng đúng bản trong /Applications/TrinhChieu.app (theo mã gói), không đụng bản thử chạy song song.
if pgrep -f "$dest/Contents/MacOS/TrinhChieu" >/dev/null; then
  osascript -e 'tell application id "app.trinhchieu.TrinhChieu" to quit' >/dev/null 2>&1 || true
  sleep 2
fi
# Màn chắn (TR.3) của bản cũ đã nhận lời thoát sạch; dừng bản còn sót cho chắc, để nó không mở lại bản đang bị thay.
pkill -f "$dest/Contents/Helpers/TrinhChieuCurtain.app/" >/dev/null 2>&1 || true
rm -rf "$dest.moi"
ditto "$built" "$dest.moi"
rm -rf "$dest"
mv "$dest.moi" "$dest"
"$repo/scripts/don-tep-dung.sh" --tu-dong || true
echo "Xong: $dest (commit $commit). Mở bằng Launchpad, Spotlight (⌘Space, gõ TrinhChieu) hoặc Finder › Applications."
