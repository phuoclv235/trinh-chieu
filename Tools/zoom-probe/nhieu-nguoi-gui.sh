#!/bin/bash
# Mở N người dự ảo gửi hình giả (có mã thời gian để đo trễ) vào một phòng, để đo 9, 16, 25 luồng.
# Cách dùng: Tools/zoom-probe/nhieu-nguoi-gui.sh <N> <số phòng> <mật khẩu> [tham số thêm, ví dụ -sendWidth 640 -sendHeight 360]
# Dừng: pkill -f "ZoomProbe -mode send"
set -euo pipefail
cd "$(dirname "$0")"
N=$1; MEETING=$2; PASS=$3; shift 3
LOGS="$HOME/TrinhChieuDo/zoom-probe/logs"
mkdir -p "$LOGS"
for i in $(seq -w 1 "$N"); do
    build/ZoomProbe.app/Contents/MacOS/ZoomProbe -mode send -meeting "$MEETING" -password "$PASS" -name "Ảo $i" "$@" \
        >"$LOGS/gui-$i.log" 2>&1 &
    sleep 2
done
echo "Đã mở $N người gửi. Nhật ký: $LOGS"
