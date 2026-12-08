#!/usr/bin/env bash
# Ghi chú phát hành từ các tệp .changes/*.md thêm vào từ bản phát hành trước (thẻ v* gần nhất). TU.1.
# Cách dùng: scripts/ghi-chu-phat-hanh.sh <phiên-bản> <tệp .md ra> <tệp .html ra>
# Chạy được trên Linux và macOS (chỉ cần git, bash, sed).
set -euo pipefail

if [[ $# -ne 3 ]]; then
  echo "Cách dùng: scripts/ghi-chu-phat-hanh.sh <phiên-bản> <tệp .md> <tệp .html>" >&2
  exit 2
fi
version="$1"
md="$2"
html="$3"
repo="$(cd "$(dirname "$0")/.." && pwd)"

previous="$(git -C "$repo" describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
files=()
if [[ -n "$previous" ]]; then
  while IFS= read -r path; do
    [[ "$path" == .changes/*.md && "$path" != .changes/README.md && -f "$repo/$path" ]] && files+=("$path")
  done < <(git -C "$repo" diff --name-only --diff-filter=A "$previous" HEAD -- .changes)
fi

escape_html() { sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g'; }

features=()
fixes=()
for path in ${files[@]+"${files[@]}"}; do
  kind="$(head -1 "$repo/$path" | tr -d '[:space:]')"
  text="$(tail -n +2 "$repo/$path" | sed -e '/^[[:space:]]*$/d' | tr '\n' ' ' | sed -e 's/[[:space:]]*$//')"
  [[ -n "$text" ]] || continue
  if [[ "$kind" == "minor" ]]; then features+=("$text"); else fixes+=("$text"); fi
done

{
  echo "## TrinhChieu $version"
  if [[ -z "$previous" ]]; then
    echo
    echo "Bản phát hành đầu tiên có tự cập nhật: từ nay Hệ thống báo khi có bản mới (chỉ khi không trình chiếu) và có thể quay về bản trước."
  fi
  if [[ ${#features[@]} -gt 0 ]]; then
    echo
    echo "### Tính năng mới"
    for item in "${features[@]}"; do echo "- $item"; done
  fi
  if [[ ${#fixes[@]} -gt 0 ]]; then
    echo
    echo "### Sửa lỗi và cải tiến"
    for item in "${fixes[@]}"; do echo "- $item"; done
  fi
  if [[ -n "$previous" && ${#features[@]} -eq 0 && ${#fixes[@]} -eq 0 ]]; then
    echo
    echo "Chỉnh sửa nhỏ, không đổi gì bạn thấy được."
  fi
} >"$md"

{
  echo "<h2>TrinhChieu $version</h2>"
  if [[ -z "$previous" ]]; then
    echo "<p>Bản phát hành đầu tiên có tự cập nhật: từ nay Hệ thống báo khi có bản mới (chỉ khi không trình chiếu) và có thể quay về bản trước.</p>"
  fi
  if [[ ${#features[@]} -gt 0 ]]; then
    echo "<h3>Tính năng mới</h3><ul>"
    for item in "${features[@]}"; do echo "<li>$(printf '%s' "$item" | escape_html)</li>"; done
    echo "</ul>"
  fi
  if [[ ${#fixes[@]} -gt 0 ]]; then
    echo "<h3>Sửa lỗi và cải tiến</h3><ul>"
    for item in "${fixes[@]}"; do echo "<li>$(printf '%s' "$item" | escape_html)</li>"; done
    echo "</ul>"
  fi
  if [[ -n "$previous" && ${#features[@]} -eq 0 && ${#fixes[@]} -eq 0 ]]; then
    echo "<p>Chỉnh sửa nhỏ, không đổi gì bạn thấy được.</p>"
  fi
} >"$html"
