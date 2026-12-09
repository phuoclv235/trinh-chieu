#!/bin/bash
# Mở N người dự ảo gửi hình giả (có mã thời gian để đo trễ) vào một phòng, để đo 9, 16, 25 luồng.
# Mã JWT tạo một lần rồi truyền qua biến môi trường (hạn 2 giờ, không ghi ra tệp), để Keychain chỉ bị đọc một lần.
# Không đổi HOME cho từng người gửi: SDK sẽ đòi tạo Keychain mới và hiện hộp "Keychain Not Found".
# Cách dùng: Tools/zoom-probe/nhieu-nguoi-gui.sh <N> <số phòng> <mật khẩu> [từ số] [tham số thêm]
# Dừng: pkill -f "ZoomProbe -mode send"
set -euo pipefail
cd "$(dirname "$0")"
APPDIR=${APP_OUT:-build/ZoomProbe.app}
N=$1; MEETING=$2; PASS=$3; FROM=${4:-1}; shift 3; [ $# -gt 0 ] && shift
LOGS="$HOME/TrinhChieuDo/zoom-probe/logs"
mkdir -p "$LOGS"
ZOOM_PROBE_JWT=$("$APPDIR"/Contents/MacOS/ZoomProbe -mode jwt 2>/dev/null | tail -1)
export ZOOM_PROBE_JWT
for n in $(seq "$FROM" $((FROM + N - 1))); do
    i=$(printf "%02d" "$n")
    "$APPDIR"/Contents/MacOS/ZoomProbe -mode send -meeting "$MEETING" -password "$PASS" \
        -name "Ảo $i" "$@" >"$LOGS/gui-$i.log" 2>&1 &
    sleep 2
done
echo "Đã mở $N người gửi. Nhật ký: $LOGS"
