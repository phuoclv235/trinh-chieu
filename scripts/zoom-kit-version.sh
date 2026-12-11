#!/usr/bin/env bash
# Phiên bản gói Cầu nối Zoom (TZ.16): 12 ký tự đầu của SHA-256 trên mọi tệp trong Extensions/ZoomBridge/Kit.
# Mã Kit (ObjC + Info.plist + KIT_EPOCH) đổi thì phiên bản đổi; Hệ thống đòi đúng phiên bản này khi cài và khi chạy.
#   scripts/zoom-kit-version.sh           in phiên bản
#   scripts/zoom-kit-version.sh --check   so với hằng trong ZoomBridgeKitVersion.swift (check.sh --quick gọi)
#   scripts/zoom-kit-version.sh --write   ghi lại hằng đó sau khi sửa mã Kit
set -euo pipefail
cd "$(dirname "$0")/.."
KIT=Extensions/ZoomBridge/Kit
SWIFT=Extensions/ZoomBridge/Shared/ZoomBridgeKitVersion.swift
if command -v sha256sum >/dev/null 2>&1; then sum() { sha256sum "$@"; }; else sum() { shasum -a 256 "$@"; }; fi
version=$(cd "$KIT" && find . -type f ! -name .DS_Store -print | LC_ALL=C sort | while IFS= read -r f; do sum "$f"; done |
  sum | cut -c1-12)
recorded=$(sed -n 's/.*static let expected = "\([0-9a-f]*\)".*/\1/p' "$SWIFT" 2>/dev/null || true)
case "${1:-}" in
  "") echo "$version" ;;
  --check)
    if [[ "$recorded" != "$version" ]]; then
      echo "Mã Cầu nối (Kit) đã đổi: phiên bản $version, hằng đang ghi ${recorded:-<trống>}." >&2
      echo "Chạy scripts/zoom-kit-version.sh --write rồi đưa tệp $SWIFT vào commit." >&2
      exit 1
    fi
    echo "Phiên bản Cầu nối khớp: $version" ;;
  --write)
    sed -i.bak "s/static let expected = \"[0-9a-f]*\"/static let expected = \"$version\"/" "$SWIFT" && rm -f "$SWIFT.bak"
    echo "Đã ghi phiên bản Cầu nối $version vào $SWIFT" ;;
  *) echo "Cách dùng: scripts/zoom-kit-version.sh [--check|--write]" >&2; exit 64 ;;
esac
