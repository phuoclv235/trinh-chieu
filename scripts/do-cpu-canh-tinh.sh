#!/usr/bin/env bash
# Đo CPU lúc đứng yên (T1.16 PR 1), chỉ chạy trên macOS.
#
#   scripts/do-cpu-canh-tinh.sh <đường dẫn .app> [--giay 300] [--lang 30] [--tu-the truoc|che] [--cau-hinh "a b"]
#
# Với mỗi cấu hình công tắc chẩn đoán (DiagnosticSwitches, FramePacer, RenderEngine): thoát sạch Hệ thống, mở lại với
# biến môi trường của cấu hình (Màn chắn tắt: TC_CURTAIN=0), chờ bạn chiếu một trang Kinh Thánh (Enter), chờ lắng
# `--lang` giây, rồi lấy mẫu `top` mỗi giây trong `--giay` giây: CPU trung bình, p95, số lần đánh thức khi rảnh mỗi giây.
# In bảng Markdown để dán vào docs/ket-qua-do-cpu-canh-tinh.md.
#
# Cấu hình: goc (không bật gì), khong-xem-truoc, khong-giu-am, khong-dong-ho, khong-dau-ra, tat-ca.
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi

app="${1:-}"
[[ -d "$app" ]] || { echo "Cách dùng: $0 <TrinhChieu.app> [--giay N] [--lang N] [--tu-the truoc|che] [--cau-hinh \"...\"]" >&2; exit 64; }
shift
seconds=300
settle=30
posture="truoc"
configs="goc khong-xem-truoc khong-giu-am khong-dong-ho khong-dau-ra tat-ca"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --giay) seconds="$2"; shift 2 ;;
    --lang) settle="$2"; shift 2 ;;
    --tu-the) posture="$2"; shift 2 ;;
    --cau-hinh) configs="$2"; shift 2 ;;
    *) echo "Tham số lạ: $1" >&2; exit 64 ;;
  esac
done

bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")"
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
# Đường dẫn thật của gói (/tmp là liên kết tới /private/tmp): chỉ khớp tiến trình của đúng gói này, không đụng bản
# Hệ thống khác cùng tên tiến trình đang chạy trên máy (bản người dùng đang dùng ở /Applications).
app_real="$(cd "$app" && pwd -P)"

env_for() {
  case "$1" in
    goc) echo "" ;;
    khong-xem-truoc) echo "TC_DIAG_NO_PREVIEW=1" ;;
    khong-giu-am) echo "TC_DIAG_NO_KEEPWARM=1" ;;
    khong-dong-ho) echo "TC_DIAG_NO_CLOCKS=1" ;;
    khong-dau-ra) echo "TC_DIAG_NO_OUTPUTS=1" ;;
    tat-ca) echo "TC_DIAG_NO_PREVIEW=1 TC_DIAG_NO_KEEPWARM=1 TC_DIAG_NO_CLOCKS=1 TC_DIAG_NO_OUTPUTS=1" ;;
    *) echo "Cấu hình lạ: $1" >&2; exit 64 ;;
  esac
}

app_pid() {
  pgrep -f "^$app_real/Contents/MacOS/$executable( |\$)" | head -1 || true
}

quit_app() {
  osascript -e "tell application id \"$bundle_id\" to quit" >/dev/null 2>&1 || true
  for _ in $(seq 1 100); do
    [[ -z "$(app_pid)" ]] && return 0
    sleep 0.2
  done
  echo "Hệ thống chưa thoát sau 20 giây" >&2
  return 1
}

rows=()
for config in $configs; do
  quit_app
  open_args=(--env TC_CURTAIN=0)
  for pair in $(env_for "$config"); do open_args+=(--env "$pair"); done
  open -n "${open_args[@]}" "$app"
  pid=""
  for _ in $(seq 1 100); do
    pid="$(app_pid)"
    [[ -n "$pid" ]] && break
    sleep 0.2
  done
  [[ -n "$pid" ]] || { echo "Không thấy tiến trình $executable" >&2; exit 1; }
  echo
  echo "=== $config (pid $pid, tư thế $posture) ==="
  read -r -p "Chiếu một trang Kinh Thánh, đặt cửa sổ đúng tư thế '$posture', rồi bấm Enter... " _
  echo "Chờ lắng $settle giây..."
  sleep "$settle"
  echo "Đo $seconds giây..."
  samples="$(top -l $((seconds + 1)) -s 1 -pid "$pid" -stats cpu,idlew 2>/dev/null \
    | awk '/^[0-9.]+ +[0-9]+/ {print $1, $2}' | tail -n "$seconds")"
  stats="$(echo "$samples" | awk '
    { cpu[NR] = $1; sum += $1; wake += $2 }
    END {
      n = NR; if (n == 0) { print "0 0 0 0"; exit }
      for (i = 1; i <= n; i++) for (j = i + 1; j <= n; j++) if (cpu[j] < cpu[i]) { t = cpu[i]; cpu[i] = cpu[j]; cpu[j] = t }
      p = int(n * 0.95); if (p < 1) p = 1
      printf "%.1f %.1f %.0f %d\n", sum / n, cpu[p], wake / n, n
    }')"
  read -r mean p95 wakes count <<<"$stats"
  rows+=("| $config | $posture | $mean | $p95 | $wakes | $count |")
  echo "CPU trung bình $mean%, p95 $p95%, đánh thức $wakes lần/giây ($count mẫu)"
done
quit_app || true

echo
echo "| Cấu hình | Tư thế cửa sổ | CPU trung bình (%) | CPU p95 (%) | Đánh thức mỗi giây | Số mẫu |"
echo "| --- | --- | --- | --- | --- | --- |"
printf '%s\n' "${rows[@]}"
