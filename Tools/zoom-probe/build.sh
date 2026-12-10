#!/bin/bash
# Dựng bản thử Zoom Meeting SDK (TZ.5) thành ZoomProbe.app trong build/ (không vào repo).
# SDK phải có sẵn ở Vendor/ZoomSDK (giải nén zip tải từ Zoom Marketplace bằng scripts/tai-zoom-sdk.sh).
# Ký: SIGN_IDENTITY (mặc định "-" là ký tạm); đặt "Developer ID Application: ..." để thử câu 6.
set -euo pipefail
cd "$(dirname "$0")"
ROOT=$(cd ../.. && pwd)
SDK=$(ls -d "$ROOT"/Vendor/ZoomSDK/zoom-sdk-macos-*/ZoomSDK 2>/dev/null | sort -V | tail -1)
[ -d "$SDK" ] || { echo "Chưa có SDK trong Vendor/ZoomSDK. Chạy scripts/tai-zoom-sdk.sh <tệp zip>"; exit 1; }
IDENTITY="${SIGN_IDENTITY:--}"
TS="--timestamp=none"; [ "$IDENTITY" != "-" ] && TS="--timestamp"
APP=${APP_OUT:-build/ZoomProbe.app}
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks"
clang -Wno-protocol -fobjc-arc -fmodules -O2 -arch arm64 -mmacosx-version-min=15.0 \
    -F "$SDK" -framework ZoomSDK -framework AppKit -framework Accelerate -framework Security \
    -Wl,-rpath,@executable_path/../Frameworks \
    Sources/main.m Sources/ProbeSupport.m -o "$APP/Contents/MacOS/ZoomProbe"
cp Info.plist "$APP/Contents/Info.plist"
# Mọi thư viện của SDK vào Contents/Frameworks như dự án mẫu của Zoom.
rsync -a --exclude .DS_Store --exclude fipsmodule.cnf "$SDK"/ "$APP/Contents/Frameworks/"
echo "Ký bằng: $IDENTITY"
# Ký từ trong ra ngoài: dylib, framework, bundle, app con, rồi app chính (hardened runtime).
find "$APP/Contents/Frameworks" -depth \( -name "*.dylib" -o -name "*.framework" -o -name "*.bundle" -o -name "*.app" \) -print0 |
    while IFS= read -r -d '' item; do
        codesign --force --options runtime $TS --sign "$IDENTITY" "$item" >/dev/null 2>&1 || echo "  ký lỗi: ${item#$APP/}"
    done
codesign --force --options runtime $TS --entitlements ZoomProbe.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP" && echo "Đã dựng $APP ($(du -sh "$APP" | cut -f1))"
