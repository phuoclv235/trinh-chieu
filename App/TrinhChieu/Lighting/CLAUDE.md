# App/Lighting: mảng Đèn trong ứng dụng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `light`.

## Việc

Nối lõi `Lighting`, `LightingIO` với ứng dụng (TL.5, đặc tả `plans/den/TL.5-noi-den-vao-ung-dung.md`). `LightingModule` (`AppEnvironment.lighting`) giữ công tắc "Dùng điều khiển đèn" (`AppSettings.lighting`, mặc định tắt): bật thì dựng `LightingSession` với thư mục `lighting/` của thư viện và sổ `Journal/lighting.json`, tắt thì huỷ hẳn (không luồng gửi, không mở dây, không đọc ghi tệp). Nhịp 250 ms gọi `session.tick()`, đẩy rớt dây vào `WarningCenter.lightingProblem`. Đổi thư viện: dừng giữ khung, dựng phiên mới chỉ mời chạy lại. Thoát: `await lighting.shutdown()` trước khi ghi thư viện.

Quy tắc an toàn: không bao giờ gửi khung 0 (tắt, đổi dây, đổi thư viện, thoát đều giữ khung cuối); F1 không tắt đèn; lỗi của mảng Đèn không chạm hình, tiếng, phím.

Giao diện: Cài đặt › Đèn ở `Settings/LightingSettingsTab.swift` (PR 2). Ô Đèn ở Trực tiếp, cửa sổ Cảnh đèn, Giàn đèn thêm ở PR 3 đến 5.

## Kiểu chính

`LightingModule`

## Tệp nguy hiểm

Không. Ba lời gọi trong `Environment/AppEnvironment.swift` (tệp nguy hiểm vì thứ tự khởi tạo): `startIfEnabled` sau `openLibrary`, `libraryDidChange` trong mở, đóng thư viện, `shutdown` trước `library?.flush()`.

## Test

`App/TrinhChieuTests/LightingModuleTests.swift`; lõi ở `Packages/TrinhChieuCore/Tests/LightingIOTests/LightingSessionTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `LightingModule.swift` | `LightingModule`, `LightingState` (mở rộng): Nối mảng Đèn với ứng dụng (TL.5 mục 3.2, 4.4): công tắc "Dùng điều khiển đèn" ở Cài đặt › Đèn dựng hoặc huỷ ``LightingSession``. |

<!-- /ban-do:tep -->
