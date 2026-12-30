# App/Interpretation: phiên dịch phía ứng dụng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `caption`.

## Việc

Bật tắt phiên dịch, thu micro, khoá API trong Keychain, lớp phụ đề Core Animation trên đầu ra và bản xem trước, bảng Phiên dịch, gợi ý câu Kinh Thánh, ghi bản chép lời.

## Kiểu chính

`InterpretationController`, `MicrophoneCapture`, `CaptionOverlay`, `KeychainSecrets`, `ScriptureSuggestionCoordinator`, `TranscriptLog`

## Tệp nguy hiểm

`KeychainSecrets.swift` (khoá API; không ghi khoá vào log).

## Test

`App/TrinhChieuTests/CaptionOverlayTests.swift`, `App/TrinhChieuTests/InterpretationInputTests.swift`, `App/TrinhChieuTests/KeychainSecretsTests.swift`, `App/TrinhChieuTests/ScriptureSuggestionTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `CaptionDestinations.swift` | `PhoneCaptionToggle`, `PhoneCaptionDetails`, `ZoomCCToggle`, `ZoomCCDetails`: Nút "Điện thoại" ở khối Phiên dịch (TP.7 PR 2, mẫu `design/translation.js`: hàng "Phụ đề lên", nút rộng có số người đang xem): bật tắt trang phụ đề trên điện thoại. |
| `CaptionOverlay.swift` | `CaptionOverlay`: Lớp hiệu ứng phụ đề Hai cột trên cửa sổ đầu ra chính (LED), kiểu ``CaptionStyle/overlay`` (Phuoc chọn phương án A 2026-12-02, mẫu `design/captions-two-way.html`). Máy con dùng lại lớp này (TM.10, `NodeModeController`). |
| `InterpretationBlock.swift` | `InterpretationBlock`, `InterpretationCompactBlock`, `ListenForSuggestionsToggle`, `AudioSendIndicator`, `RecentCaptionLines`: Khối "Phiên dịch" ở cột phải màn Trực tiếp: bản gọn của mẫu `design/translation.js` (TP.1m, TP.4m) cho sự kiện 2026-12-03 (Phuoc: "Nên có các nút bấm để thao tác trực quan"). |
| `InterpretationCommands.swift` | `InterpretationCommands`: Menu "Phiên dịch" |
| `InterpretationController.swift` | `InterpretationDirection`, `InterpretationController`, `OpenedScripture`, `ColumnFilter`: Bật, Tắt phiên dịch AI trực tiếp (bản tối giản cho buổi nhóm thử 2026-12-03): micrô mặc định → Gemini Live → lớp chốt sớm → dịch bằng Claude → khung phụ đề vào lõi qua `updateCaptions`; lớp hiệu ứng chép cho máy con qua `NodeBridge` (TM.10, `clearOverlay`). |
| `InterpretationPanel.swift` | `InterpretationPanel`: Bảng Phiên dịch đầy đủ ghim thành cửa sổ nổi nhỏ (T1.20 mục 3.1): bảng nổi (popover) tự đóng khi bấm ra ngoài, ghim thì bảng thành cửa sổ nổi luôn trên cùng, không lấy tiêu điểm của cửa sổ chính, đóng |
| `KeychainSecrets.swift` | `KeychainSecrets`, `KeychainVault`, `KeychainPendingRead`, `KeychainOnce`, `Duration` (mở rộng): Khoá API của dịch vụ phiên dịch, Zoom, Trợ lý soạn trong Keychain của máy (mục mật khẩu chung, dịch vụ ``service``). |
| `MicrophoneCapture.swift` | `CaptureInput`, `MicrophoneCapture`: Thu tiếng từ thiết bị đã chọn (mặc định: thiết bị vào của hệ thống), lấy một kênh đã chọn, đổi sang PCM 16 kHz một kênh và đẩy ra ``samples`` theo đúng thứ tự. |
| `ScriptureSuggestionCoordinator.swift` | `SuggestionCard`, `SuggestionWorker`, `ScriptureSuggestionCoordinator`, `YieldingVerses`: Gợi ý câu Kinh Thánh khi nghe lời giảng (TA.1), lớp mỏng trên luồng chính cho giao diện. |
| `TranscriptLog.swift` | `TranscriptLog`: Ghi lời gốc và bản dịch của một lần phiên dịch ra tệp văn bản và Bản chép buổi nhóm `.jsonl` (TA.3) (Tài liệu › TrinhChieu › Phiên dịch), để xem lại hay dùng làm bối cảnh cho buổi sau. |
| `ZoomCaptionBridge.swift` | `ZoomCaptionBridge`: Phụ đề gốc của Zoom (TP.6): người dự họp bật nút "CC" của chính Zoom và thấy phụ đề dịch. |

<!-- /ban-do:tep -->
