#!/usr/bin/env bash
# Tra lỗi CI theo docs/nhat-ky-loi-ci.md.
#   scripts/tra-loi-ci.sh <số PR>        lấy lần chạy đỏ mới nhất của nhánh PR
#   scripts/tra-loi-ci.sh run:<mã run>   lấy các job đỏ của lần chạy đó
#   scripts/tra-loi-ci.sh <tệp log>...    đọc log đã tải sẵn (Mac không có gh cũng dùng được)
# In bước lỗi, test hỏng, dòng error:, rồi mã mục CI-xx khớp. Không khớp mục nào thì báo LỖI MỚI:
# sửa xong phải thêm mục vào docs/nhat-ky-loi-ci.md trong cùng PR.
set -uo pipefail

cd "$(dirname "$0")/.."
log_doc="docs/nhat-ky-loi-ci.md"
repo="phuoclv235/trinh-chieu"

if [[ $# -lt 1 ]]; then
  sed -n '2,7p' "$0" | sed 's/^# \{0,1\}//'
  exit 64
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

fetch_run() {
  local run="$1"
  gh api "repos/$repo/actions/runs/$run/jobs?per_page=50" \
    --jq '.jobs[] | select(.conclusion=="failure" or .conclusion=="cancelled") | [.id, .conclusion] | @tsv' |
    while IFS=$'\t' read -r job conclusion; do
      # Job bị huỷ thường không có log (chưa có máy chạy): lấy lời chú thích của GitHub thay cho log.
      if [[ "$conclusion" == "failure" ]] && gh api "repos/$repo/actions/jobs/$job/logs" >"$work/job-$job.log" 2>/dev/null; then
        continue
      fi
      gh api "repos/$repo/check-runs/$job/annotations" --jq '.[].message' >>"$work/job-$job.log" 2>/dev/null || true
      [[ -s "$work/job-$job.log" ]] || rm -f "$work/job-$job.log"
    done
}

logs=()
arg="$1"
if [[ -f "$arg" ]]; then
  logs=("$@")
elif [[ "$arg" == run:* ]]; then
  fetch_run "${arg#run:}"
elif [[ "$arg" =~ ^[0-9]+$ ]]; then
  branch="$(gh api "repos/$repo/pulls/$arg" --jq .head.ref)"
  gh api "repos/$repo/actions/runs?branch=$branch&status=failure&per_page=10" \
    --jq '.workflow_runs[] | [.head_sha, .id] | @tsv' >"$work/runs.tsv"
  sha="$(head -n1 "$work/runs.tsv" | cut -f1)"
  if [[ -z "$sha" ]]; then
    echo "PR $arg không có lần chạy CI nào đỏ."
    exit 0
  fi
  # Mọi workflow đỏ của commit mới nhất có lỗi (core, tsan, macos).
  awk -F'\t' -v s="$sha" '$1 == s { print $2 }' "$work/runs.tsv" | while read -r run; do fetch_run "$run"; done
else
  echo "Không hiểu đối số: $arg" >&2
  exit 64
fi
if [[ ${#logs[@]} -eq 0 ]]; then
  shopt -s nullglob
  logs=("$work"/job-*.log)
fi
if [[ ${#logs[@]} -eq 0 ]]; then
  echo "Không lấy được log job đỏ nào (job bị huỷ hoặc log đã hết hạn)."
  exit 1
fi

# Đọc cặp (mã mục, dấu hiệu) từ nhật ký: dòng "### CI-NN. ..." rồi "- **Dấu hiệu:** `regex`".
entries="$work/entries.tsv"
awk '
  /^### CI-[0-9]+\./ { id = $2; sub(/\.$/, "", id); title = $0; sub(/^### CI-[0-9]+\. /, "", title) }
  /^- \*\*Dấu hiệu:\*\* `/ && id != "" {
    line = $0
    sub(/^- \*\*Dấu hiệu:\*\* `/, "", line)
    sub(/`[[:space:]]*$/, "", line)
    print id "\t" title "\t" line
    id = ""
  }
' "$log_doc" >"$entries"

status=0
for log in "${logs[@]}"; do
  echo "=== $(basename "$log")"
  echo "--- Bước lỗi"
  grep -hoE 'LỖI +[^[:cntrl:]]+' "$log" | sort -u | sed 's/^/  /'
  echo "--- Test hỏng"
  grep -hoE '✘ Test ("[^"]+"|[A-Za-z0-9_]+\(\))' "$log" | sort -u | head -15 | sed 's/^/  /'
  echo "--- Dòng error: (10 dòng đầu)"
  grep -hE '(error|Fatal error): ' "$log" | grep -v '##\[error\]Process completed' \
    | sed -E 's/^[0-9T:.-]+Z //' | awk '!seen[$0]++' | head -10 | sed 's/^/  /'
  echo "--- Khớp nhật ký lỗi CI"
  matched=0
  while IFS=$'\t' read -r id title pattern; do
    if grep -qE -- "$pattern" "$log"; then
      echo "  $id: $title (xem $log_doc)"
      matched=1
    fi
  done <"$entries"
  if [[ $matched -eq 0 ]]; then
    echo "  LỖI MỚI: không khớp mục nào. Test hỏng đúng phần PR vừa sửa là lỗi mã thật, sửa mã là xong."
    echo "  Còn lại (lỗi máy CI, công cụ, test không liên quan): sửa xong thêm mục CI-NN vào $log_doc trong cùng PR (mẫu ở mục 5)."
    status=3
  fi
  echo
done
exit "$status"
