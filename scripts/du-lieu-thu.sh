#!/usr/bin/env bash
# Bộ dữ liệu thử chụp giao diện (docs/tieu-chi-kiem-giao-dien.md mục 2). Chỉ chạy trên Mac.
#
#   scripts/du-lieu-thu.sh nap [--bundle <mã ứng dụng>] [--thu-muc <thư mục>]
#       Dựng thư viện thử (ScreenshotLibraryTests) vào thư mục riêng, sao lưu cài đặt của app rồi trỏ thư viện của app
#       sang thư mục đó. Không đọc, không ghi thư viện thật.
#   scripts/du-lieu-thu.sh go [--bundle <mã ứng dụng>] [--xoa]
#       Trả cài đặt thư viện như trước khi nạp. --xoa: xoá luôn thư mục thử.
#   scripts/du-lieu-thu.sh trang-thai [--bundle <mã ứng dụng>]
#
# Mã ứng dụng mặc định: TC_APP_BUNDLE_ID trong App/Signing.xcconfig, không có thì App/Signing.base.xcconfig.
# Phải thoát app trước khi nạp hay gỡ: app đang chạy sẽ ghi đè cài đặt.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KEY="app.settings.v1"
BASE="$HOME/TrinhChieuThu"
DEST="$BASE/thu-vien"
BUNDLE=""
DELETE=0
COMMAND="${1:-}"
shift || true
while [[ $# -gt 0 ]]; do
  case "$1" in
    --bundle) BUNDLE="$2"; shift 2 ;;
    --thu-muc) DEST="$2"; shift 2 ;;
    --xoa) DELETE=1; shift ;;
    *) echo "Không hiểu tuỳ chọn: $1" >&2; exit 2 ;;
  esac
done

fail() { echo "Dừng: $*" >&2; exit 1; }

[[ "$(uname)" == "Darwin" ]] || fail "chỉ chạy trên Mac (cần defaults của macOS)."

if [[ -z "$BUNDLE" ]]; then
  for f in "$ROOT/App/Signing.xcconfig" "$ROOT/App/Signing.base.xcconfig"; do
    if [[ -f "$f" ]]; then
      BUNDLE="$(sed -n 's/^[[:space:]]*TC_APP_BUNDLE_ID[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p' "$f" | tail -1)"
      [[ -n "$BUNDLE" ]] && break
    fi
  done
fi
[[ -n "$BUNDLE" ]] || fail "không tìm được mã ứng dụng, truyền --bundle."
BACKUP="$BASE/cai-dat-truoc-khi-nap.$BUNDLE.plist"

app_running() { pgrep -f "/Contents/MacOS/TrinhChieu$" >/dev/null 2>&1; }

# In libraryPath hiện tại của app (rỗng = thư mục mặc định ~/Documents/TrinhChieu).
current_library() {
  local tmp; tmp="$(mktemp)"
  defaults export "$BUNDLE" "$tmp" 2>/dev/null || true
  python3 -I - "$tmp" "$KEY" <<'PY'
import json, plistlib, sys
try:
    data = plistlib.load(open(sys.argv[1], "rb")).get(sys.argv[2])
    print(json.loads(data).get("libraryPath") or "" if data else "")
except Exception:
    print("")
PY
  rm -f "$tmp"
}

# Ghi khoá cài đặt: đối số 1 là tệp plist nguồn (lấy khoá trong đó), đối số 2 là libraryPath mới ("" = giữ như nguồn).
write_settings() {
  local hex
  hex="$(python3 -I - "$1" "$KEY" "$2" <<'PY'
import json, plistlib, sys
src, key, path = sys.argv[1], sys.argv[2], sys.argv[3]
try:
    data = plistlib.load(open(src, "rb")).get(key)
except Exception:
    data = None
if path:
    settings = json.loads(data) if data else {}
    settings["libraryPath"] = path
    data = json.dumps(settings, ensure_ascii=False).encode()
print(data.hex() if data else "")
PY
)"
  if [[ -n "$hex" ]]; then
    defaults write "$BUNDLE" "$KEY" -data "$hex"
  else
    defaults delete "$BUNDLE" "$KEY" 2>/dev/null || true
  fi
}

case "$COMMAND" in
  nap)
    app_running && fail "app TrinhChieu đang chạy. Thoát app rồi chạy lại."
    [[ -f "$BACKUP" ]] && fail "đã nạp rồi (có $BACKUP). Chạy 'go' trước khi nạp lại."
    real="$(current_library)"
    real="${real:-$HOME/Documents/TrinhChieu}"
    dest_abs="$(mkdir -p "$DEST" && cd "$DEST" && pwd -P)"
    real_abs="$(cd "$real" 2>/dev/null && pwd -P || echo "$real")"
    [[ "$dest_abs" == "$real_abs" ]] && fail "thư mục thử trùng thư viện thật ($real)."
    [[ "$dest_abs" == "$HOME/Documents/TrinhChieu" ]] && fail "không dùng thư mục thư viện mặc định làm thư mục thử."
    if [[ -n "$(ls -A "$dest_abs")" && ! -f "$dest_abs/.du-lieu-thu" ]]; then
      fail "$dest_abs có tệp mà không phải bộ dữ liệu thử. Chọn --thu-muc khác."
    fi
    echo "Dựng bộ dữ liệu thử vào $dest_abs …"
    (cd "$ROOT/Packages/TrinhChieuCore" &&
      TRINHCHIEU_DU_LIEU_THU="$dest_abs" swift test --filter ScreenshotLibraryTests 2>&1 | tail -3)
    [[ -f "$dest_abs/.du-lieu-thu" && -d "$dest_abs/plans" ]] || fail "dựng không xong, cài đặt chưa đổi."
    mkdir -p "$BASE"
    defaults export "$BUNDLE" "$BACKUP" 2>/dev/null || plutil -create xml1 "$BACKUP"
    write_settings "$BACKUP" "$dest_abs"
    echo "Xong. App $BUNDLE giờ mở thư viện thử $dest_abs (thư viện thật giữ nguyên: $real)."
    echo "Chụp xong thì thoát app và chạy: scripts/du-lieu-thu.sh go"
    ;;
  go)
    app_running && fail "app TrinhChieu đang chạy. Thoát app rồi chạy lại."
    [[ -f "$BACKUP" ]] || fail "chưa nạp (không có $BACKUP), không có gì để trả."
    write_settings "$BACKUP" ""
    rm -f "$BACKUP"
    now="$(current_library)"
    echo "Đã trả cài đặt. App $BUNDLE mở lại thư viện: ${now:-$HOME/Documents/TrinhChieu (mặc định)}"
    if [[ $DELETE -eq 1 && -f "$DEST/.du-lieu-thu" ]]; then
      rm -rf "$DEST"
      echo "Đã xoá thư mục thử $DEST."
    fi
    ;;
  trang-thai)
    now="$(current_library)"
    echo "App $BUNDLE đang dùng thư viện: ${now:-$HOME/Documents/TrinhChieu (mặc định)}"
    [[ -f "$BACKUP" ]] && echo "Đang nạp bộ dữ liệu thử (gỡ bằng: scripts/du-lieu-thu.sh go)." || echo "Chưa nạp bộ dữ liệu thử."
    ;;
  *)
    sed -n 2,13p "$0" | sed 's/^# \{0,1\}//'
    exit 2
    ;;
esac
