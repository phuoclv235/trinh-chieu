#!/bin/bash
# Dựng thành phần Cầu nối Zoom (TZ.7): ZoomBridgeHost.app mang ZoomSDK, đặt ở
# ~/Library/Application Support/TrinhChieu/ZoomBridge (dịch vụ XPC TrinhChieuZoomBridge kiểm chữ ký rồi chuyển sang nó).
# SDK phải có ở Vendor/ZoomSDK (scripts/tai-zoom-sdk.sh). Ký: SIGN_IDENTITY, cùng Team ID với ứng dụng; bản ứng dụng
# dựng cục bộ ký ad hoc thì "-" cũng được. OUT đổi nơi đặt (mặc định cài thẳng vào Application Support).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# Chịu cả SDK giải nén tay còn bọc một lớp thư mục (Vendor/ZoomSDK/ZoomSDK/zoom-sdk-macos-…).
SDK=$(ls -d "$ROOT"/Vendor/ZoomSDK/zoom-sdk-macos-*/ZoomSDK "$ROOT"/Vendor/ZoomSDK/*/zoom-sdk-macos-*/ZoomSDK 2>/dev/null |
    sort -V | tail -1 || true)  # ls lỗi khi một mẫu không khớp: pipefail không được làm script thoát im lặng
[ -n "$SDK" ] && [ -d "$SDK" ] || { echo "Chưa có SDK trong Vendor/ZoomSDK. Chạy scripts/tai-zoom-sdk.sh <tệp zip>"; exit 1; }
IDENTITY="${SIGN_IDENTITY:--}"
# Tên chứng chỉ (vd "Developer ID Application") trùng nhiều mục trong Keychain (nhập hai lần) thì codesign báo mơ hồ:
# đổi sang SHA-1. Mọi mục trùng là cùng một chứng chỉ thì dùng nó; khác nhau thì dừng, nhờ chọn SIGN_IDENTITY=<SHA-1>.
if [ "$IDENTITY" != "-" ] && ! [[ "$IDENTITY" =~ ^[0-9A-Fa-f]{40}$ ]]; then
    HASHES=$(security find-identity -v -p codesigning | grep -F "\"$IDENTITY" | awk '{print $2}' | sort -u || true)
    case $(printf '%s\n' "$HASHES" | grep -c .) in
        0) echo "Không thấy chứng chỉ ký \"$IDENTITY\" (security find-identity -v -p codesigning)."; exit 1 ;;
        1) echo "Ký bằng \"$IDENTITY\" (SHA-1 $HASHES)."; IDENTITY=$HASHES ;;
        *) echo "Có nhiều chứng chỉ khác nhau khớp \"$IDENTITY\":"
           security find-identity -v -p codesigning | grep -F "\"$IDENTITY"
           echo "Chọn một: SIGN_IDENTITY=<SHA-1> $0"; exit 1 ;;
    esac
fi
TS="--timestamp=none"; [ "$IDENTITY" != "-" ] && TS="--timestamp"
OUT=${OUT:-"$HOME/Library/Application Support/TrinhChieu/ZoomBridge"}
KIT="$OUT/ZoomBridgeHost.app"
SRC="$ROOT/Extensions/ZoomBridge"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
B="$TMP/ZoomBridgeHost.app"
mkdir -p "$B/Contents/MacOS" "$B/Contents/Frameworks"
# ZoomSDK tìm thư viện theo tệp chạy chính: SDK phải nằm ở Contents/Frameworks của chính app này.
clang -Wno-protocol -fobjc-arc -fmodules -O2 -arch arm64 -mmacosx-version-min=15.0 \
    -F "$SDK" -framework ZoomSDK -framework AppKit -framework Foundation -framework Accelerate -framework IOSurface -framework QuartzCore \
    -Wl,-rpath,@executable_path/../Frameworks \
    "$SRC/Kit/ZBHost.m" "$SRC/Kit/ZBEngine.m" "$SRC/Kit/ZBStream.m" -o "$B/Contents/MacOS/ZoomBridgeHost"
cp "$SRC/Kit/Info.plist" "$B/Contents/Info.plist"
# TZ.16: ghi phiên bản gói (băm mã Kit) để dịch vụ Cầu nối và bộ cài trong app kiểm khớp bản Hệ thống.
"$ROOT/scripts/zoom-kit-version.sh" --check
KIT_VERSION=$("$ROOT/scripts/zoom-kit-version.sh")
/usr/libexec/PlistBuddy -c "Add :TCKitVersion string $KIT_VERSION" "$B/Contents/Info.plist"
rsync -a --exclude .DS_Store --exclude fipsmodule.cnf "$SDK"/ "$B/Contents/Frameworks/"
# Ký từ trong ra ngoài (hardened runtime), như bản thử TZ.5.
find "$B/Contents/Frameworks" -depth \( -name "*.dylib" -o -name "*.framework" -o -name "*.bundle" -o -name "*.app" \) -print0 |
    while IFS= read -r -d '' item; do
        codesign --force --options runtime $TS --sign "$IDENTITY" "$item" >/dev/null 2>&1 || echo "  ký lỗi: ${item#$B/}"
    done
codesign --force --options runtime $TS --entitlements "$SRC/Kit/ZoomBridgeHost.entitlements" --sign "$IDENTITY" "$B"
codesign --verify --deep --strict "$B"
mkdir -p "$OUT"
rm -rf "$KIT" "$OUT/ZoomBridgeKit.bundle"
mv "$B" "$KIT"
echo "Đã đặt $KIT ($(du -sh "$KIT" | cut -f1)), bản $KIT_VERSION, ký bằng: $IDENTITY"
