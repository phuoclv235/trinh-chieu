#!/usr/bin/env bash
# Test tự kiểm của scripts/ban-do.py trên một repo giả trong thư mục tạm: bản đồ khớp thì đạt; thêm tệp, xoá tệp,
# đổi tên kiểu chính, đường dẫn hỏng, thư mục module mới thì phải đỏ; --sync phải sửa được phần tệp.
set -uo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/ban-do.py"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export BAN_DO_ROOT="$tmp"
fail=0

expect() { # expect <mã thoát cần> <mô tả> <chuỗi cần có trong kết quả hoặc rỗng>
  local want=$1 what=$2 needle=$3 out status
  out=$(python3 "$script" --check 2>&1)
  status=$?
  if [[ $status -ne $want ]] || [[ -n "$needle" && "$out" != *"$needle"* ]]; then
    echo "LỖI: $what: mã thoát $status (cần $want), thiếu \"$needle\""
    echo "$out"
    fail=1
  fi
}

mod="$tmp/Packages/TrinhChieuCore/Sources/Demo"
mkdir -p "$mod" "$tmp/docs"
printf '/// Một kiểu mẫu.\npublic struct Alpha {}\n' >"$mod/Alpha.swift"
printf '# Bản đồ\n\n| `Packages/TrinhChieuCore/Sources/Demo/` | Mẫu |\n' >"$tmp/docs/ban-do-ma.md"
printf '# Gốc\n' >"$tmp/CLAUDE.md"
python3 "$script" --sync >/dev/null 2>&1
sed -i.bak 's/^TODO$/Có nội dung./; s/Mã nhật ký: TODO/Mã nhật ký: `app`/' "$mod/CLAUDE.md"
sed -i.bak '/^## Kiểu chính/,/^## Tệp nguy hiểm/ s/^Có nội dung\.$/`Alpha`/' "$mod/CLAUDE.md"
rm -f "$mod/CLAUDE.md.bak"
expect 0 "bản đồ khớp" "Bản đồ mã khớp"

printf 'public struct Beta {}\n' >"$mod/Beta.swift"
expect 1 "thêm tệp chưa ghi" "thiếu dòng cho tệp \`Beta.swift\`"
python3 "$script" --sync >/dev/null 2>&1
expect 0 "--sync thêm dòng tệp mới" ""

rm "$mod/Beta.swift"
expect 1 "xoá tệp còn dòng" "không còn tồn tại"
python3 "$script" --sync >/dev/null 2>&1
expect 0 "--sync bỏ dòng tệp đã xoá" ""

sed -i.bak 's/struct Alpha/struct Gamma/' "$mod/Alpha.swift" && rm -f "$mod/Alpha.swift.bak"
expect 1 "đổi tên kiểu chính" "kiểu \`Alpha\`"
sed -i.bak 's/struct Gamma/struct Alpha/' "$mod/Alpha.swift" && rm -f "$mod/Alpha.swift.bak"

printf '# Gốc\n\nXem `docs/khong-co.md`.\n' >"$tmp/CLAUDE.md"
expect 1 "đường dẫn hỏng ở CLAUDE.md gốc" "docs/khong-co.md"
printf '# Gốc\n' >"$tmp/CLAUDE.md"

printf '/// Mẫu.\nstruct Log { let l = Logger(subsystem: "x", category: "y") }\n' >"$mod/Log.swift"
mkdir -p "$tmp/App/TrinhChieu/Demo"
mv "$mod/Log.swift" "$tmp/App/TrinhChieu/Demo/Log.swift"
expect 1 "Logger(subsystem:) trong mã ứng dụng" "Log.swift:2: dùng"
rm -rf "$tmp/App"

# Trong repo git: tệp bị .gitignore (bản build cũ trong thư mục module) không tính; tệp mới chưa bị bỏ thì vẫn đỏ.
if command -v git >/dev/null 2>&1; then
  git -C "$tmp" init -q && git -C "$tmp" add -A
  git -C "$tmp" -c user.name=t -c user.email=t@example.invalid commit -qm mau
  printf 'build/\n' >"$mod/.gitignore"
  mkdir -p "$mod/build/Cu.app"
  printf 'struct Cu {}\n' >"$mod/build/Cu.app/Cu.swift"
  expect 0 "tệp build bị .gitignore không tính" "Bản đồ mã khớp"
  printf 'struct Delta {}\n' >"$mod/Delta.swift"
  expect 1 "tệp mới chưa add, chưa bị bỏ, vẫn phải ghi" "thiếu dòng cho tệp \`Delta.swift\`"
  rm -rf "$mod/Delta.swift" "$mod/build" "$mod/.gitignore" "$tmp/.git"
fi

mkdir -p "$tmp/Packages/TrinhChieuCore/Sources/Moi"
printf 'struct Moi {}\n' >"$tmp/Packages/TrinhChieuCore/Sources/Moi/Moi.swift"
expect 1 "module mới thiếu CLAUDE.md" "Moi: thiếu CLAUDE.md"

if [[ $fail -eq 0 ]]; then
  echo "ban-do.py: test tự kiểm đạt."
fi
exit $fail
