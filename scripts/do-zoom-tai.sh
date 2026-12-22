#!/usr/bin/env bash
# Đo độ mượt dưới tải họp Zoom (TR.7 PR 1), chỉ chạy trên macOS.
#
#   scripts/do-zoom-tai.sh <đường dẫn .app> --nhan <tên cấu hình> [--phut 10] [--lang 30] [--thu-muc <thư mục>]
#                          [--env "TC_DIAG_NO_SURFACE_REUSE=1 ..."]
#
# Mở Hệ thống với `TC_DIAG_FRAME_CSV` (ứng dụng ghi số đo từng đầu ra mỗi giây, `FrameStatsCSV`), chờ bạn dựng cấu
# hình của ma trận đo (Zoom họp có camera, chia sẻ Cửa sổ phát, Cầu nối gửi hình...) và bấm Enter, chờ lắng, rồi lấy
# mẫu CPU của Hệ thống, `WindowServer`, `zoom.us` mỗi giây trong `--phut` phút. Kết thúc in một dòng bảng Markdown cho
# từng đầu ra để dán vào `docs/ket-qua-do-zoom.md`: khung rớt mỗi phút (không lên / trễ), GPU p95, lần gọi vẽ p95, CPU
# trung bình của ba tiến trình. Tệp thô giữ ở `--thu-muc` (mặc định ~/TrinhChieuDo/zoom-tai).
#
# Nên chạy kịch bản tự bấm sẵn có (đổi trang mỗi 5 giây) trong lúc đo, như đặc tả TR.7 mục 3.
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Chỉ chạy trên macOS." >&2
  exit 2
fi

app="${1:-}"
[[ -d "$app" ]] || { echo "Cách dùng: $0 <TrinhChieu.app> --nhan <tên> [--phut N] [--lang N] [--thu-muc D] [--env \"K=V ...\"]" >&2; exit 64; }
shift
label=""
minutes=10
settle=30
outdir="$HOME/TrinhChieuDo/zoom-tai"
extra_env=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --nhan) label="$2"; shift 2 ;;
    --phut) minutes="$2"; shift 2 ;;
    --lang) settle="$2"; shift 2 ;;
    --thu-muc) outdir="$2"; shift 2 ;;
    --env) extra_env="$2"; shift 2 ;;
    *) echo "Tham số lạ: $1" >&2; exit 64 ;;
  esac
done
[[ -n "$label" ]] || { echo "Thiếu --nhan (tên cấu hình, ví dụ zoom-camera-chia-se-720-30)" >&2; exit 64; }
[[ "$label" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "--nhan chỉ gồm chữ không dấu, số, . _ -" >&2; exit 64; }

mkdir -p "$outdir"
stamp="$(date +%Y%m%d-%H%M%S)"
frame_csv="$outdir/$stamp-$label-khung.csv"
cpu_csv="$outdir/$stamp-$label-cpu.csv"

bundle_id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")"
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
app_real="$(cd "$app" && pwd -P)"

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

quit_app
open_args=(--env TC_CURTAIN=0 --env "TC_DIAG_FRAME_CSV=$frame_csv")
for pair in $extra_env; do open_args+=(--env "$pair"); done
open -n "${open_args[@]}" "$app"
pid=""
for _ in $(seq 1 100); do
  pid="$(app_pid)"
  [[ -n "$pid" ]] && break
  sleep 0.2
done
[[ -n "$pid" ]] || { echo "Không thấy tiến trình $executable" >&2; exit 1; }

echo "=== $label (pid $pid) ==="
read -r -p "Dựng cấu hình '$label' (Zoom, chia sẻ, chiếu bài hát có video nền, bật tự bấm), rồi bấm Enter... " _
echo "Chờ lắng $settle giây..."
sleep "$settle"
start="$(date +%s)"
end=$((start + minutes * 60))
echo "Đo $minutes phút (tới $(date -r "$end" +%H:%M:%S))..."

echo "unix_time,app_cpu,windowserver_cpu,zoom_cpu" >"$cpu_csv"
# `ps -o %cpu` là trung bình dài hạn; `top -l 2` cho mức tức thời của giây vừa qua.
while [[ "$(date +%s)" -lt "$end" ]]; do
  now="$(date +%s)"
  line="$(top -l 2 -s 1 -stats pid,cpu,command 2>/dev/null | awk -v app="$pid" '
    /^PID/ { block++ ; next }
    block == 2 && $1 == app { a += $2 }
    block == 2 && $3 == "WindowServer" { w += $2 }
    block == 2 && $3 ~ /^zoom\.us/ { z += $2 }
    END { printf "%.1f,%.1f,%.1f", a, w, z }')"
  echo "$now,$line" >>"$cpu_csv"
done
quit_app || true

/usr/bin/python3 -I - "$frame_csv" "$cpu_csv" "$start" "$end" "$label" <<'PY'
import csv, sys
frame_path, cpu_path, start, end, label = sys.argv[1], sys.argv[2], float(sys.argv[3]), float(sys.argv[4]), sys.argv[5]
minutes = max((end - start) / 60, 1e-9)

def pct(values, p):
    if not values:
        return 0.0
    values = sorted(values)
    rank = max(0, min(len(values) - 1, int(-(-p * len(values) // 1)) - 1))
    return values[rank]

outputs = {}
with open(frame_path, newline="") as handle:
    for row in csv.DictReader(handle):
        t = float(row["unix_time"])
        if t < start or t > end:
            continue
        o = outputs.setdefault((row["output"], row["role"]), {"np": 0, "late": 0, "gpu": [], "cb": [], "fps": []})
        o["np"] += int(row["not_presented"] or 0)
        o["late"] += int(row["late"] or 0)
        o["gpu"].append(float(row["gpu_p95_ms"] or 0))
        o["cb"].append(float(row["callback_p95_ms"] or 0))
        o["fps"].append(int(row["presented"] or 0))

cpu = {"app": [], "ws": [], "zoom": []}
with open(cpu_path, newline="") as handle:
    for row in csv.DictReader(handle):
        cpu["app"].append(float(row["app_cpu"]))
        cpu["ws"].append(float(row["windowserver_cpu"]))
        cpu["zoom"].append(float(row["zoom_cpu"]))
mean = lambda v: sum(v) / len(v) if v else 0.0

print()
print("| Cấu hình | Đầu ra | Khung/giây | Rớt/phút (không lên / trễ) | GPU p95 (ms) | Gọi vẽ p95 (ms) "
      "| CPU Hệ thống (%) | CPU WindowServer (%) | CPU zoom.us (%) |")
print("| --- | --- | --- | --- | --- | --- | --- | --- | --- |")
for (output, role), o in sorted(outputs.items(), key=lambda item: item[0][1]):
    drops = (o["np"] + o["late"]) / minutes
    print(f"| {label} | {role} ({output}) | {mean(o['fps']):.1f} | {drops:.1f} ({o['np']} / {o['late']}) "
          f"| {pct(o['gpu'], 0.95):.2f} | {pct(o['cb'], 0.95):.2f} | {mean(cpu['app']):.1f} "
          f"| {mean(cpu['ws']):.1f} | {mean(cpu['zoom']):.1f} |")
if not outputs:
    print(f"| {label} | (không có đầu ra nào ghi số đo) | | | | | {mean(cpu['app']):.1f} | {mean(cpu['ws']):.1f} "
          f"| {mean(cpu['zoom']):.1f} |")
PY
echo
echo "Tệp thô: $frame_csv, $cpu_csv"
