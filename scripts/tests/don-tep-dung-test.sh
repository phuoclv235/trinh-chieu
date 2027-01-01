#!/usr/bin/env bash
# Test tự kiểm của scripts/don-tep-dung.sh trên thư mục giả: chỉ xoá thứ dựng lại được đã cũ, giữ 2 cái mới nhất,
# giữ thư mục dựng dùng lại, bản sao có thay đổi thật, gói .dmg; xem trước không xoá gì; không đụng ngoài gốc.
set -uo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/don-tep-dung.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
fail=0
base="$tmp/TrinhChieuDo"
xdd="$tmp/DerivedData"
export TRINHCHIEU_DO_DIR="$base" TRINHCHIEU_XCODE_DD="$xdd" TRINHCHIEU_DON_TRONG_GIA=200
unset CI TRINHCHIEU_KHONG_DON TRINHCHIEU_DON_NHAP

stamp() { # stamp <số ngày trước> <đường dẫn>...: đặt ngày sửa cho đường dẫn và các tầng con
  local ago=$1 when path
  shift
  when=$(date -d "-$ago days" +%Y%m%d%H%M 2>/dev/null || date -v-"$ago"d +%Y%m%d%H%M)
  for path in "$@"; do
    find "$path" -maxdepth 5 -exec touch -t "$when" {} +
  done
}
make_dd() { mkdir -p "$1/Build/Products/Debug" && head -c 4096 /dev/zero >"$1/Build/Products/Debug/bin"; }
make_rel() { # make_rel <thư mục> <tệp lạ (tuỳ chọn)>
  git init -q "$1" && printf '.build/\n' >"$1/.gitignore" && git -C "$1" add .gitignore
  git -C "$1" -c user.email=t@t -c user.name=t commit -q -m init && touch -t "$(date -d "-20 days" +%Y%m%d%H%M 2>/dev/null || date -v-20d +%Y%m%d%H%M)" "$1/.git/HEAD"
  git -C "$1" update-ref refs/remotes/origin/main HEAD
  mkdir -p "$1/Packages/Core/.build/debug" && echo x >"$1/Packages/Core/.build/debug/o"
  [[ -n "${2:-}" ]] && echo sua >"$1/$2"
  return 0
}
gone() { [[ ! -e "$1" ]] || { echo "LỖI: $2 còn: $1"; fail=1; }; }
kept() { [[ -e "$1" ]] || { echo "LỖI: $2 bị xoá: $1"; fail=1; }; }

for n in 1 2 3 4; do make_dd "$base/dd-$n"; done
stamp 10 "$base/dd-1"; stamp 9 "$base/dd-2"; stamp 8 "$base/dd-3"; stamp 7 "$base/dd-4"
make_dd "$base/dd-dev"; stamp 30 "$base/dd-dev"
mkdir -p "$base/ban-dung" && make_dd "$base/ban-dung/.dd"; stamp 30 "$base/ban-dung/.dd"
make_dd "$base/dd-moi"
mkdir -p "$base/dd-la-repo/.git"; stamp 20 "$base/dd-la-repo"
for n in 1 2 3; do mkdir -p "$base/thu/app-$n.app/Contents"; done
stamp 6 "$base/thu/app-1.app" "$base/thu/app-2.app" "$base/thu/app-3.app"
for v in 0.9.40 0.9.41 0.9.42 0.9.43 0.9.9; do make_rel "$base/rel-$v"; done
echo x >"$base/rel-0.9.40/._.DS_Store"
make_rel "$base/rel-0.9.39" "sua-tay.txt"
make_rel "$base/rel-0.9.38" && git -C "$base/rel-0.9.38" -c user.email=t@t -c user.name=t commit -q --allow-empty -m chua-day
stamp 20 "$base"/rel-*
mkdir -p "$base/phat-hanh/0.9.30/.lam" && echo d >"$base/phat-hanh/0.9.30/TrinhChieu-0.9.30.dmg"
stamp 20 "$base/phat-hanh/0.9.30"
mkdir -p "$base/dd/TrinhChieu-mo-coi" "$base/dd/rel-0.9.41-ab" "$base/dd/rel-0.9.43-cd"
echo "$tmp/khong-con" >"$base/dd/TrinhChieu-mo-coi/.nguon"
echo "$base/rel-0.9.41" >"$base/dd/rel-0.9.41-ab/.nguon"
echo "$base/rel-0.9.43" >"$base/dd/rel-0.9.43-cd/.nguon"
stamp 1 "$base/dd/TrinhChieu-mo-coi" "$base/dd/rel-0.9.41-ab" "$base/dd/rel-0.9.43-cd"
mine=$("$script" --thu-muc-dung)
[[ "$mine" == "$base/dd/"*-???????? && -f "$mine/.nguon" ]] || { echo "LỖI: --thu-muc-dung trả $mine"; fail=1; }
mkdir -p "$mine/Logs/Test/cu.xcresult" "$mine/Build" && stamp 20 "$mine"
mkdir -p "$xdd/TrinhChieu-abc" "$xdd/ModuleCache.noindex" && stamp 30 "$xdd/TrinhChieu-abc"
outside="$tmp/ngoai/dd-9" && make_dd "$outside" && stamp 30 "$outside"

out=$("$script" 2>&1)
kept "$base/dd-1" "xem trước"
[[ "$out" == *"Chưa xoá gì"* ]] || { echo "LỖI: xem trước thiếu lời nhắc"; echo "$out"; fail=1; }

out=$("$script" --xoa 2>&1) || { echo "LỖI: --xoa thoát mã khác 0"; fail=1; }
gone "$base/dd-1" "dd cũ"; gone "$base/dd-2" "dd cũ"
gone "$base/dd-3" "dd cũ thứ ba"; kept "$base/dd-4" "2 dd mới nhất"; kept "$base/dd-moi" "dd vừa dùng"
kept "$base/dd-dev" "dd-dev dùng lại"; kept "$base/ban-dung/.dd" ".dd của cai-app.sh"
kept "$base/dd-la-repo" "thư mục có .git"
gone "$base/thu/app-1.app" "app thử cũ"; kept "$base/thu/app-3.app" "app thử mới nhất"
kept "$base/rel-0.9.43" "bản phát hành mới nhất"; kept "$base/rel-0.9.42" "bản phát hành thứ hai"
kept "$base/rel-0.9.43/Packages/Core/.build" ".build của bản mới nhất"
kept "$base/rel-0.9.9" "--xoa không xoá mã nguồn bản sao"; gone "$base/rel-0.9.9/Packages/Core/.build" ".build bản sao cũ"
kept "$base/rel-0.9.41" "--xoa không xoá mã nguồn bản sao"; gone "$base/rel-0.9.41/Packages/Core/.build" ".build bản sao cũ"
[[ "$out" == *"--xoa-ban-sao-cu"* ]] || { echo "LỖI: thiếu gợi ý --xoa-ban-sao-cu"; fail=1; }
kept "$base/rel-0.9.39/sua-tay.txt" "bản sao có sửa tay"; gone "$base/rel-0.9.39/Packages/Core/.build" ".build bản có sửa tay"
kept "$base/rel-0.9.38" "bản sao có commit chưa đẩy"
[[ "$out" == *"commit chưa đẩy"* ]] || { echo "LỖI: thiếu dòng commit chưa đẩy"; fail=1; }
[[ "$out" == *"Cần xác nhận"* ]] || { echo "LỖI: thiếu dòng Cần xác nhận"; fail=1; }
gone "$base/phat-hanh/0.9.30/.lam" "thư mục làm dở"; kept "$base/phat-hanh/0.9.30/TrinhChieu-0.9.30.dmg" "gói dmg"
gone "$base/dd/TrinhChieu-mo-coi" "DerivedData mồ côi"; kept "$base/dd/rel-0.9.41-ab" "DerivedData của bản sao còn"
kept "$base/dd/rel-0.9.43-cd" "DerivedData của bản sao còn, vừa dùng"
kept "$mine" "DerivedData của repo đang chạy"; gone "$mine/Logs/Test/cu.xcresult" "kết quả test cũ"
kept "$xdd/TrinhChieu-abc" "không xoá trong ~/Library"; kept "$xdd/ModuleCache.noindex" "bộ đệm chung"
[[ "$out" == *"$xdd/TrinhChieu-abc"* ]] || { echo "LỖI: DerivedData ~/Library phải được liệt kê"; fail=1; }
kept "$outside" "ngoài gốc"

"$script" --xoa-ban-sao-cu >/dev/null 2>&1
gone "$base/rel-0.9.9" "--xoa-ban-sao-cu bỏ bản sao sạch cũ"; gone "$base/rel-0.9.41" "--xoa-ban-sao-cu bỏ bản sao sạch"
gone "$base/rel-0.9.40" "bản sao chỉ có ._.DS_Store là sạch"; gone "$base/dd/rel-0.9.41-ab" "DerivedData của bản sao vừa xoá"
kept "$base/rel-0.9.39/sua-tay.txt" "--xoa-ban-sao-cu giữ bản có sửa tay"; kept "$base/rel-0.9.38" "giữ bản có commit chưa đẩy"
kept "$base/rel-0.9.43" "--xoa-ban-sao-cu giữ bản mới nhất"

# Worktree mồ côi có commit chưa đẩy: chỉ liệt kê, không prune.
fake="$tmp/repo" && make_rel "$fake" && git -C "$fake" worktree add -q --detach "$tmp/wt-mat" 2>/dev/null
git -C "$tmp/wt-mat" -c user.email=t@t -c user.name=t commit -q --allow-empty -m chua-day
rm -rf "$tmp/wt-mat"
out=$(TRINHCHIEU_DON_REPO="$fake" "$script" --xoa 2>&1)
[[ "$out" == *"worktree mồ côi"*"1 commit chưa đẩy"* ]] || { echo "LỖI: thiếu dòng worktree mồ côi"; echo "$out"; fail=1; }
[[ -n "$(git -C "$fake" worktree list --porcelain | grep prunable)" ]] || { echo "LỖI: worktree mồ côi bị prune"; fail=1; }

make_dd "$base/dd-0"; stamp 40 "$base/dd-0"
CI=1 "$script" --tu-dong >/dev/null 2>&1
kept "$base/dd-0" "CI không dọn"
"$script" --tu-dong >/dev/null 2>&1 || { echo "LỖI: --tu-dong thoát mã khác 0"; fail=1; }
gone "$base/dd-0" "--tu-dong dọn dd cũ"

"$script" --lung-tung >/dev/null 2>&1
[[ $? -eq 64 ]] || { echo "LỖI: tuỳ chọn lạ phải thoát 64"; fail=1; }

if ((fail == 0)); then echo "don-tep-dung: đạt"; fi
exit "$fail"
