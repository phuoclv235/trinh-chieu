#!/bin/zsh
# Bấm đúp để cập nhật TrinhChieu từ nhánh main và cài vào /Applications.
cd "$(dirname "$0")" && scripts/cai-app.sh
echo
read -k1 "?Bấm phím bất kỳ để đóng cửa sổ này."
