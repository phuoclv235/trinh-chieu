# App/Outputs: đầu ra và camera ảo

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `output`.

## Việc

Vai nào lên màn nào theo UUID màn, gắn gỡ khi cắm rút, Cảnh đầu ra (bố cục LED) và trình soạn của nó, Cửa sổ phát, camera ảo.

## Kiểu chính

`OutputPlanner`, `OutputRouter`, `OutputLookEditorWindow`, `BroadcastStatus`, `VirtualCameraController`, `VirtualCameraSink`, `CurtainClient`, `CurtainConnection`

## Tệp nguy hiểm

`OutputRouter.swift` (màn rớt, cắm lại).

## Test

`App/TrinhChieuTests/OutputPlannerTests.swift`, `App/TrinhChieuTests/VirtualCameraTests.swift`, `App/TrinhChieuTests/BroadcastWindowTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `BroadcastStatus.swift` | `BroadcastStatus`: Tình trạng cửa sổ phát trên thanh công cụ (đèn "Phát", TZ.1). |
| `ControlDisplayRescue.swift` | `ControlDisplayRescue`, `DisplayReconnector`: Tắt màn khác mà macOS ngắt màn điều khiển hoặc dồn cửa sổ xuống dưới màn đầu ra: nhận ra màn còn cắm, bật lại qua SkyLight (tra hàm lúc chạy), tính chỗ đưa cửa sổ về. |
| `CursorRescue.swift` | `CursorRescue`: Tìm chỗ đưa con trỏ về khi đổi màn làm nó rơi vào một màn đầu ra. |
| `CurtainClient.swift` | `CurtainClient`, `CurtainTap`: Phía Hệ thống của Màn chắn (TR.3 PR 2): mở tiến trình phụ `TrinhChieuCurtain`, nói chuyện qua ổ cắm Unix, cấp vùng nhớ chung hai ngăn cho mỗi đầu ra màn hình và giao khung chụp từ vòng vẽ. |
| `CurtainConnection.swift` | `CurtainConnection`: Ổ cắm từ Hệ thống tới Màn chắn (TR.3 PR 2), chạy trên một hàng đợi nền riêng. |
| `DisplayAwake.swift` | `DisplayAwake`: Giữ máy và màn hình thức khi đang có đầu ra (N4). |
| `LookEffectsPanel.swift` | `LookEffectsPanel`, `LookPercentField`, `LookOpacitySlider`, `LookFilters` (mở rộng): Mục "Bộ lọc" của trình soạn cảnh (TB.3 PR 3): số đang bật, Đặt lại, kiểu đặt sẵn, bo góc, viền, bóng, cắt bốn cạnh, màu, làm mờ (giới hạn 2 vùng), lật ngang; thanh Độ mờ của vùng. |
| `LookLayerViews.swift` | `LookLayerText`, `LookImagePickerSheet`, `LookHexField`: Thêm vùng của trình soạn cảnh (TB.3 PR 3): câu chữ (dòng loại, đếm n / 16, đủ vùng mờ), bảng chọn ảnh mở ở ngăn Lớp phủ, ô mã màu của mảng màu. |
| `MainOutputLive.swift` | `AppEnvironment` (mở rộng): gắn, gỡ màn LED (nút LIVE), kéo góc, ảnh thử. Lời nhắc "Live đang tắt" lúc mở app nay là một dòng trong bảng của nút Kiểm tra (`Status/StatusCheckButton.swift`). |
| `OutputCommands.swift` | `OutputCommands`: Menu "Đầu ra" (mẫu `design/test-patterns.html`): Live của đầu ra chính, Ảnh thử theo đầu ra (Lưới, Dải màu, Viền khung, Toàn trắng, Tắt), Tắt mọi ảnh thử (N6). |
| `OutputLookCommands.swift` | `OutputLookCommands`: Mục menu "Cửa sổ > Cảnh đầu ra…" (⌥⌘L): mở trình soạn cảnh kéo thả của màn LED. |
| `OutputLookEditorWindow.swift` | `OutputLookEditorWindow`, `LookCanvas`, `HatchPattern`, `LookNameField`, `LookPixelField`: Cửa sổ "Cảnh đầu ra" (TB.2 bản tối giản cho sự kiện 2026-12-03, theo mẫu `design/looks.html`): cột trái là danh sách cảnh (tạo mới, nhân bản, đổi tên, xoá), giữa là khung vẽ thu nhỏ của đầu ra chính đ |
| `OutputLooks.swift` | `AppEnvironment` (mở rộng), `OutputTarget` (mở rộng): Cảnh đầu ra của từng đầu ra (TB.1): chọn bố cục, khung vẽ, lưu vào ``AppSettings`` và nạp lại khi mở ứng dụng. Xoá, khôi phục cảnh dựng sẵn (`removeBuiltInLook`, `AppSettings.removedBuiltInLooks`, chỉ ẩn khỏi danh sách, lõi vẫn dựng được). |
| `OutputPlanner.swift` | `DisplayDescriptor`, `OutputPlanner`: Tính đầu ra nào cần gắn vào màn nào từ cài đặt và các màn đang cắm. |
| `OutputRouter.swift` | `OutputRouter`: Gắn đầu ra theo cài đặt và giữ chúng đúng màn: cắm, rút, đổi sắp xếp màn, kéo cửa sổ chính sang màn khác; màn có lại chờ đứng yên 1,5 giây (chập chờn 5, 15 giây) mới gắn (`DisplayLinkGate`, TR.9). |
| `RecordingAudioCapture.swift` | `RecordingAudioCapture`: Bộ thu tiếng **riêng** của bản ghi (TG.1 PR 2): một `AVAudioEngine` thứ hai trên cùng thiết bị và cặp kênh với "Tiếng gửi lên Zoom" (hoặc thiết bị riêng chọn ở Cài đặt › Ghi hình), lấy stereo, đổi san |
| `RecordingController.swift` | `RecordingController`, `RecordingSettings` (mở rộng): Ghi hình một đầu ra kèm tiếng (TG.1 PR 2): chạy ``RecordingMachine``, gắn đầu ra bề mặt `recording` chỉ khi đang ghi, mở bộ ghi ``MovieRecorder`` và bộ thu tiếng riêng ``RecordingAudioCapture``, ghi s |
| `RecordingWiring.swift` | `AppEnvironment` (mở rộng), `RecordingPrompts`: nối bộ ghi với cài đặt, đường tiếng gửi Zoom, mục đang lên; hộp hỏi lại khi dừng ghi, thoát lúc đang ghi. |
| `SharedOutputController.swift` | `SharedOutputController`, `PreviewFrame`, `PreviewImage`, `AppEnvironment` (mở rộng): Chia sẻ hình sang app khác qua Syphon (TX.1 PR 3): mỗi Hình chia sẻ là một đầu ra bề mặt của lõi dựng hình cộng một máy chủ Syphon. |
| `StageBlockEditorViews.swift` | `StageBlockText`, `StageBlockCanvasLayer`, `StageBlockInspector`: Khối màn nhắc ở thẻ Màn hình nhắc của trình soạn Cảnh (TB.7, phương án A mẫu `design/live-leftovers.html` mục 3, Phuoc chọn 2026-12-23): vẽ khối viền xanh nhạt bằng chữ thật của trang đang chiếu, kéo dời, kéo góc đổi cỡ, nhóm "Khối màn nhắc" ở cột phải (thêm, ẩn hiện, X Y Rộng Cao, Cỡ chữ, Xoá), cảnh báo khối thiếu. |
| `SyphonPublisher.swift` | `SyphonPublisher`, `HeldFrame`, `SyphonPublisherError`: Một máy chủ Syphon cho một Hình chia sẻ (TX.1 PR 3): nhận đệm BGRA từ vòng vẽ bề mặt và chép sang IOSurface của Syphon trên hàng đợi lệnh **riêng**, không dùng hàng đợi của màn LED hay của vòng vẽ bề |
| `VirtualCameraController.swift` | `VirtualCameraState`, `VirtualCameraController`, `RequestDelegate`: Cài, gỡ và nối camera ảo với đầu ra bề mặt của lõi dựng hình. |
| `VirtualCameraSink.swift` | `VirtualCameraSink`: Phía ứng dụng của camera ảo (TZ.2): tìm thiết bị "Hệ thống |

<!-- /ban-do:tep -->
