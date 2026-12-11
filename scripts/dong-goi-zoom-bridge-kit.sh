#!/bin/bash
# TZ.16: dựng gói Cầu nối Zoom đã ký Developer ID, nén, rồi đưa lên bản phát hành `kit-<phiên bản>` của kho GitHub
# RIÊNG TƯ (mặc định phuoclv235/trinh-chieu-zoom-kit). Repo ứng dụng để công khai: tuyệt đối không đưa gói lên đó.
# Chạy trên máy Mac có SDK (Vendor/ZoomSDK) và chứng chỉ Developer ID; gh đã đăng nhập tài khoản có quyền ghi kho.
#   scripts/dong-goi-zoom-bridge-kit.sh            dựng, nén, đưa lên kho (bỏ qua nếu kho đã có đúng phiên bản)
#   NO_UPLOAD=1 scripts/dong-goi-zoom-bridge-kit.sh  chỉ dựng và nén ra dist/ (chép USB, NAS rồi "Chọn tệp gói…")
#   KIT_REPO=chu/ten ...                           đổi kho riêng tư
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
REPO=${KIT_REPO:-phuoclv235/trinh-chieu-zoom-kit}
[ "$REPO" = "phuoclv235/trinh-chieu" ] && { echo "Không đưa SDK Zoom lên repo công khai."; exit 1; }
VERSION=$("$ROOT/scripts/zoom-kit-version.sh")
"$ROOT/scripts/zoom-kit-version.sh" --check
TAG="kit-$VERSION"
NAME="ZoomBridgeKit-$VERSION.zip"
DIST="$ROOT/dist"
mkdir -p "$DIST"

if [ -z "${NO_UPLOAD:-}" ]; then
    command -v gh >/dev/null || { echo "Cần gh (brew install gh) và gh auth login."; exit 1; }
    if ! gh repo view "$REPO" >/dev/null 2>&1; then
        echo "Kho $REPO chưa có: tạo kho RIÊNG TƯ."
        gh repo create "$REPO" --private --add-readme --description "Gói Cầu nối Zoom của TrinhChieu (riêng tư, không phát hành công khai)"
    fi
    [ "$(gh repo view "$REPO" --json visibility -q .visibility)" = "PRIVATE" ] ||
        { echo "Kho $REPO không phải riêng tư. Dừng để không lộ SDK Zoom."; exit 1; }
    if gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
        echo "Kho đã có $TAG. Không cần đưa lại."
        exit 0
    fi
fi

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
SIGN_IDENTITY="${SIGN_IDENTITY:-Developer ID Application}" OUT="$WORK/ZoomBridge" "$ROOT/scripts/dung-zoom-bridge-kit.sh"
TEAM=$(codesign -dv "$WORK/ZoomBridge/ZoomBridgeHost.app" 2>&1 | sed -n 's/^TeamIdentifier=//p')
[ -n "$TEAM" ] && [ "$TEAM" != "not set" ] || { echo "Gói chưa ký Developer ID (TeamIdentifier trống)."; exit 1; }
rm -f "$DIST/$NAME"
ditto -c -k --keepParent "$WORK/ZoomBridge/ZoomBridgeHost.app" "$DIST/$NAME"
SUM=$(shasum -a 256 "$DIST/$NAME" | cut -d' ' -f1)
echo "Gói: $DIST/$NAME ($(du -h "$DIST/$NAME" | cut -f1)), Team $TEAM, SHA-256 $SUM"

if [ -n "${NO_UPLOAD:-}" ]; then
    echo "Chép tệp này sang máy cần cài rồi bấm \"Chọn tệp gói…\" ở dòng Cầu nối Zoom."
    exit 0
fi
gh release create "$TAG" "$DIST/$NAME" --repo "$REPO" --title "Cầu nối Zoom $VERSION" \
    --notes "Gói Cầu nối Zoom bản $VERSION (Team $TEAM). SHA-256: $SUM. Dựng từ $(git -C "$ROOT" rev-parse --short HEAD)."
echo "Đã đưa $TAG lên $REPO. Máy nào cũng bấm \"Cài Cầu nối Zoom\" là xong."
