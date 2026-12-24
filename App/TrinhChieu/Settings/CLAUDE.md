# App/Settings: cửa sổ Cài đặt

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `settings`.

## Việc

Cửa sổ Cài đặt có thanh bên đủ mọi mục (nhóm, ô Tìm, chấm cảnh báo, Nhập/Xuất cấu hình), rộng cố định 1240; trang tự xếp 2 cột (`SettingsPage` chia khối theo `SectionHeader`, `.settingsSection()`, `.settingsWide()`; `SettingsColumns`; hàng hẹp `SettingsRowLayout`). Các mục: Đầu ra (vai màn, phần khuất LED, Cảnh đầu ra, Cửa sổ phát, camera ảo), Âm thanh, Thư viện, Trực tiếp, Phiên dịch, Đèn, Từ xa, Claude (Kết nối Claude TY.1: công tắc, thang quyền, khách, cài vào Claude Desktop), Thiết bị (bàn MIDI, OSC, bộ điều khiển; N11.4), Phím tắt (cả "Gán nút" MIDI, OSC); xuất nhập cấu hình.

## Kiểu chính

`SettingsView`, `OutputsSettingsTab`, `BlindZoneSettingsView`, `InterpretationSettingsTab`, `SettingsTransferController`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/AppSettingsTests.swift`, `App/TrinhChieuTests/SettingsSidebarTests.swift` (thanh bên, ô Tìm), `App/TrinhChieuTests/MIDISurfaceSettingsTests.swift` (chữ cần gạt, lệnh grandMA2).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AgentSettingsTab.swift` | `AgentSettingsTab`, `AgentPermissionLadder`, `AudienceBoundary`, `AgentResultPill`, `AgentNotice`: Cài đặt › Claude (TY.1 PR 3 |
| `AudienceSettingsTab.swift` | `AudienceSettingsTab`: Cài đặt › Tương tác (TI.1 PR 3, mẫu `design/audience-control.html`): bật trang hội chúng, chọn người dự thấy gì, mã QR và địa chỉ, số người đang xem, "Chiếu mã QR" lên Lớp phủ của Màn LED. |
| `BackupSettingsTab.swift` | `BackupSettingsTab`: Cài đặt › Sao lưu (TS.4 PR 2, mẫu `design/library-care.html` trạng thái Sao lưu): tự xuất gói mang đi của chương trình sắp tới mỗi tuần, thư mục, số bản giữ, "Sao lưu ngay", dòng trạng thái. |
| `BlindZoneSettingsView.swift` | `BlindZoneSettingsView`, `MetreField`: Cài đặt > Đầu ra > Phần khuất của màn (TB.4, mẫu `design/settings-outputs.html`): chiều cao màn và phần khuất phía dưới, nhập theo mét, cho đầu ra chính và cửa sổ phát. |
| `BroadcastSettings.swift` | `BroadcastSettings`, `ZoomShareHelpSheet`, `BroadcastMeter`: Cài đặt > Đầu ra > Phát cho Zoom và phần mềm họp (TZ.1), theo mẫu `design/settings-outputs.html` (`#bc-title`). |
| `DevicesSettingsTab.swift` | `DevicesSettingsTab`, `ControllerTokenSheet`: Cài đặt › Thiết bị (N11.4, mẫu `design/settings-control-devices.html`): bàn MIDI đang cắm, Cần gạt MIDI, Đèn trên nút, Nhận lệnh OSC, mã Bộ điều khiển hiện một lần. |
| `ExternalDeviceEditor.swift` | `ExternalDeviceEdit`, `ExternalDeviceText`, `ExternalDeviceEditor`: Hộp thêm, sửa thiết bị ngoài (mẫu `design/settings-control-devices.html` trạng thái `add`): tên, loại, địa chỉ, cổng, mật khẩu PJLink, người dùng và mật khẩu grandMA2 (lưu Keychain), Gửi thử, Gỡ. |
| `GeneralSettingsTab.swift` | `GeneralSettingsTab`: Cài đặt › Chung (TQ.1, mẫu `design/ui-language.html` phương án A) |
| `InterpretationSettingsTab.swift` | `InterpretationSettingsTab`, `InputLevelMeter`: Cài đặt > Phiên dịch > Nguồn tiếng (mẫu `design/settings-translation.html`): thiết bị và kênh phiên dịch nghe. |
| `KeyRecorder.swift` | `KeyRecorder`: Ô ghi phím của Cài đặt > Phím tắt (giai đoạn 5, K3): bắt một tổ hợp phím vật lý bằng bộ nghe phím cục bộ. |
| `LightingSettingsTab.swift` | `LightingSettingsTab`, `LightingSettingsText`: Cài đặt › Đèn (TL.5 PR 2, mẫu `design/lighting.html?view=settings`): công tắc "Dùng điều khiển đèn", Đường xuất (dây USB-DMX, "Dùng dây này"), Khi mở và thoát. |
| `MIDISurfaceSettings.swift` | `MIDISurfaceText`, `MIDIFaderList`, `PadFeedbackRows`: Cài đặt › Thiết bị, phần Cần gạt MIDI (gán cần, thước mức và vị trí cần, bắt mềm) và Đèn trên nút (lưới xem thử 8x8) của TL.13 (mẫu `design/grandma2-midi.html`, Phuoc duyệt 2026-12-23). |
| `OtherSettingsTabs.swift` | `AudioSettingsTab`, `LibrarySettingsTab`, `LiveSettingsTab`: Cài đặt > Âm thanh: thiết bị ra cho âm thanh media. |
| `OutputLookQuickEditor.swift` | `OutputLookQuickEditor`, `PixelField`: Sửa nhanh bố cục đang áp cho đầu ra chính (bản tối giản trước trình soạn kéo thả TB.2, cho sự kiện 2026-12-03): bố cục dựng sẵn thì nhân bản |
| `OutputLookSettings.swift` | `OutputLookSettings`, `CanvasSizeField`: Cài đặt > Đầu ra > Cảnh đầu ra (TB.1): chọn bố cục và khung vẽ của đầu ra chính. |
| `OutputWarpEditor.swift` | `OutputWarpEditor`, `WarpGridPrompt`, `WarpCanvas`: Bảng "Kéo góc và mặt nạ" của một màn (N8.3, mẫu `design/settings-outputs.html` trạng thái `warp`, `warp-drag`, `warp-repaired`, `warp-confirm`). |
| `OutputsSettingsTab.swift` | `OutputsSettingsTab`, `RoleChoice`, `ScreenRow`, `MissingScreenRow`, `NumberBadge`, `ScreenArrangement`, ...: Cài đặt > Đầu ra: sơ đồ màn theo vị trí thật, gán vai cho từng màn, hiện số trên từng màn. |
| `RecordingSettingsTab.swift` | `RecordingSettingsTab`: Cài đặt › Ghi hình (TG.1 PR 3, mẫu `design/recording.html` trạng thái "settings"): ghi gì, lưu vào đâu, chất lượng, tiếng. |
| `RemoteSettingsTab.swift` | `RemoteSettingsTab`, `JoinInfoProbe`, `RemotePairSheet`, `ProgressBar`, `QRCodeView`, `QRCodeRenderer`: Cài đặt > Từ xa (giai đoạn 5, X5, mẫu `design/settings-remote.html`): bật tắt, địa chỉ, thiết bị đã ghép (quyền, gỡ), hộp Ghép có mã QR Core Image và đếm ngược. |
| `SettingsTransfer.swift` | `SettingsTransferCommands`, `SettingsTransferController`, `TransferColumnView`: Menu Tệp: "Xuất cấu hình…", "Nhập cấu hình…" (TC.1); `standbyBundle()` là gói không bí mật gửi máy dự phòng, `applyStandby(_:)` áp gói đó sau khi nhận điều khiển, `importKeys(done:)` nhập khoá API ở máy dự phòng (TM.11). |
| `SettingsView.swift` | `SettingsTab`, `SettingsSidebarSection`, `SettingsView`, `SettingsPage`, `SettingsBlock`, `SettingsColumns`, `SettingsGroup`, `SettingsRow`, `SettingsRowLayout`, `SettingsStatusChip`, `SettingsMetrics`, `SettingsDisclosure`: Cửa sổ Cài đặt (`⌘,`, mẫu `design/settings-window.html`, khuôn trang `design/settings-pages.html`): thanh bên đủ mục, dải trạng thái đầu trang, trang 2 cột kiểu xây gạch (tách khối tại mỗi `SectionHeader`), ô chọn rộng `SettingsMetrics.controlWidth`, dòng gập "Nâng cao", hàng tự xuống dòng khi hẹp. |
| `SharedOutputSettingsView.swift` | `SharedOutputSettingsView`, `SharedOutputCard`, `SharedOutputPreview`, `Checkerboard`, `SharedOutputBanner`: Cài đặt › Đầu ra › Chia sẻ hình sang app khác (TX.1 PR 3), theo mẫu `design/settings-sharing.html` phương án A (Phuoc chọn 2026-12-23): công tắc chung, dải báo lỗi và giảm nhịp, mỗi Hình chia sẻ một t |
| `ShortcutAssignment.swift` | `AppEnvironment` (mở rộng), `AssignShortcutMenuItem`: Mục "Gán phím tắt…" (hoặc "Đổi phím tắt (⌃1)…") trong menu chuột phải của Thao tác nhanh, ô Bảng bấm nhanh, ô Cảnh (giai đoạn 5, K3b): mở Cài đặt > Phím tắt, lọc tới đúng dòng và bật sẵn ô ghi phím. |
| `ShortcutsSettingsTab.swift` | `ShortcutsSettingsTab`, `ShortcutMessage`: Cài đặt > Phím tắt (giai đoạn 5, K3; mẫu `design/settings-shortcuts.html`): bảng việc theo nhóm, tìm, ghi phím, báo trùng, trả mặc định từng dòng và cả bảng (hoàn tác) |
| `StageSettingsTab.swift` | `StageSettingsTab`: Cài đặt › Màn hình nhắc: bảng chỉnh nhanh từng khối thông tin (bước A của phương án C, Phuoc chọn 2026-12-11, mẫu `design/stage-settings.html` duyệt 2026-12-15). |
| `ThemeListSection.swift` | `ThemeListSection`: Cài đặt › Thư viện, nhóm "Mẫu trình bày" (mẫu `design/theme-edit.html` trạng thái `manage*`, Phuoc duyệt 2026-12-20): danh sách mẫu kèm số bài đang dùng, nhãn Mặc định và Dựng sẵn |
| `VirtualCameraSettings.swift` | `VirtualCameraRow`, `VirtualCameraApprovalSteps`: Dòng "Camera ảo" trong Cài đặt > Đầu ra > Phát cho Zoom (TZ.2), theo mẫu `design/settings-outputs.html`. |
| `ZoomSettingsTab.swift` | `ZoomSettingsTab`: Cài đặt › Zoom (Phuoc chọn A 2026-12-21, mẫu `design/settings-pages.html`): gom mọi cài đặt Zoom về một trang |

<!-- /ban-do:tep -->
