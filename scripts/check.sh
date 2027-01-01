#!/usr/bin/env bash
# Kiểm cục bộ cho TrinhChieu.
#   scripts/check.sh --quick   mọi máy: định dạng, build và test gói TrinhChieuCore
#   scripts/check.sh --full    chỉ macOS: --quick + gói TrinhChieuMedia + Syphon + XcodeGen + xcodebuild build test cho App
#   scripts/check.sh --tsan    mọi máy: test TrinhChieuCore dưới Thread Sanitizer (TR.1), bỏ test đo thời gian
set -uo pipefail

cd "$(dirname "$0")/.."

mode="${1:-}"
if [[ "$mode" != "--quick" && "$mode" != "--full" && "$mode" != "--tsan" ]]; then
  echo "Cách dùng: scripts/check.sh --quick | --full | --tsan" >&2
  exit 64
fi

if [[ "$mode" == "--full" && "$(uname -s)" != "Darwin" ]]; then
  echo "--full chỉ chạy được trên macOS (cần Xcode). Trên máy này hãy dùng --quick; CI macOS sẽ chạy --full khi PR không còn nháp." >&2
  exit 2
fi

results=()
failed=0
SKIP=77

step() {
  local name="$1"
  shift
  echo
  echo "=== $name ==="
  local code=0
  "$@" || code=$?
  if [ "$code" -eq 0 ]; then
    results+=("ĐẠT   $name")
  elif [ "$code" -eq "$SKIP" ]; then
    # Bước tự bỏ qua (thiếu công cụ trên máy này) phải hiện là bỏ qua, không được tính là đạt.
    results+=("BỎ QUA $name")
  else
    results+=("LỖI   $name")
    failed=1
  fi
}

lint_swift() {
  find Packages App -name '*.swift' -not -path '*/.build/*' -print0 | xargs -0 swift format lint --strict
}

# TSan làm chậm 5 đến 15 lần: chỉ chạy test (không đo thời gian), bộ thử ngẫu nhiên chạy ít vòng hơn
# (TRINHCHIEU_FUZZ_LIMIT, CorpusBudget.rounds). Chạy tuần tự: dưới TSan runtime Swift lấy khoá ở mọi lần tra metadata
# generic, nên chạy song song các test chỉ xếp hàng chờ khoá (container 4 nhân 30/12: tuần tự 763 giây, song song
# 1.392 giây; docs/nhat-ky-loi-ci.md CI-71).
if [[ "$mode" == "--tsan" ]]; then
  step "Test TrinhChieuCore dưới Thread Sanitizer" env TRINHCHIEU_FUZZ_LIMIT=2 TRINHCHIEU_TIME_FACTOR=10 \
    swift test --package-path Packages/TrinhChieuCore --sanitize=thread --skip PerformanceTests --no-parallel
  echo
  echo "=== Tóm tắt ($mode) ==="
  printf '%s\n' "${results[@]}"
  exit "$failed"
fi

step "Định dạng (swift format lint)" lint_swift
# TR.1: cấm try!, fatalError, ép mở `!` trong mã chạy thật; kèm test tự kiểm của chính kịch bản.
step "Cấm mã tự sập (lint-do-ben)" scripts/lint-do-ben.sh
step "Test tự kiểm lint-do-ben" scripts/tests/lint-do-ben-test.sh
step "Mọi nút có màu rê (kiem-nut-re)" scripts/kiem-nut-re.py
# Bản đồ mã (docs/ban-do-ma.md mục 5): mỗi tệp mã có dòng trong CLAUDE.md của module, đường dẫn và kiểu chính còn đúng.
step "Bản đồ mã khớp với mã" scripts/ban-do.py --check
step "Test tự kiểm ban-do" scripts/tests/ban-do-test.sh
step "Test tự kiểm don-tep-dung" scripts/tests/don-tep-dung-test.sh
# Bảng chuỗi giao diện tiếng Anh (TQ.1): bản en không rỗng, đúng chỗ điền.
# TQ.1: --strict chặn câu tiếng Việt mới chưa có bản Anh (ngoại lệ: scripts/ngon-ngu-giu-tieng-viet.txt, // giữ tiếng Việt).
step "Bảng chuỗi giao diện" scripts/ngon-ngu.py --check --strict
# TZ.16: mã Cầu nối (Extensions/ZoomBridge/Kit) đổi thì phải ghi lại phiên bản gói mà Hệ thống đòi.
step "Phiên bản gói Cầu nối Zoom" scripts/zoom-kit-version.sh --check
step "Build TrinhChieuCore" swift build --package-path Packages/TrinhChieuCore
# Test đo hiệu năng (tên suite có "PerformanceTests") đo thời gian thật, nên chạy riêng, tuần tự, sau các test
# khác: chạy chung thì các test nặng tranh CPU và luồng chính của nhau, số đo lệch và test hẹn giờ trễ.
# Công cụ phát lại phụ đề chạy được với tệp mẫu (TP.3a): khung ra stdout, thống kê ra stderr.
replay_sample() {
  swift run --package-path Packages/TrinhChieuCore caption-replay --targets vi,en \
    Packages/TrinhChieuCore/Tests/LiveCaptionTests/Fixtures/phien-mau.jsonl >/dev/null
}
step "Phát lại phụ đề mẫu (caption-replay)" replay_sample
# TP.3b: bản nháp kiểu Gemini qua bộ chốt sớm; in trễ chốt cụm và số địa chỉ bị lỡ vào log.
replay_stabilize() {
  swift run --package-path Packages/TrinhChieuCore caption-replay --targets vi,en --stats \
    Packages/TrinhChieuCore/Tests/LiveCaptionTests/Fixtures/phien-nhap-gemini.jsonl >/dev/null
}
step "Phát lại bản nháp qua bộ chốt sớm (caption-replay --stats)" replay_stabilize
# TP.8: phát lại kèm trang chiếu (dữ liệu dựng); in tỉ lệ nói tự do, ký tự bối cảnh và chi phí ước tính vào log.
replay_slides() {
  local fixtures=Packages/TrinhChieuCore/Tests/LiveCaptionTests/Fixtures
  swift run --package-path Packages/TrinhChieuCore caption-replay --targets vi,en \
    --plan "$fixtures/trang-mau.json" --slide-times "$fixtures/trang-mau-moc.txt" "$fixtures/phien-mau.jsonl" >/dev/null
}
step "Phát lại phụ đề kèm trang chiếu (caption-replay --plan)" replay_slides
# TR.1: tệp JSONL hỏng (dòng cắt cụt, sai kiểu, rác) không được làm sập công cụ. Thoát bình thường đều đạt
# (0, hoặc 64 khi báo dòng hỏng); mã từ 128 trở lên (sập vì tín hiệu: 134, 139...) là lỗi.
replay_broken() {
  swift run --package-path Packages/TrinhChieuCore caption-replay --targets vi,en \
    Packages/TrinhChieuCore/Tests/LiveCaptionTests/Fixtures/phien-hong.jsonl >/dev/null 2>&1
  local status=$?
  if [[ $status -ge 128 ]]; then
    echo "caption-replay thoát mã $status với tệp hỏng (sập?)" >&2
    return 1
  fi
}
step "Phát lại phụ đề tệp hỏng (caption-replay)" replay_broken
# TA.1: các câu của phiên mẫu qua bộ gợi ý câu Kinh Thánh (không có bản dịch: chỉ lớp địa chỉ nói rõ); số đúng, sót,
# thừa in vào log. Thiếu gợi ý "Giăng 3:16" của tệp mẫu là lỗi.
replay_suggest() {
  local fixtures=Packages/TrinhChieuCore/Tests/LiveCaptionTests/Fixtures
  local out
  out=$(mktemp)
  swift run --package-path Packages/TrinhChieuCore caption-replay --targets vi,en --suggest "$out" \
    --suggest-expect "$fixtures/goi-y-vi.jsonl" "$fixtures/phien-mau.jsonl" >/dev/null || return 1
  if ! grep -q '"canonical":"Giăng 3:16"' "$out"; then
    echo "caption-replay --suggest thiếu gợi ý Giăng 3:16" >&2
    cat "$out" >&2
    rm -f "$out"
    return 1
  fi
  rm -f "$out"
}
step "Gợi ý câu Kinh Thánh trên phiên mẫu (caption-replay --suggest)" replay_suggest
# TA.2: trợ lý soạn trên mọi tệp mẫu: lời bài hát và chương trình phải ra đúng tệp mong đợi (--expect in dòng khác
# đầu tiên). Tệp thiếu, 0 byte, nhị phân phải thoát mã 2 (báo lỗi), không sập.
compose_sample() {
  local fixtures=Packages/TrinhChieuCore/Tests/ComposeAssistantTests/Fixtures
  swift build --package-path Packages/TrinhChieuCore --product compose-draft >/dev/null || return 1
  local bin
  bin="$(swift build --package-path Packages/TrinhChieuCore --show-bin-path)/compose-draft"
  local file failed_sample=0
  for file in "$fixtures"/loi/*.txt; do
    "$bin" lyrics "$file" --expect "${file%.txt}.mong-doi" >/dev/null || failed_sample=1
  done
  for file in "$fixtures"/chuong-trinh/*.txt; do
    "$bin" plan "$file" --songs "$fixtures/chuong-trinh/danh-muc.json" --bounds "$fixtures/chuong-trinh/gioi-han.json" \
      --today 2026-12-10 --expect "${file%.txt}.mong-doi" >/dev/null || failed_sample=1
  done
  # TA.2 PR 4: lớp "Sắp song ngữ bằng AI" với trả lời API ghi sẵn (không gọi mạng): trả lời tốt và trả lời lặp từ.
  for file in "$fixtures"/ai/tra-loi-*.json; do
    "$bin" lyrics "$fixtures/ai/bai-mau-vi.txt" --english "$fixtures/ai/bai-mau-en.txt" --ai-fixture "$file" \
      --expect "${file%.json}.mong-doi" >/dev/null || failed_sample=1
  done
  local scratch status
  scratch=$(mktemp -d)
  : >"$scratch/rong.txt"
  printf '\x00\x01\x02\xff\xfe\x00\x00\x10' >"$scratch/nhi-phan.txt"
  for file in "$scratch/rong.txt" "$scratch/nhi-phan.txt" "$scratch/khong-co.txt"; do
    "$bin" lyrics "$file" >/dev/null 2>&1
    status=$?
    if [[ $status -ne 2 ]]; then
      echo "compose-draft với $(basename "$file") thoát mã $status (mong đợi 2)" >&2
      failed_sample=1
    fi
  done
  rm -rf "$scratch"
  return "$failed_sample"
}
step "Trợ lý soạn trên tệp mẫu (compose-draft --expect)" compose_sample
# TP.7: luồng SSE một người xem trang điện thoại nhận từ tệp mẫu phải khớp ảnh chụp văn bản. Thiếu ảnh chụp thì
# in luồng ra log (giữa hai dòng SNAPSHOT) để chép vào Fixtures.
replay_sse() {
  local expected=Packages/TrinhChieuCore/Tests/CaptionWebTests/Fixtures/sse-vi.txt
  local actual
  actual=$(swift run --package-path Packages/TrinhChieuCore caption-replay --targets vi,en --sse vi \
    Packages/TrinhChieuCore/Tests/LiveCaptionTests/Fixtures/phien-mau.jsonl 2>/dev/null) || return 1
  if [[ ! -f "$expected" ]]; then
    echo "SNAPSHOT sse-vi BẮT ĐẦU"
    printf '%s\n' "$actual"
    echo "SNAPSHOT sse-vi KẾT THÚC"
    return 1
  fi
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$expected")")
}
step "Luồng SSE trang phụ đề (caption-replay --sse)" replay_sse
# Giai đoạn 5 X2: kịch bản lệnh remote web qua bảng đường phải ra đúng tệp mẫu (ghép, quyền, chống bấm đúp, luồng).
replay_remote() {
  local fixtures=Packages/TrinhChieuCore/Tests/ControlWebTests/Fixtures
  local actual
  actual=$(swift run --package-path Packages/TrinhChieuCore remote-replay "$fixtures/kich-ban-mau.jsonl" 2>/dev/null) \
    || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-mau.txt")")
}
step "Kịch bản remote web (remote-replay)" replay_remote
# CI-47: chạy thật app.js của trang remote trong DOM giả (cả vi và en). Cần node; CI cài sẵn, máy thiếu node thì
# bỏ qua kèm cảnh báo (trên CI thiếu node là lỗi).
remote_page_js() {
  if ! command -v node >/dev/null 2>&1; then
    if [ -n "${CI:-}" ]; then echo "Thiếu node trên CI"; return 1; fi
    echo "CẢNH BÁO: máy này chưa có node, bỏ qua bước chạy thật trang remote (brew install node)."
    return "$SKIP"
  fi
  node scripts/kiem-trang-remote.js
}
step "Chạy thật trang remote (node)" remote_page_js

# Máy con (TM.4): một máy chủ và hai máy con trong bộ nhớ, đồng hồ và mạng giả; so với tệp mẫu từng byte.
replay_node() {
  local fixtures=Packages/TrinhChieuCore/Tests/NodeSyncTests/Fixtures
  local actual
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-mau.jsonl" 2>/dev/null) \
    || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-mau.txt")") || return 1
  # TM.8: kênh riêng (màn máy con có Cảnh đầu ra riêng), tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-kenh-rieng.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-kenh-rieng.txt")") || return 1
  # TM.7b: "Đổi đồng khung" (cảnh mang applyAt), tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-doi-dong-khung.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-doi-dong-khung.txt")") || return 1
  # TM.12: camera cắm ở máy con gửi hình về máy chủ, tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-camera-may-con.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-camera-may-con.txt")") || return 1
  # TM.13: nhạc nền trên máy con, tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-nhac-nen.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-nhac-nen.txt")") || return 1
  # TM.15: tiếng chương trình trên máy con, tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay \
    "$fixtures/kich-ban-tieng-chuong-trinh.jsonl" 2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-tieng-chuong-trinh.txt")") || return 1
  # TM.14: máy con đường xa (khứ hồi 40 ms, mất gói, đứt 20 giây), tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-duong-xa.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-duong-xa.txt")") || return 1
  # TM.16: mốc phát chung (độ trễ phát của máy con đường xa, đổi giữa chừng, đứt mạng), tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-moc-phat-chung.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-moc-phat-chung.txt")") || return 1
  # C6 (TM.19): máy con ngừng đọc luồng, hàng tràn thành resync kèm trạng thái ngoài cảnh, tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-tran-hang.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-tran-hang.txt")") || return 1
  # TM.19 (C1): máy lạ giả máy chủ; máy con không gửi mã, không xoá mã, không đổi nhiệm kỳ.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-may-la.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-may-la.txt")") || return 1
  # TM.18: buổi nhóm hai giờ có phòng phụ (đường yếu, đứt, Trang chờ, nhật ký buổi nhóm), tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay \
    "$fixtures/kich-ban-buoi-nhom-phong-phu.jsonl" 2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-buoi-nhom-phong-phu.txt")") \
    || return 1
  # TM.17: hình đường xa (đường 10 Mb/s tụt 3 rồi 1 rồi hồi, nghẽn, đứt), tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-hinh-duong-xa.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-hinh-duong-xa.txt")") || return 1
  # TM.17: khứ hồi đều 300 ms, không mất gói: hình phải lên 1080p và giữ, tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-duong-khu-hoi-cao.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-duong-khu-hoi-cao.txt")") || return 1
  # TM.11: máy dự phòng (đứng, chết, nhận quyền, máy chính cũ mở lại), tệp mẫu riêng.
  actual=$(swift run --package-path Packages/TrinhChieuCore node-replay "$fixtures/kich-ban-du-phong.jsonl" \
    2>/dev/null) || return 1
  diff <(printf '%s\n' "$actual") <(printf '%s\n' "$(cat "$fixtures/kich-ban-du-phong.txt")")
}
step "Kịch bản máy con (node-replay)" replay_node
step "Test TrinhChieuCore" swift test --package-path Packages/TrinhChieuCore --skip PerformanceTests
# CI chạy test hiệu năng ở bước riêng chỉ cảnh báo (TRINHCHIEU_SKIP_PERF=1): máy CI dùng chung, số đo dao động.
if [[ "${TRINHCHIEU_SKIP_PERF:-0}" != "1" ]]; then
  step "Test hiệu năng TrinhChieuCore" swift test --package-path Packages/TrinhChieuCore --filter PerformanceTests \
    --no-parallel
fi

if [[ "$mode" == "--full" ]]; then
  step "Build TrinhChieuMedia" swift build --package-path Packages/TrinhChieuMedia
  # Máy ảo macOS của CI có ít bộ nhớ GPU: chạy song song nhiều test dựng ảnh 4K làm Metal báo hết bộ nhớ
  # (kIOGPUCommandBufferCallbackErrorOutOfMemory) hoặc sập tiến trình. CI đặt TRINHCHIEU_SERIAL_GPU=1 để chạy tuần tự.
  media_flags=()
  if [[ "${TRINHCHIEU_SERIAL_GPU:-0}" == "1" ]]; then media_flags=(--no-parallel); fi
  # Bộ tệp hỏng (TR.6) đo đỉnh bộ nhớ của CẢ tiến trình (`CorpusBudget.Stopwatch`): chạy song song với test khác thì
  # cộng cả bộ nhớ của chúng và vượt trần 200 MB (CI-36). Tách ra bước riêng chạy tuần tự, như test hiệu năng.
  step "Test TrinhChieuMedia" swift test --package-path Packages/TrinhChieuMedia --skip CorruptMedia \
    ${media_flags[@]+"${media_flags[@]}"}
  step "Test media hỏng TrinhChieuMedia (tuần tự)" swift test --package-path Packages/TrinhChieuMedia \
    --filter CorruptMedia --no-parallel
  # Máy chủ Syphon (TX.1, mã chép): lớp bọc tạo, chép một khung, dừng.
  step "Test Syphon" swift test --package-path Packages/Vendor/Syphon
  step "XcodeGen" xcodegen generate --spec App/project.yml --project App
  # DerivedData riêng trong ~/TrinhChieuDo/dd (không dựng vào ~/Library) để scripts/don-tep-dung.sh dọn được.
  derived=$(scripts/don-tep-dung.sh --thu-muc-dung)
  # TQ.1: test App so chữ tiếng Việt; máy CI và máy để tiếng Anh sẽ chạy app bằng tiếng Anh nếu không ép (CI-42).
  step "Build và test App" xcodebuild \
    -project App/TrinhChieu.xcodeproj \
    -scheme TrinhChieu \
    -destination 'platform=macOS,arch=arm64' \
    -testLanguage vi \
    -derivedDataPath "$derived" \
    build test
fi

# Dọn tệp dựng cũ sau lượt --full (DerivedData của bản sao cũ, thư mục dựng một lần); không bao giờ làm đỏ lượt kiểm.
if [[ "$mode" == "--full" ]]; then
  scripts/don-tep-dung.sh --tu-dong || true
fi

echo
echo "=== Tóm tắt ($mode) ==="
printf '%s\n' "${results[@]}"
exit "$failed"
