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
  git -C "$work" checkout --quiet --detach origin/main
else
  git -C "$repo" worktree add --detach "$work" origin/main
fi
commit="$(git -C "$work" rev-parse --short HEAD)"
echo "Commit $commit: $(git -C "$work" log -1 --format=%s)"

echo "=== Dựng bản Release (vài phút) ==="
(cd "$work" && xcodegen generate --spec App/project.yml --project App >/dev/null)
xcodebuild -project "$work/App/TrinhChieu.xcodeproj" -scheme TrinhChieu -configuration Release \
  -destination 'platform=macOS,arch=arm64' -derivedDataPath "$derived" build -quiet

built="$derived/Build/Products/Release/TrinhChieu.app"
[[ -d "$built" ]] || { echo "Không thấy bản dựng ở $built" >&2; exit 1; }

echo "=== Cài vào $dest ==="
if pgrep -x TrinhChieu >/dev/null; then
  osascript -e 'tell application "TrinhChieu" to quit' >/dev/null 2>&1 || true
  sleep 2
fi
rm -rf "$dest.moi"
ditto "$built" "$dest.moi"
rm -rf "$dest"
mv "$dest.moi" "$dest"
echo "Xong: $dest (commit $commit). Mở bằng Launchpad, Spotlight (⌘Space, gõ TrinhChieu) hoặc Finder › Applications."
