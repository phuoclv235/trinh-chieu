#!/usr/bin/env bash
# Bảng mã sự kiện (TR.9 mục 3.2): docs/ma-su-kien.md sinh từ
# Packages/TrinhChieuCore/Sources/CoreModel/Diagnostics/EventCatalog.swift.
#   scripts/ma-su-kien.sh --check   kiểm tệp khớp bảng mã (cũng chạy trong test CoreModelTests mỗi lần CI)
#   scripts/ma-su-kien.sh --sync    ghi lại tệp sau khi thêm hay sửa mã
set -uo pipefail
cd "$(dirname "$0")/.."
case "${1:-}" in
  --sync) export TRINHCHIEU_GHI_MA_SU_KIEN=1 ;;
  --check) ;;
  *) echo "Cách dùng: scripts/ma-su-kien.sh --check | --sync" >&2; exit 64 ;;
esac
swift test --package-path Packages/TrinhChieuCore --filter EventJournalTests/generatedDocMatches
