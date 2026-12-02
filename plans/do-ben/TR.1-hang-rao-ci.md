# TR.1 Hàng rào độ bền trong CI

**Model:** Opus 5.5 · **Nguồn:** `plans/do-ben/README.md` mục 3 và mục 5 (lời Phuoc 2026-12-01: "chạy mượt, chống treo, crash") · **Phụ thuộc:** không · **Ước lượng:** 2 ngày · **Chạy:** Linux (một bước nhỏ trên CI macOS) · **Chia PR:** một PR. Không đụng tệp nguy hiểm, không thêm thư viện.

Mục tiêu: máy bắt lỗi độ bền thay người. Sau task này, một PR làm lõi sập với một chuỗi lệnh bất kỳ, có tranh chấp luồng, hoặc thêm `try!` vào đường trình chiếu thì CI đỏ.

## 1. Bộ thử lệnh ngẫu nhiên (`ShowFuzzTests`)

Đặt ở `Packages/TrinhChieuCore/Tests/CoreModelTests/ShowFuzzTests.swift`, dùng `ControllerHarness` và `SampleLibrary` sẵn có trong `TestSupport.swift`, bộ giải cảnh **thật** (`SceneResolver`), không dùng `FakeResolver`.

- **Bộ sinh số có hạt giống** tự viết (SplitMix64, khoảng 10 dòng), không dùng `SystemRandomNumberGenerator`: cùng hạt giống thì cùng chuỗi lệnh trên mọi máy.
- **Bộ sinh lệnh** `ShowCommand.random(using:library:)` (trong target test): phải sinh được **mọi** case của `ShowCommand`. Dùng `switch` vét cạn trên một giá trị mẫu để trình biên dịch báo lỗi khi ai đó thêm case mà quên bộ sinh (quy tắc 3 ở mục 5 của kế hoạch). Tham số trộn ba loại: hợp lệ (ID có trong `SampleLibrary`), không tồn tại (UUID ngẫu nhiên), và biên (chỉ số trang âm, rất lớn, `Double` là `nan`, vô cực, âm; chuỗi rỗng; mảng rỗng và mảng 1.000 phần tử).
- Xen giữa các lệnh: `clock.advance(by:)` ngẫu nhiên từ 0 đến 5 giây, `controller.tick()`, và đổi nội dung thư viện (xoá một bài đang chiếu, xoá media đang ghim) rồi gửi `contentDidChange`.
- **Bất biến kiểm sau mỗi lệnh** (hàm `assertInvariants(state:)`):
  1. Không sập (bản thân việc chạy hết là kiểm).
  2. Mọi `ShowCommand` được sinh ra mã hoá JSON rồi giải mã lại bằng chính nó. (`ShowState` không `Codable`; khứ hồi trạng thái được thêm ở TR.2 qua `ShowSnapshot`.)
  3. `state.live != nil` thì `layers[.slide]` trỏ đúng `slideID` của `live`; `live == nil` thì lớp trang chiếu trống.
  4. Mọi số thực trong trạng thái và trong `RenderScene` vừa xuất bản đều hữu hạn; mọi khung hình có rộng và cao không âm.
  5. `RenderScene` mã hoá JSON được; số lớp không quá giới hạn của TB.3 (16).
  6. Khi `isFrozen`: cảnh gửi ra đầu ra không đổi so với trước lệnh (trừ lệnh tắt Đóng băng).
  7. Khi `isRehearsal`: không có lần xuất bản nào tới đầu ra.
  8. Lệnh trả `.ignored` thì trạng thái trước và sau bằng nhau (trừ các trường thời gian nếu có; liệt kê rõ trong test).
  9. Lớp Âm thanh: `audioQueue.count <= 50`; `offset >= 0`.
  Bất biến nào hiện đang sai với mã trên `main`: sửa mã trong PR này nếu là lỗi rõ ràng và nhỏ; nếu là chỗ đặc tả chưa định, ghi vào `plans/feedback-queue.md` và tắt riêng bất biến đó kèm chú thích có ngày.
- **Cỡ chạy:** mỗi lần đẩy chạy 20 hạt giống cố định, mỗi hạt 5.000 lệnh (mục tiêu dưới 20 giây trên CI). Biến môi trường `TRINHCHIEU_FUZZ_SEEDS` và `TRINHCHIEU_FUZZ_STEPS` để chạy dài; thêm workflow `fuzz-dem.yml` chạy theo lịch hằng đêm với 200 hạt giống ngẫu nhiên, mỗi hạt 5.000 lệnh (tổng 1 triệu lệnh), in hạt giống ra log.
- **Khi thất bại** in: hạt giống, số thứ tự lệnh, và 20 lệnh cuối dạng JSON, đủ để dán vào một test tái hiện. Thêm hàm `replay(seed:steps:)` để chạy lại đúng một hạt giống.
- Bộ thử tương tự, nhỏ hơn, cho hai thứ đọc dữ liệu ngoài: giải mã tài liệu (`DocumentCodingTests`: cắt cụt, đảo byte, 0 byte trên các tệp mẫu trong `Fixtures`, kỳ vọng ném lỗi chứ không sập) và `caption-replay` với dòng JSONL hỏng. Đây là bản lõi của quy tắc 0 (cô lập lỗi); bộ tệp media hỏng thuộc TR.6.

## 2. Thread Sanitizer

- `scripts/check.sh` thêm chế độ `--tsan`: `swift test --package-path Packages/TrinhChieuCore --sanitize=thread --skip PerformanceTests` (TSan làm chậm 5 đến 15 lần nên bỏ test đo thời gian; bộ thử lệnh chạy 2 hạt giống).
- `core.yml` thêm job `tsan` chạy song song với job `core` (cache `.build` riêng, khoá có hậu tố `-tsan`). Job phải xanh mới merge.
- `macos.yml`: thêm một bước `swift test --package-path Packages/TrinhChieuMedia --sanitize=thread` sau bước kiểm đầy đủ. Nếu một test media không chạy được dưới TSan vì Metal hoặc AVFoundation báo nhầm: thêm tệp `scripts/tsan-suppressions.txt` với từng dòng có lý do, không tắt cả bước.
- Lỗi TSan tìm thấy trong mã hiện có: sửa trong PR này. Nếu một lỗi cần hơn nửa ngày: ghi vào `docs/so-cach-ly-test.md` theo đúng quy ước sổ (có ngày hết hạn) và báo coordinator; không bỏ qua im lặng.

## 3. Cấm mã tự sập trong đường trình chiếu

- `scripts/lint-do-ben.sh`, gọi từ `scripts/check.sh --quick`: quét `Packages/*/Sources` và `App/` (không quét `Tests`), báo lỗi khi gặp `try!`, `fatalError(`, `preconditionFailure(`, `precondition(`, `assert` không tính, ép mở `!` sau lời gọi hàm hoặc chỉ số (`)!`, `]!`), `as!`, `unowned`.
- **Ngoại lệ có kiểm soát:** dòng mang chú thích `// do-ben: cho phép, <lý do>` ngay cuối dòng hoặc dòng trên. Tám chỗ `fatalError("init(coder:) không dùng")` hiện có: đổi thành `init?(coder:)` trả `nil` ở chỗ làm được; chỗ `NSView`, `CALayer` bắt buộc `required init` thì giữ và gắn chú thích ngoại lệ.
- Kịch bản in tệp, dòng và cách sửa gợi ý; có test tự kiểm nhỏ (một thư mục mẫu vi phạm và một thư mục sạch trong `scripts/tests/`).
- Thêm vào mẫu PR (`.github/pull_request_template.md`) một mục **"Độ bền"** với bốn ô: cô lập lỗi; không chặn luồng chính; có test tệp hỏng hoặc thiếu (nếu task đọc tệp, nguồn ngoài); thiết bị cắm lại chạy tiếp (nếu task đụng thiết bị). Ghi "không áp dụng" khi đúng là vậy.

## 4. Tiêu chí nghiệm thu

1. `scripts/check.sh --quick` chạy cả bộ thử lệnh và kịch bản cấm; thời gian tăng không quá 40 giây trên CI.
2. Cố ý thêm `try!` vào `ShowController.swift`: CI đỏ ở bước cấm. Cố ý bỏ một `guard` chỉ số trong `ShowController`: bộ thử lệnh đỏ và in được hạt giống (ghi hai lần thử này vào mô tả PR, không commit).
3. Thêm một case giả vào `ShowCommand` trên máy: target test không biên dịch cho tới khi bộ sinh lệnh được bổ sung.
4. Job `tsan` xanh; workflow hằng đêm chạy được bằng `workflow_dispatch`.
5. Độ phủ `Sources/CoreModel/Show` không giảm dưới ngưỡng 90 hiện có.
6. `plans/CHECKLIST.md` đánh dấu TR.1; `.changes/tr1-hang-rao-do-ben.md` (`patch`).

## 5. Không làm trong task này

Sổ trạng thái và khôi phục (TR.2), giám sát treo lúc chạy (TR.4), bộ tệp media hỏng và rút cắm thiết bị (TR.6), Address Sanitizer (xét sau khi TSan ổn định, vì thời gian CI).
