#!/usr/bin/env bash
# Đợt đo CPU lúc đứng yên trước và sau T1.16 (PR 421), chỉ chạy trên macOS. Bạn chỉ cần chiếu một trang Kinh Thánh và
# bấm Enter khi được hỏi.
#
#   scripts/do-cpu-truoc-sau.sh [--truoc <commit>] [--sau <commit>] [--giay 300] [--tu-the "truoc che"]
#
# Dựng bản Release của hai commit (mặc định: ngay trước PR 421 và main mới nhất) trong hai bản sao riêng ở
# ~/TrinhChieuDo/do-cpu/ (không đụng repo đang làm hay bản trong /Applications), rồi với mỗi bản và mỗi tư thế cửa
# sổ chạy `scripts/do-cpu-canh-tinh.sh --cau-hinh goc`. Kết quả gộp vào một tệp Markdown để dán vào
# docs/ket-qua-do-cpu-canh-tinh.md mục 3. Bản sau quá 3% thì chạy thêm bảng tách phần:
#   scripts/do-cpu-canh-tinh.sh ~/TrinhChieuDo/do-cpu/sau/.dd/Build/Products/Release/TrinhChieu.app
#
# Trước khi chạy: thoát TrinhChieu đang mở (hai bản đo cùng mã gói, cùng thư viện), cắm đủ hai màn ngoài như lúc
# chiếu, tắt bớt việc nặng khác (máy ảo, build).
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi

repo="$(cd "$(dirname "$0")/.." && pwd)"
before="fa04304^"
after="origin/main"
seconds=300
postures="truoc che"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --truoc) before="$2"; shift 2 ;;
    --sau) after="$2"; shift 2 ;;
    --giay) seconds="$2"; shift 2 ;;
    --tu-the) postures="$2"; shift 2 ;;
    *) echo "Tham số lạ: $1" >&2; exit 64 ;;
  esac
done

base="$HOME/TrinhChieuDo/do-cpu"
mkdir -p "$base"
git -C "$repo" fetch --quiet origin main

# Dựng một commit vào $base/<tên>; in đường dẫn .app.
build() {
  local name="$1" ref="$2" work="$base/$1"
  if [[ -e "$work/.git" ]]; then
    git -C "$work" reset --quiet --hard
    git -C "$work" clean -fdxq -e .dd
    git -C "$work" checkout --quiet --force --detach "$(git -C "$repo" rev-parse "$ref")"
  else
    git -C "$repo" worktree add --quiet --detach "$work" "$(git -C "$repo" rev-parse "$ref")"
  fi
  echo "=== Dựng bản $name: $(git -C "$work" log -1 --format='%h %s') ===" >&2
  (cd "$work" && xcodegen generate --spec App/project.yml --project App >/dev/null)
  xcodebuild -project "$work/App/TrinhChieu.xcodeproj" -scheme TrinhChieu -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$work/.dd" build -quiet >&2
  local app="$work/.dd/Build/Products/Release/TrinhChieu.app"
  [[ -d "$app" ]] || { echo "Không thấy bản dựng ở $app" >&2; exit 1; }
  echo "$app"
}

app_before="$(build truoc "$before")"
app_after="$(build sau "$after")"

out="$base/ket-qua-$(date +%Y%m%d-%H%M).md"
{
  echo "| Bản | Cấu hình | Tư thế cửa sổ | CPU trung bình (%) | CPU p95 (%) | Đánh thức mỗi giây | Số mẫu |"
  echo "| --- | --- | --- | --- | --- | --- | --- |"
} >"$out"

for posture in $postures; do
  for pair in "truoc:$app_before" "sau:$app_after"; do
    name="${pair%%:*}"
    app="${pair#*:}"
    echo
    echo "##### Bản $name, tư thế '$posture' #####"
    case "$posture" in
      truoc) echo "Tư thế 'truoc': cửa sổ chính TrinhChieu ở trước, không bị che." ;;
      che) echo "Tư thế 'che': che kín cửa sổ chính bằng cửa sổ khác (ví dụ Zoom toàn màn trên màn điều khiển)." ;;
    esac
    table="$("$repo/scripts/do-cpu-canh-tinh.sh" "$app" --giay "$seconds" --tu-the "$posture" --cau-hinh goc \
      | tee /dev/stderr | grep '^| goc ' || true)"
    [[ -n "$table" ]] && echo "${table/#| /| $name | }" >>"$out"
  done
done

echo
echo "=== Kết quả (đã ghi vào $out) ==="
cat "$out"
