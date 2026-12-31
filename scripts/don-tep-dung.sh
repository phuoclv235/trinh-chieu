#!/usr/bin/env bash
# Dọn tệp dựng cũ để trống ổ đĩa máy dựng (Mac Studio, MacBook). Chỉ xoá thứ dựng lại được, chỉ trong các thư mục
# mà các kịch bản của repo hay phiên thử tự tạo:
#   ~/TrinhChieuDo/dd     DerivedData của check.sh --full, phat-hanh.sh (mỗi bản sao repo một thư mục, xem
#                         --thu-muc-dung); không dựng vào ~/Library nữa
#   ~/TrinhChieuDo        thư mục dựng .dd, dd-*, bản sao phát hành rel-*, phat-hanh/<bản>/.lam
#   ~/TrinhChieuDo/thu    gốc dựng cố định của phiên thử, chụp hình (dd-*, app-*.app); phiên thử dựng ở đây, không
#                         dựng trong thư mục nháp tạm của phiên (đổi mỗi phiên)
#   TRINHCHIEU_DON_NHAP   thêm gốc khác cùng kiểu thu/ (cách nhau bằng dấu hai chấm)
# Không bao giờ xoá trong ~/Library: DerivedData cũ còn ở ~/Library/Developer/Xcode/DerivedData chỉ được liệt kê.
#
# Cách dùng:
#   scripts/don-tep-dung.sh            xem trước: in danh sách sẽ xoá và dung lượng, không xoá gì
#   scripts/don-tep-dung.sh --xoa      xoá theo danh sách đó
#   scripts/don-tep-dung.sh --tu-dong  như --xoa nhưng gọn, không bao giờ làm lỗi lệnh gọi nó (check.sh --full,
#                                      cai-app.sh, phat-hanh.sh, run-in-applications.sh gọi sau khi dựng xong)
#   scripts/don-tep-dung.sh --xoa-ban-sao-cu  như --xoa, thêm bỏ cả bản sao rel-* cũ đã sạch và đã đẩy (gọi tay)
#   scripts/don-tep-dung.sh --thu-muc-dung  in (và tạo) thư mục DerivedData riêng của bản sao repo này
#
# Luật giữ (docs/don-tep-dung.md):
#   - Thứ dùng trong TRINHCHIEU_DON_NGAY ngày gần nhất (mặc định 3; ổ trống dưới TRINHCHIEU_DON_TRONG_GB, mặc định 40,
#     thì 1 ngày) và thứ vừa đụng trong 6 giờ thì giữ. Mỗi nhóm dd-*, app-*.app luôn giữ 2 cái mới nhất.
#   - Thư mục dựng dùng lại được giữ: ~/TrinhChieuDo/ban-dung/.dd (cai-app.sh), ~/TrinhChieuDo/dd-dev, DerivedData của
#     bản sao repo đang chạy lệnh (chỉ bỏ kết quả test .xcresult cũ).
#   - Bản sao phát hành rel-*: giữ nguyên 2 bản mới nhất. Bản cũ hơn chỉ bỏ .build (tệp dựng), mã nguồn giữ nguyên.
#     Bỏ cả bản sao chỉ khi gọi tay --xoa-ban-sao-cu, và chỉ bản không có thay đổi chưa commit (trừ tệp sinh ra lúc
#     dựng, scripts/don-tep-dung-sinh-ra.txt) và không có commit chưa đẩy. Còn lại liệt kê "Cần xác nhận".
#   - Worktree mồ côi (thư mục đã mất) chỉ được liệt kê kèm số commit chưa đẩy; không chạy git worktree prune, vì
#     prune làm mất tên cuối cùng trỏ tới commit chưa đẩy và git gc có thể xoá chúng.
#   - Gói .dmg, appcast, dSYM ở phat-hanh/<bản> không bao giờ xoá (để lùi bản); chỉ bỏ thư mục làm dở .lam.
#   - Có lượt dựng đang chạy (xcodebuild, swift-build, swift-test) thì không xoá gì.
#   - TRINHCHIEU_KHONG_DON=1 hoặc biến CI có giá trị: --tu-dong không làm gì.
set -uo pipefail

mode="${1:---xem}"
case "$mode" in
  --xem | --xoa | --xoa-ban-sao-cu | --tu-dong | --thu-muc-dung) ;;
  *)
    echo "Cách dùng: scripts/don-tep-dung.sh [--xem | --xoa | --xoa-ban-sao-cu | --tu-dong | --thu-muc-dung]" >&2
    exit 64
    ;;
esac

if [[ "$mode" == "--tu-dong" ]]; then
  if [[ "${TRINHCHIEU_KHONG_DON:-0}" == "1" || -n "${CI:-}" ]]; then exit 0; fi
  # Lệnh gọi (check.sh, cai-app.sh) không được hỏng vì bước dọn: mọi lỗi ở đây chỉ in cảnh báo.
  set +e
fi

script_dir="$(cd "$(dirname "$0")" && pwd -P)"
# TRINHCHIEU_DON_REPO chỉ dùng cho test tự kiểm (repo giả có worktree mồ côi).
repo="${TRINHCHIEU_DON_REPO:-$(cd "$script_dir/.." && pwd -P)}"
base="${TRINHCHIEU_DO_DIR:-$HOME/TrinhChieuDo}"
xdd="${TRINHCHIEU_XCODE_DD:-$HOME/Library/Developer/Xcode/DerivedData}"
days="${TRINHCHIEU_DON_NGAY:-3}"
min_free_gb="${TRINHCHIEU_DON_TRONG_GB:-40}"
recent_minutes=360
keep_newest=2
keep_releases=2
generated_list="$script_dir/don-tep-dung-sinh-ra.txt"
dd_root="$base/dd"

# Thư mục DerivedData riêng của một bản sao repo: tên thư mục repo + 8 ký tự băm đường dẫn (hai bản sao cùng tên không
# chung), kèm tệp .nguon ghi đường dẫn bản sao để biết khi nào thư mục thành mồ côi.
derived_for() {
  local hash
  hash=$(printf '%s' "$1" | { shasum 2>/dev/null || sha1sum; } | cut -c1-8)
  echo "$dd_root/$(basename "$1")-$hash"
}
if [[ "$mode" == "--thu-muc-dung" ]]; then
  dir=$(derived_for "$repo")
  mkdir -p "$dir" && printf '%s\n' "$repo" >"$dir/.nguon"
  echo "$dir"
  exit 0
fi
now=$(date +%s)

say() { [[ "$mode" == "--tu-dong" ]] || echo "$@"; }

# Ngày sửa của một đường dẫn (giây), chạy được cả macOS (BSD stat) và Linux (GNU stat, dùng cho test).
mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null || echo 0; }

# Lần dùng cuối của một thư mục dựng: mới nhất trong chính nó và hai tầng con (Build/Products, Logs/Build…). Không
# quét cả cây để không chậm trên thư mục hàng chục GB.
last_use() {
  local dir="$1" newest=0 t entry
  for entry in "$dir" "$dir"/* "$dir"/*/*; do
    [[ -e "$entry" ]] || continue
    t=$(mtime "$entry")
    ((t > newest)) && newest=$t
  done
  echo "$newest"
}

size_kb() { du -sk "$1" 2>/dev/null | awk '{print $1}'; }
human() { awk -v k="${1:-0}" 'BEGIN { if (k >= 1048576) printf "%.1f GB", k/1048576; else printf "%.0f MB", k/1024 }'; }

free_gb() {
  local target="$base"
  [[ -d "$target" ]] || target="$HOME"
  if [[ -n "${TRINHCHIEU_DON_TRONG_GIA:-}" ]]; then echo "$TRINHCHIEU_DON_TRONG_GIA"; return; fi
  df -Pk "$target" 2>/dev/null | awk 'NR == 2 { printf "%d", $4 / 1048576 }'
}

free_now=$(free_gb)
if [[ -n "$free_now" ]] && ((free_now < min_free_gb)); then
  days=1
fi
max_age=$((days * 86400))

# Đường dẫn thật phải nằm trong một gốc được phép, không phải chính gốc, không qua liên kết mềm.
allowed_roots=("$base")
extra_roots=("$base/thu")
IFS=':' read -r -a more_roots <<<"${TRINHCHIEU_DON_NHAP:-}"
for root in "${more_roots[@]+"${more_roots[@]}"}"; do [[ -n "$root" ]] && extra_roots+=("$root"); done
for root in "${more_roots[@]+"${more_roots[@]}"}"; do [[ -n "$root" ]] && allowed_roots+=("$root"); done

inside_allowed() {
  local path="$1" real root real_root
  [[ -L "$path" ]] && return 1
  real=$(cd "$path" 2>/dev/null && pwd -P) || real="$path"
  [[ -e "$path" && ! -d "$path" ]] && real="$(cd "$(dirname "$path")" && pwd -P)/$(basename "$path")"
  for root in "${allowed_roots[@]}"; do
    real_root=$(cd "$root" 2>/dev/null && pwd -P) || continue
    [[ "$real" == "$real_root" ]] && return 1
    [[ "$real" == "$real_root"/* ]] && return 0
  done
  return 1
}

# Danh sách: "kb<TAB>đường dẫn<TAB>lý do"
plan_delete=()
plan_keep=()

add_delete() { # add_delete <đường dẫn> <lý do>
  local path="$1" why="$2"
  inside_allowed "$path" || { plan_keep+=("0	$path	ngoài thư mục được phép dọn"); return; }
  # Thư mục dựng không bao giờ là một repo: có .git thì là chỗ khác, dừng tay.
  if [[ "$why" != bản\ sao* && -e "$path/.git" ]]; then
    plan_keep+=("0	$path	có .git, không phải thư mục dựng")
    return
  fi
  plan_delete+=("$(size_kb "$path")	$path	$why")
}

add_keep() { plan_keep+=("$(size_kb "$1")	$1	$2"); }

old_enough() { # old_enough <đường dẫn>: đủ cũ để xoá
  local used
  used=$(last_use "$1")
  ((now - used >= max_age && now - used >= recent_minutes * 60))
}

# Nhóm thư mục dùng một lần (dd-*, app-*.app): giữ keep_newest cái mới nhất, còn lại đủ cũ thì xoá.
sweep_group() { # sweep_group <lý do> <đường dẫn>...
  local why="$1" path used
  shift
  local rows=()
  for path in "$@"; do
    [[ -e "$path" ]] || continue
    used=$(last_use "$path")
    rows+=("$used	$path")
  done
  ((${#rows[@]} == 0)) && return
  local index=0
  while IFS=$'\t' read -r used path; do
    index=$((index + 1))
    if ((index <= keep_newest)); then continue; fi
    old_enough "$path" && add_delete "$path" "$why"
  done < <(printf '%s\n' "${rows[@]+"${rows[@]}"}" | sort -rn)
}

# 1. Thư mục dựng trong ~/TrinhChieuDo.
if [[ -d "$base" ]]; then
  shopt -s nullglob
  dd_dirs=()
  for path in "$base"/dd-* "$base"/*/.dd "$base"/*/*/.dd; do
    case "$path" in
      "$base/dd-dev" | "$base/ban-dung/.dd" | "$dd_root") continue ;;
    esac
    [[ -d "$path" ]] && dd_dirs+=("$path")
  done
  sweep_group "thư mục dựng một lần, lâu không dùng" "${dd_dirs[@]+"${dd_dirs[@]}"}"

  # 2. Bản sao phát hành rel-<bản>: giữ keep_releases bản mới nhất theo số bản.
  rels=()
  while IFS= read -r path; do [[ -n "$path" ]] && rels+=("$path"); done < <(
    for path in "$base"/rel-*; do [[ -d "$path" ]] && echo "$path"; done | sort -t- -k2 -V -r
  )
  index=0
  for path in "${rels[@]+"${rels[@]}"}"; do
    index=$((index + 1))
    ((index <= keep_releases)) && continue
    # Tuổi bản sao tính từ lúc clone, checkout (.git/HEAD): lượt dọn bỏ .build làm đổi ngày sửa thư mục con.
    if [[ -f "$path/.git/HEAD" ]]; then
      used=$(mtime "$path/.git/HEAD")
      ((now - used >= max_age)) || continue
    else
      old_enough "$path" || continue
    fi
    dirty=""
    unpushed=""
    if [[ -e "$path/.git" ]]; then
      dirty=$(git -C "$path" status --porcelain 2>/dev/null | awk '{ print $NF }' | while IFS= read -r file; do
        matched=0
        if [[ -f "$generated_list" ]]; then
          while IFS= read -r pattern; do
            [[ -z "$pattern" || "$pattern" == \#* ]] && continue
            # shellcheck disable=SC2053 # mẫu glob có chủ ý
            [[ "$file" == $pattern ]] && matched=1 && break
          done <"$generated_list"
        fi
        ((matched)) || echo "$file"
      done)
      unpushed=$(git -C "$path" rev-list HEAD --not --remotes 2>/dev/null | head -1)
    else
      dirty="(không phải bản sao git)"
    fi
    if [[ -z "$dirty" && -z "$unpushed" && "$mode" == "--xoa-ban-sao-cu" ]]; then
      add_delete "$path" "bản sao phát hành cũ, sạch và đã đẩy (clone lại được)"
      continue
    fi
    # Mặc định giữ mã, chỉ bỏ phần dựng.
    while IFS= read -r build; do
      add_delete "$build" "phần dựng của bản sao phát hành cũ"
    done < <(find "$path" -maxdepth 3 -type d -name .build -not -path '*/.build/*' 2>/dev/null)
    if [[ -z "$dirty" && -z "$unpushed" ]]; then
      add_keep "$path" "bản sao phát hành cũ, sạch và đã đẩy: bỏ được bằng --xoa-ban-sao-cu"
    else
      count=$(printf '%s\n' "$dirty" | grep -c . || true)
      reason="Cần xác nhận: bản sao phát hành cũ có $count tệp đổi chưa commit"
      [[ -n "$unpushed" ]] && reason="Cần xác nhận: bản sao phát hành cũ có commit chưa đẩy"
      add_keep "$path" "$reason"
    fi
  done

  # 3. Thư mục làm dở của phat-hanh.sh (lần phát hành hỏng giữa chừng). Gói .dmg, appcast, dSYM giữ nguyên.
  for path in "$base"/phat-hanh/*/.lam; do
    [[ -d "$path" ]] && old_enough "$path" && add_delete "$path" "thư mục làm dở của lần phát hành cũ"
  done
  shopt -u nullglob
fi

# 4. Gốc nháp của phiên thử: dd-* và app-*.app.
for root in "${extra_roots[@]}"; do
  [[ -n "$root" && -d "$root" ]] || continue
  shopt -s nullglob
  scratch_dd=("$root"/dd-*)
  scratch_apps=("$root"/app-*.app)
  shopt -u nullglob
  sweep_group "thư mục dựng của phiên thử, lâu không dùng" "${scratch_dd[@]+"${scratch_dd[@]}"}"
  sweep_group "bản app chép để thử, lâu không dùng" "${scratch_apps[@]+"${scratch_apps[@]}"}"
done

# 5. DerivedData riêng trong ~/TrinhChieuDo/dd: của bản sao đang chạy lệnh thì giữ, chỉ bỏ kết quả test cũ; mồ côi
# (bản sao đã xoá hay vừa xếp vào danh sách xoá) hay lâu không dùng thì xoá.
if [[ -d "$dd_root" ]]; then
  shopt -s nullglob
  mine=$(derived_for "$repo")
  for path in "$dd_root"/*; do
    [[ -d "$path" ]] || continue
    if [[ "$path" == "$mine" ]]; then
      for result in "$path"/Logs/Test/*.xcresult; do
        old_enough "$result" && add_delete "$result" "kết quả test cũ"
      done
      continue
    fi
    used=$(last_use "$path")
    ((now - used < recent_minutes * 60)) && continue
    source=""
    [[ -f "$path/.nguon" ]] && source=$(head -1 "$path/.nguon")
    for row in "${plan_delete[@]+"${plan_delete[@]}"}"; do
      if [[ -n "$source" && "$source" == "$(cut -f2 <<<"$row")" ]]; then source="$source.da-xoa"; fi
    done
    if [[ -n "$source" && ! -e "$source" ]]; then
      add_delete "$path" "DerivedData mồ côi (bản sao đã xoá)"
    elif old_enough "$path"; then
      add_delete "$path" "DerivedData lâu không dùng"
    fi
  done
  shopt -u nullglob
fi

# 6. DerivedData cũ của dự án trong ~/Library (trước khi chuyển sang ~/TrinhChieuDo/dd): chỉ liệt kê, không xoá.
if [[ -d "$xdd" ]]; then
  shopt -s nullglob
  for path in "$xdd"/TrinhChieu-* "$xdd"/ZoomBridge* "$xdd"/Syphon-* "$xdd"/ZoomProbe*; do
    [[ -d "$path" ]] && old_enough "$path" && add_keep "$path" "DerivedData cũ trong ~/Library, Hệ thống không xoá ở đây"
  done
  shopt -u nullglob
fi

# 7. Worktree mồ côi của repo (thư mục đã mất): chỉ liệt kê kèm số commit chưa đẩy, không prune.
if git -C "$repo" rev-parse --git-dir >/dev/null 2>&1; then
  wt_path=""
  wt_head=""
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wt_path="${line#worktree }" ;;
      "HEAD "*) wt_head="${line#HEAD }" ;;
      prunable*)
        ahead=$(git -C "$repo" rev-list --count "$wt_head" --not --remotes 2>/dev/null || echo "?")
        plan_keep+=("0	$wt_path	Cần xác nhận: worktree mồ côi (thư mục đã mất), $ahead commit chưa đẩy; Hệ thống không prune")
        ;;
    esac
  done < <(git -C "$repo" worktree list --porcelain 2>/dev/null)
fi

# Bỏ dòng trùng (một thư mục .build có thể đã nằm trong thư mục sẽ xoá).
total=0
final=()
for row in "${plan_delete[@]+"${plan_delete[@]}"}"; do
  IFS=$'\t' read -r kb path why <<<"$row"
  covered=0
  for other in "${plan_delete[@]+"${plan_delete[@]}"}"; do
    other_path=$(cut -f2 <<<"$other")
    [[ "$path" == "$other_path"/* ]] && covered=1 && break
  done
  ((covered)) && continue
  final+=("$row")
  total=$((total + ${kb:-0}))
done

busy=$(ps -axo command= 2>/dev/null | grep -E '(^|/)(xcodebuild|swift-build|swift-test)( |$)' | grep -v grep | head -1)

say "Ổ trống: ${free_now:-?} GB. Xoá thứ không dùng trong $days ngày."
if ((${#final[@]} == 0)); then
  say "Không có gì để dọn."
else
  say ""
  say "Sẽ xoá (dựng lại được):"
  for row in "${final[@]+"${final[@]}"}"; do
    IFS=$'\t' read -r kb path why <<<"$row"
    say "  $(human "$kb")	$path	($why)"
  done
  say "Tổng: $(human "$total")"
fi
if ((${#plan_keep[@]} > 0)); then
  say ""
  say "Giữ lại, bạn tự quyết:"
  for row in "${plan_keep[@]+"${plan_keep[@]}"}"; do
    IFS=$'\t' read -r kb path why <<<"$row"
    say "  $(human "$kb")	$path	($why)"
  done
fi

if [[ "$mode" == "--xem" ]]; then
  ((${#final[@]} > 0)) && echo && echo "Chưa xoá gì. Chạy lại với --xoa để dọn."
  exit 0
fi
((${#final[@]} == 0)) && exit 0

if [[ -n "$busy" ]]; then
  echo "Dọn tệp dựng: bỏ qua lần này vì đang có lượt dựng chạy." >&2
  exit 0
fi

lock="$base/.don-tep-dung.lock"
mkdir -p "$base" 2>/dev/null
if ! mkdir "$lock" 2>/dev/null; then
  echo "Dọn tệp dựng: lượt dọn khác đang chạy, bỏ qua." >&2
  exit 0
fi
trap 'rmdir "$lock" 2>/dev/null' EXIT

freed=0
failed=0
for row in "${final[@]+"${final[@]}"}"; do
  IFS=$'\t' read -r kb path why <<<"$row"
  # Kiểm lại ngay trước khi xoá: vẫn trong gốc được phép, không có lượt dựng vừa bắt đầu.
  inside_allowed "$path" || continue
  ps -axo command= 2>/dev/null | grep -E '(^|/)(xcodebuild|swift-build|swift-test)( |$)' | grep -v grep -q && break
  if rm -rf "$path" 2>/dev/null && [[ ! -e "$path" ]]; then
    freed=$((freed + ${kb:-0}))
  else
    failed=$((failed + 1))
  fi
done

msg="Dọn tệp dựng: trống thêm $(human "$freed")"
((failed > 0)) && msg+=", $failed mục không xoá được"
echo "$msg."
exit 0
