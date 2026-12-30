# App/Live: chế độ Trực tiếp

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `live` (thao tác), `media` (khung Media, ảnh thu nhỏ), `audio` (lớp Âm thanh).

## Việc

Màn điều khiển khi chiếu: lưới trang, phím, chương trình buổi nhóm, thư viện thu gọn, Kinh Thánh, khung Media và dải lớp, lớp Âm thanh, Đồng hồ, Bảng bấm nhanh, Thao tác nhanh, Khoá khi đang nhóm, Bảng Sân khấu Zoom, ô Zoom.

## Kiểu chính

`SlideGrid`, `SlideStage`, `LiveKeyMonitor`, `ServicePlanPanel`, `MediaPanel`, `LayerBar`, `AudioLayerPlayer`, `StageBoard`, `QuickBoardStrip`, `ZoomLiveView`, `TimersPanel`

## Tệp nguy hiểm

`LiveKeyMonitor.swift` (phím khi chiếu), `AudioLayerPlayer.swift` (tiếng ra hội trường).

## Test

`App/TrinhChieuTests/LiveControlTests.swift`, `App/TrinhChieuTests/MediaPanelTests.swift`, `App/TrinhChieuTests/ServicePlanTests.swift`, `App/TrinhChieuTests/AudioLayerPlayerTests.swift`, `App/TrinhChieuTests/StageCommandsTests.swift`, `App/TrinhChieuTests/TimersPanelTests.swift`, `App/TrinhChieuTests/QuickBoardUITests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AttachedLookCommands.swift` | `AttachedLookSubject`, `AttachedLookUndo`, `AppEnvironment` (mở rộng), `AttachedLookText`: Cảnh đi kèm (T1.31 PR 2): gắn, đổi, gỡ Cảnh cho media, bài hát, bộ trình chiếu; đọc mã kéo hai chiều (nút Cảnh, thẻ media, dòng bài, thẻ trang), dòng báo, `⌘Z`, "Chiếu lần này, giữ Cảnh đang có", nút Cảnh sẽ được trả về. Luật khi chiếu ở lõi `CoreModel/Show/AttachedLook.swift`. |
| `AttachedLookViews.swift` | `AttachedLookBadge`, `LibraryRowLookMark`, `AttachedLookMenu`, `LookMenuIcon`, `LookDragPreview`, `HintedDropDelegate`, `HintedDrop`: Giao diện Cảnh đi kèm (T1.31, dấu A Phuoc chọn): dấu trên thẻ media và cuối dòng Thư viện, trình đơn "Cảnh đi kèm", chỗ nhận thả có viền đứt và nhãn việc sắp xảy ra. |
| `AudioLayerPlayer.swift` | `AudioLayerPlayer`, `Deck`: Bộ phát lớp Âm thanh (T1.18 PR 2): nhận ``AudioLayerState`` từ `ShowController` và phát bằng `AVPlayer`. |
| `AudioOffsetEditor.swift` | `AudioOffsetEditRequest`, `AppEnvironment` (mở rộng), `AudioOffsetText`, `AudioOffsetEditor`, `AudioOffsetChip`: Bảng "Lệch tiếng" của một clip: thanh kéo −500 đến +500 ms (bước 10), nút ±10 ms (⌥[ ⌥]) và ±1 khung, ô gõ số, "Về 0". |
| `AutoRunControl.swift` | `AppEnvironment` (mở rộng), `AutoRunText`, `AutoRunButton`, `AutoRunPanel`, `AutoRunCommands`: Câu trạng thái của khối Tự chạy, tách riêng để test. |
| `BandSettingsPopovers.swift` | `StageBlocksButton`, `StageBlocksPanel`, `LEDOutputSettingsButton`, `LEDOutputPanel`: Nút ⚙ ở dải màn hình (2026-12-20): ô Màn hình nhắc mở bảng bật tắt, cỡ 7 khối thông tin (cùng dữ liệu Cài đặt › Màn nhắc); khung Đầu ra chính mở bảng "Màn LED" (Live, đen khi Live tắt, vạch phần khuất, ảnh thử, mở Cài đặt › Đầu ra). |
| `BrowseOrigin.swift` | `BrowseOrigin`, `AppEnvironment` (mở rộng), `BrowseOriginChip`: nguồn của khung trang đang mở (Chương trình hay Thư viện, Kinh Thánh, Media) và màu nối sáng: viền khung, nhãn thanh tên bài, dòng nguồn, ngăn kéo dưới (Phuoc 2026-12-20, mục 5 `design/ui-fix-0926.html`). |
| `CameraSetupSheet.swift` | `CameraSetupSheet`: Hộp Thêm camera và Thiết lập camera (TV.1 PR 3, mẫu `design/input-sources.html` trạng thái `cam-setup`): danh sách thiết bị bên trái, hình xem trước sống 5 khung mỗi giây ở giữa (chỉ khi hộp mở), tên, TM.12: nhóm "Camera trên máy con" (mẫu `camera-add-node`), xem trước qua máy con, định dạng khoá 1280 × 720 · 30. |
| `CaptureSourceViews.swift` | `InputSourcesSection`, `NoteRow`, `CaptureSourceCard`, `Badge`, `AddSourceCard`, `CaptureSourceSheet`: Bộ lọc "Nguồn vào" của khung Media (TZ.4 PR 2b, mẫu `design/input-sources.html`): thẻ Nguồn Zoom, thẻ từng Nguồn bắt hình, ô Thêm nguồn TM.12: thẻ camera máy con (dòng tên máy con, "Máy con mất liên lạc · giữ khung cuối"), nút "Đặt làm chính" khi rê chuột lên mọi thẻ camera, dòng báo máy con mất liên lạc (mẫu `camera-node-lost`, `camera-switch`). Ngăn riêng "Nguồn vào" ở khung Media (2026-12-20, Phuoc chọn phương án B ở mẫu `design/input-sources-compact.html`, khoá `InputSourcesSection.tabOpenKey`): lưới chung Zoom, camera, bắt hình; ô Thêm `AddTileBox`; chữ ngân sách `InputSourcesText`. |
| `CenterDrawer.swift` | `LiveCenterDrawer`, `LiveCenterPane`, `View` (mở rộng): Ngăn kéo của vùng giữa chế độ Trực tiếp (Phuoc 2026-12-20): thanh mảnh ở đáy vùng giữa, hai ngăn "Trang chiếu & Media" và "Bảng Zoom" (`⌥S`). |
| `ClearFade.swift` | `AppEnvironment` (mở rộng): Mờ dần khi xoá lớp (TD.3 PR 2): phím xoá từng lớp và nút xoá ở dải lớp mờ dần theo Cài đặt |
| `ClipTransport.swift` | `TransportLayer`, `TransportPending`, `TransportInfo`, `AppEnvironment` (mở rộng), `GeneratorBox`, `ClipFrameThumbnailer`: Lớp mà thanh tua clip (trên đáy khung LED) điều khiển (T1.24). |
| `ClipTransportStrip.swift` | `ClipTransportStrip`, `LEDTransportOverlay`, `StripClock`, `StripButton`, `ScrubBar`, `FramePeek`: Thanh tua clip nổi mờ trên đáy khung Đầu ra chính, nút chọn lớp tua, `LEDTransportOverlay` (T1.24; ở đáy ô Lớp 20/12 → 29/12) |
| `CompactLibrary.swift` | `LibraryTab`, `LibraryRow`, `CompactLibrary`, `LibraryRows`, `LibraryRowView`, `LibraryTabs`, ...: Thư viện thu gọn ở cột trái dưới (mẫu `design/live.html`, `.lib-body`): tab, ô tìm không dấu, danh sách. Nút gập `LibraryFoldButton`, thanh `LibraryFoldBar` khi gập (`⌥⌘B`, 2026-12-20); dải `MediaFoldRail` mở lại khung Media đang ẩn. |
| `ContentShelfCommands.swift` | `AppEnvironment` (mở rộng): Thao tác trên dòng của kệ Nội dung (T1.26 mục 4.3): đổi loại, Giữ lâu dài, Chuyển thành Bài hát, Nhân bản cho tuần này, Đổi tên, Dọn nội dung cũ. |
| `ContentShelfSheets.swift` | `LibraryRenaming`, `LibraryRenameSheet`, `ContentCleanupSheet`: Dòng đang được "Đổi tên…". |
| `CountdownStylePanel.swift` | `CountdownStylePanel`, `PreviewImage`, `AnchorGlyph`, `SegmentRow`: Bảng "Kiểu đếm ngược" (TB.5 PR 2, mẫu `design/countdown-led.html` cột phải): chọn kiểu cho một khe Đồng hồ, sửa chữ, vị trí, chuyển động, khi hết giờ. |
| `EndActionViews.swift` | `EndActionText`, `EndActionMenuItems`, `EndActionBadge`, `CuePickerSheet`, `LayerEndActionMenu`: Khi phát hết (T1.19 PR 3, mẫu `design/end-action.html` Phuoc duyệt 2026-12-17): biểu tượng, câu chữ, trình đơn bốn chế độ cho thẻ video và đổi ý tại chỗ ở hàng lớp, ô chọn media "Phát tiếp…". |
| `EverythingResults.swift` | `EverythingResults`, `EverythingGroup` (mở rộng), `EverythingHeader`, `EverythingHighlight`, `EverythingRowBackground`, `EverythingMediaRow`, ...: Kết quả Tìm mọi thứ (`⌘F`, T1.25 mục 5 điểm 8, mẫu `design/live-glance.html` trạng thái `search`): thay lưới thẻ của khung Media khi ô tìm có chữ. |
| `EverythingSearchCommands.swift` | `EverythingOutcome`, `AppEnvironment` (mở rộng): Bấm một dòng của Tìm mọi thứ thì ra sao. |
| `GeneratedBackgroundEditor.swift` | `GeneratedBackgroundEditRequest`, `GeneratedBackgroundPalettes`, `AppEnvironment` (mở rộng), `GeneratedBackgroundEditor`, `GeneratedSwatch`, `NewGeneratedBackgroundTile`: Hộp sửa Nền chuyển động (N7.3, mẫu `design/generated-backgrounds.html` trạng thái `edit`, `live`, `builtin`, `warn`). |
| `ItemActionCommands.swift` | `ItemActionsRequest`, `AppEnvironment` (mở rộng), `ItemActionText`: Yêu cầu mở bảng "Hành động của mục" (TD.9 PR 2). |
| `ItemActionsSheet.swift` | `ItemActionsSheet`: Bảng "Hành động của mục" (TD.9 PR 2, mẫu `design/service-flow.html?state=item-actions`, Phuoc duyệt như mẫu 2026-12-15): phần "Khi vào mục" có sẵn dòng Cảnh ba đầu ra, Nền, Nhạc (Tự phát, Lặp) rồi các |
| `LayerBar.swift` | `LayerBar`, `LayerItem`, `LayerBarSummary`, `LayerRow`, `ProgressStripe`, `MediaDropModifier`, ...: Ô "Lớp đang lên màn" của dải màn hình (T1.20, thay dải lớp nằm ngang và khối Luồng tín hiệu); ô 260, sáu dòng giãn đều theo chiều cao ô, lớp trống mờ, sóng dòng đang chạy, nút xoá 48 × 28 đỏ khi rê (`ClearButtonStyle`), bấm dòng chọn lớp tua (2026-12-29) |
| `LayerMorphSetting.swift` | `AppEnvironment` (mở rộng): Morph lớp trên LED (Phuoc chọn A 2026-12-28): nhịp lưu theo máy (Cài đặt › Trực tiếp), kéo trong Chỉnh vị trí thì lớp bám tay (``ShowSettings/placementDragging``). |
| `LedCountdownCommands.swift` | `AppEnvironment` (mở rộng): Đếm ngược trên LED (TB.5 PR 2): đưa khối của một khe Đồng hồ lên LED, gỡ xuống, sửa Kiểu đếm ngược. |
| `LiveClock.swift` | `LiveClockBlock`, `ClockRow`, `LiveClock`: Định dạng giờ cho khối đồng hồ. |
| `LiveCommands.swift` | `AppEnvironment` (mở rộng): Thao tác của chế độ Trực tiếp. |
| `LiveKeyMonitor.swift` | `LiveKey`, `LiveKeyMap`, `LiveKeyMonitor`, `KeyMonitorView`: Nghe phím cho cả cửa sổ chính khi đang ở chế độ Trực tiếp. |
| `LivePlacementCommands.swift` | `LivePlacementEditor`, `AppEnvironment` (mở rộng): Chế độ Chỉnh vị trí (TB.8, mẫu `design/layer-placement.html`, `⌃⌘K`): trạng thái, kéo dở (chỉ vào lõi, thả chuột mới ghi `AppSettings.livePlacements`), Hoàn tác, Đặt lại theo Cảnh, Lưu vào Cảnh; nhường mũi tên, Esc, Z của bộ nghe phím Trực tiếp khi đang chỉnh. |
| `LivePlacementOverlay.swift` | `LivePlacementPreset`, `PlacedLayer` (mở rộng), `LivePlacementOverlay`, `LivePlacementButton`, `LivePlacementToolbar`: hộp kéo thả 8 tay nắm và vạch dóng trên khung xem trước LED (chỉ màn điều khiển), nút ở đầu khung LED, hàng điều khiển (Zoom/Phụ đề, Đặt sẵn, ô X Y R C %, Cho tràn, cảnh báo). |
| `LiveRevealCommands.swift` | `LiveRevealRequest`, `AppEnvironment` (mở rộng), `MediaRoleTab` (mở rộng): "Về đang chiếu" (Phuoc 2026-12-20, `⌃⌘L`): lưới về nguồn đang chiếu, Chương trình chọn mục đang chiếu, khung Media mở đúng ngăn thẻ media đang lên; `isAwayFromLive` cho nút sáng cam (nút `RevealLiveButton` ở `SlideStage.swift`). |
| `LiveTextMotionMenu.swift` | `LiveTextMotionMenu`, `TextMotion.Kind`/`Pace` (mở rộng `title`): Ô "Hiệu ứng chữ" ghi đè cả buổi cạnh "Mẫu chữ khi chiếu" (TE.1): Theo mẫu, Tắt, một kiểu + Nhịp; lưu `AppSettings.liveTextMotion`, áp qua `AppEnvironment.setLiveTextMotion`. |
| `LiveTextStyleMenu.swift` | `LiveTextStyleMenu`: Ô "Mẫu chữ khi chiếu" trên đầu khung xem trước Đầu ra chính (mẫu `design/theme-edit.html` trạng thái `live*`, Phuoc duyệt 2026-12-20): chọn một Mẫu chữ áp cho ô lời chính của mọi trang đang chiếu, để |
| `LockCommands.swift` | `LockFeedback`, `AppEnvironment` (mở rộng): Phản hồi của Khoá khi đang nhóm trên màn điều khiển (TD.2 PR 2, mẫu `design/service-flow.html` phần "Khoá"): lần gần nhất một thao tác bị chặn (nút khoá rung, một dòng giải thích) và các chương trình |
| `LockStrip.swift` | `LockStrip`, `LockHintLine`, `LockReminderLine`: Dải dưới thanh công cụ của Khoá khi đang nhóm (TD.2 PR 2, mẫu `design/service-flow.html` phần "Khoá"): - dòng giải thích khi một thao tác bị chặn, hiện ``LockFeedback/hintDuration`` giây rồi tự ẩn |
| `LookStrip.swift` | `LookStrip`, `LookTile`, `LookThumbnailView`, `LookDeletion`, `RestoreBuiltInLooksMenu`: Ô Cảnh ở dải màn hình (T1.20, sắp lại 20/12): lưới tự thêm cột (ô tối thiểu 130), ô ngang cao 40: hình 50 × 28 vẽ từ các vùng của cảnh (``LookThumbnail``) tô màu theo loại vùng, tên tới hai dòng, số phím góc trên phải. Chuột phải xoá cảnh (kể cả cảnh dựng sẵn trừ Toàn màn); menu Chọn cảnh khôi phục cảnh dựng sẵn đã xoá. |
| `LyricFollowCoordinator.swift` | `LyricFollowCoordinator`, `LyricFollowBadge`: dò theo lời hát chế độ Gợi ý (TA.7 PR 2): nghe lời từ Phiên dịch hoặc Chỉ nghe, viền "Đang hát tới đây" 3 giây trên thẻ trang, không tự sang trang; lựa chọn từng bài và mặc định chung lưu theo máy; đèn ở đầu khung trang |
| `MacroCommands.swift` | `MacroManagerRequest`, `AppEnvironment` (mở rộng): Yêu cầu mở hộp Quản lý Thao tác nhanh (TD.4 PR 2b). |
| `MacroManagerSheet.swift` | `MacroManagerSheet`, `MacroListRow`: Hộp Quản lý Thao tác nhanh (TD.4 PR 2b, mẫu `design/service-flow.html?state=macros`, Phuoc duyệt như mẫu 2026-12-15): danh sách bên trái, tên và các bước bên phải (dời lên xuống, xoá), "Thêm bước" dùn |
| `MediaCommands.swift` | `AppEnvironment` (mở rộng): Thao tác của khung Media và dải lớp (T1.17). |
| `MediaCueEditor.swift` | `MediaCueEditRequest`, `MediaCueText`, `AppEnvironment` (mở rộng), `MediaCueEditor`, `MediaCueRow`, `MediaCueDetail`: Bảng "Mốc của clip" (N3b.2, mẫu `design/clip-seek.html` trạng thái `m-panel`, `m-empty`, `m-broken`). |
| `MediaDeleteCommands.swift` | `AppEnvironment` (mở rộng), `MediaDeleteText`: Xoá media khỏi thư viện từ khung Media (2026-12-20): kiểm xoá được, chuyển vào thùng rác media, `⌘Z`, lời hộp xác nhận. |
| `MediaLibraryImport.swift` | `MediaFiles`, `AppEnvironment` (mở rộng), `ProbeOnce`: Tệp media khi nhập vào thư viện (khung Media: kéo thả, nút Nhập…). |
| `MediaPanel.swift` | `MediaPanel`, `RoleTabs`, `RoleDropModifier`, `LayerGlyph`, `PlaylistColumn`, `PlaylistRowView`, ...: Khung Media cạnh khung Trang chiếu ở chế độ Trực tiếp (T1.17, sắp lại theo ngăn ở T1.23, mẫu `design/media-roles.html`). |
| `MediaPanelModel.swift` | `MediaTarget`, `MediaRoleTab`, `MediaPanelRules`, `LivePaneSizes`, `SearchFold`, `MediaListSelection`, ...: Lớp hình mà khung Media đưa media lên (Nền, Clip, Lớp phủ). |
| `MediaPlaylistCommands.swift` | `AppEnvironment` (mở rộng), `MediaPlaylistPrompt`: Hộp hỏi tên danh sách phát. |
| `MediaRemainingFeed.swift` | `AppEnvironment` (mở rộng): Thẻ chữ động `{{video}}`, `{{audio}}` (TD.5 PR 2): mỗi giây báo cho bộ dựng số giây còn lại của video đang lên (Clip, rồi Nền, rồi Lớp phủ) và của bản nhạc ở lớp Âm thanh, tính từ mốc phát đã có trong |
| `MediaRoleCommands.swift` | `AppEnvironment` (mở rộng): Ngăn media của khung Media (T1.23): đọc ngăn đang có hiệu lực, chuyển ngăn có Hoàn tác, ghi ngăn Lớp phủ cho ảnh trong suốt vừa đọc xong. |
| `MediaThumbnailCommands.swift` | `AppEnvironment` (mở rộng), `MediaThumbnailMarks`: Các mốc gợi ý trong menu "Ảnh đại diện": phần tư, giữa, ba phần tư video. |
| `MediaThumbnails.swift` | `MediaThumbnails`, `OnceGate`: Ảnh thu nhỏ của thẻ media trong khung Media (T1.17), cạnh dài 320 px. |
| `MediaTrashPane.swift` | `MediaTrashPane`, `MediaTrashCard`, `MediaTrashText`, `Notification` (mở rộng), `MediaDeletedToast`: Ngăn Thùng rác ở khung Media (Phuoc chọn A 2026-12-29, mẫu `design/media-trash.html` phương án A1). |
| `MonitorBand.swift` | `LiveMonitorBand`, `BandFoldAction`, `BandFoldKey`, `EnvironmentValues` (mở rộng), `BandFoldButton`, `FoldedBar`, ...: Dải màn hình trên cùng của chế độ Trực tiếp (T1.20 phương án B, thay cột phải). Ô Đèn `lighting` sau Phiên dịch và thẻ "Đèn" chỉ khi mảng Đèn bật (TL.5 PR 4). Phương án B 2026-12-20: đệm 12 đều, ô Zoom 420 (khung 292 trái, cột Lên màn 96, dòng trạng thái phòng, hàng Bố cục + Tiếng), LED cao hết ô vì dải tua xuống ô Lớp. |
| `PTZViews.swift` | `PTZPresetRows`, `PTZPresetRow`, `PTZPresetTile`, `PTZControlSheet`: Hàng vị trí nhớ của các camera PTZ dưới lưới Nguồn vào (TV.4, mẫu `design/ptz.html` phương án (a), Phuoc chọn 24/12): mỗi camera một hàng, tối đa 6 ô hình thu nhỏ và tên, còn lại trong "Thêm…" |
| `PageTimingStrip.swift` | `AppEnvironment` (mở rộng), `PageTimingStripState`, `PageTimingStrip`, `UpcomingPageBar`: Dải nhỏ cuối thanh trên lưới: "Theo nhịp" / "Tự chuyển theo nhịp" kèm vạch tiến tới trang kế / "Đã dừng nhịp… Theo lại nhịp". |
| `PaneDivider.swift` | `PaneDivider`: Vạch co giãn giữa hai khung (T1.17 mục 3b): vùng bấm 9 điểm, con trỏ mũi tên, đang kéo thì vạch cam và có số đo nhỏ. |
| `PlanCommands.swift` | `PlanEditing`, `AppEnvironment` (mở rộng), `ServicePlanItem` (mở rộng): Chương trình buổi nhóm đang mở ở cột trái: bản soạn có hoàn tác, mục đang chọn, giờ bắt đầu thật của từng mục. |
| `PlanPanel.swift` | `ServicePlanPanel`, `PlanProgressBar`, `TextPrompt`, `PlanHeader`, `LockTag`, `PlanList`, ...: Chương trình buổi nhóm ở cột trái trên (mẫu `design/live.html`, `.plan-head` và `#plan`). |
| `PlanSchedule.swift` | `PlanSchedule`, `Punctuality`, `PlanDefaults`, `PlanProgress`, `ServicePlanItem` (mở rộng): Giờ dự kiến của chương trình buổi nhóm: giờ bắt đầu của từng mục tính dồn từ `plannedStart` theo thời lượng dự kiến của các mục trước (mục chưa đặt thời lượng tính là 0). |
| `PlanTemplateCommands.swift` | `AppEnvironment` (mở rộng), `PlanTemplate` (mở rộng): Chương trình mẫu (TD.1 PR 2, mẫu `design/service-flow.html` phần "Chương trình mẫu"): tạo chương trình từ mẫu, "Lưu thành mẫu…", đổi tên, xoá vào thùng rác (hoàn tác bằng `⌘Z`). |
| `PlanTrashCommands.swift` | `PlanUndo`, `AppEnvironment` (mở rộng), `PlanTrashText`: Xoá chương trình buổi nhóm vào thùng rác (Phuoc 2026-12-20): `trashPlan`, `⌘Z` lấy lại (`undoPlanDelete`), chữ menu và hộp xác nhận; mục menu ở `PlanPanel.swift` (`deleteButtons`). |
| `PlannedStartStrip.swift` | `PlannedStartStrip`, `PlannedStartCountdown`: Dải báo "Đã tới giờ nhóm" (TD.6 PR 2, mẫu `design/live.html` trạng thái "Vòng: đã tới giờ nhóm"): cảnh báo vàng nhẹ, không chuông (Phuoc duyệt 2026-12-02). |
| `PreServiceLoopCommands.swift` | `PreServiceLoopDraft`, `AppEnvironment` (mở rộng): Bản nháp của hộp thoại "Tạo Vòng trước giờ nhóm" (TD.6 PR 2): media chọn sẵn khi mở. |
| `PreServiceLoopSheet.swift` | `PreServiceLoopSheet`: Hộp thoại "Tạo Vòng trước giờ nhóm" (TD.6 PR 2, mẫu `design/live.html` trạng thái "Vòng: hộp thoại tạo", Phuoc duyệt 2026-12-02): tên, thứ tự media (kéo để đổi, số giây riêng từng ảnh, chữ cam đất khi |
| `PresentationTrashCommands.swift` | `AppEnvironment` (mở rộng): Xoá bài hát, bộ trình chiếu khỏi thư viện (T1.15 PR 2 mục 2): menu chuột phải ở thư viện, `⌘Z` ngay sau đó lấy lại. |
| `PreviewTrialCommands.swift` | `PreviewTrialSubject`, `PreviewTrial`, `AppEnvironment` (mở rộng), `TrialImage`, `PreviewTrialPopover`: Ô Xem thử (T1.28, phương án A mẫu `design/live-leftovers.html` mục 1): `⌥` bấm thẻ media, thẻ Cảnh hay `⌥↩` trong khung Media mở ô nổi cạnh thẻ, hình dựng ngoài màn 840 × 472 hạn 2 giây, LED không đổi; nút Lên Nền, Lên Lớp phủ, Phát Clip, Lên LED. |
| `QuickBoardCommands.swift` | `AppEnvironment` (mở rộng), `QuickBoardEdit`: Phần thuần của việc sửa Bảng bấm nhanh (test được không cần thư viện). |
| `QuickBoardStrip.swift` | `QuickBoardStrip`, `EmptyQuickSlot`, `QuickBoardAddMenu`, `QuickSlotCard`, `QuickPinButton`: Dải Bảng bấm nhanh dưới đầu khung Media (TD.7 |
| `SaveTemplateSheet.swift` | `SaveTemplateSheet`: "Lưu thành mẫu…" (TD.1 PR 2, mẫu `design/service-flow.html`, `.tpl-dialog`): tên mẫu, công tắc "Giữ cả bài hát và Kinh Thánh" (mặc định tắt) và bản tóm tắt các phần sẽ lưu, chỗ trống in nghiêng mờ. |
| `ScripturePanel.swift` | `ScripturePanel`, `VerseAnchor`, `VerseList`: Tab Kinh Thánh của thư viện thu gọn: ô địa chỉ câu (phân tích khi gõ), chọn bản dịch, danh sách câu của chương. |
| `ScriptureSuggestionStrip.swift` | `ScriptureSuggestionStrip`, `SuggestionCardView`, `VerticalLine`: Dải "Gợi ý câu" ở đầu tab Kinh Thánh (TA.1, phương án A Phuoc duyệt 2026-12-10 |
| `SlideActionText.swift` | `SlideActionText`: Hành động theo trang đọc bằng lời (TD.4 PR 2): một câu tiếng Việt cho mỗi hành động, dùng ở dấu trên thẻ trang (di chuột lên), ở mục "Hành động" của trình soạn và ở Bảng lệnh. |
| `SlideAttachCommands.swift` | `SlideAttachNotice`, `AppEnvironment` (mở rộng), `AttachToSlideMenuItems`, `SlideAttachNoticeBar`: Gắn vào trang từ màn Trực tiếp (T1.29): thả thẻ lên thẻ trang, menu "Gắn vào trang đang chiếu / trang kế", gỡ nền riêng và hành động ở thẻ trang, đường lưu thư viện hay bản nháp, lời báo và `⌘Z`. |
| `SlideCards.swift` | `ThumbnailKey`, `SlideCard`, `SlideCards`, `SlideAction` (mở rộng): Khoá ảnh thu nhỏ của một trang: mã trang, băm nội dung (trang và mẫu đang áp), mã mẫu. |
| `SlideGrid.swift` | `SlideGrid`, `SlideGridController`, `SlideGridScrollView`, `SlideCollectionView`, `SlideGridLayout`, `SlideCardItem`, ...: Lưới Slides kiểu bàn pad (mẫu `design/slide-pads.html`; `motionKey` bật chuyển động khi đổi thứ tự, xem `SlideGridMotion.swift`): `NSCollectionView` với bố cục tự viết `SlideGridLayout` (nút đoạn là supplementary view `SlideSectionMarkerView`), nút trang xám phẳng, thẻ đang chiếu phủ cam thở và nhún. |
| `SlideGridMotion.swift` | `SlideGridMotion`: Chuyển động của lưới trang khi chuỗi trang của cùng một bài đổi thứ tự: sửa thứ tự hát trên dải chip, bật tắt "Chiếu theo thứ tự" (Phuoc 2026-12-30, mẫu `design/song-order-chips.html`). Chụp khung thẻ cũ, trượt 0,32 s theo từng thẻ, thẻ mới hiện dần, thẻ bỏ thu lại (lớp ma); Giảm chuyển động thì đổi ngay. |
| `SlideNumberCommands.swift` | `SlideNumberKey`, `AppEnvironment` (mở rộng), `SlideNumberBadge`: gõ số trang rồi `↩` (ô "Tới trang" nổi giữa lưới) và phím theo đoạn `C V P B I E` (`goToGroup`), câu báo "Bài này không có …" (Phuoc 2026-12-23). |
| `SlideStage.swift` | `SlideStage`, `SourceHeader`, `ArrangementControls`, `GroupChip`, `GridFooter`: Cột giữa của chế độ Trực tiếp: tiêu đề nguồn đang xem, lưới trang chiếu, thanh cỡ thẻ. Dải chip thứ tự hát sửa được (`SongOrderChip`: kéo đổi chỗ mã `trinhchieu:songorder:<vị trí>`, ✕, chuột phải Nhân đôi/Thêm đoạn sau), menu thứ tự (Lưu thành thứ tự mới…, Đổi tên, Xoá, Về thứ tự gốc), công tắc `FollowSongOrderSwitch` ⌃⌘O. |
| `SlideThumbnailCache.swift` | `SlideThumbnailCache`, `RenderedImage`: Ảnh thu nhỏ 320x180 của thẻ trang chiếu, dựng bằng `RenderEngine.renderOffscreen` ở nền. |
| `SongOrderCommands.swift` | `AppEnvironment` (mở rộng): Thứ tự hát sửa ngay ở dải chip đầu lưới Trực tiếp và công tắc "Chiếu theo thứ tự" (Phuoc 2026-12-30, mẫu `design/song-order-chips.html`). `songOrderTarget(for:)` (bài, thứ tự đang dùng, bật/tắt), sửa qua `editPresentationFromLive`, `setFollowsSongOrder` (mục chương trình: `followsArrangement`; Thư viện: mã thứ tự trong nguồn). |
| `SongTranslationCommands.swift` | `AppEnvironment` (mở rộng): Công tắc song ngữ của bài hát (Phuoc 2026-12-20: "1 bài, có công tắc on off song ngữ"). |
| `SourceAdjustSheet.swift` | `SourceAdjustSheet`, `SourceAdjustCopySheet`: Hộp Chỉnh hình một Nguồn vào (N3a.3, mẫu `design/input-sources.html` trạng thái `adjust`, `adjust-pick`, `adjust-compare`, `adjust-copy`): ô xem lớn bên trái (Lấy trắng, giữ So với gốc, Xoay 180°), nhóm Tách nền TV.7 (Không tách, Tách người, Khoá màu: Lấy màu, ba thanh, Xem mặt nạ, nền ca rô), nă |
| `StageBoard.swift` | `StageBoard`, `StageBoardCanvas`, `StageTileMenu`, `StageBoardRail`, `StageBoardRow`, `StageMotionPanel`, ...: Bảng Sân khấu Zoom (TZ.12 đợt 2, mẫu `design/zoom-stage.html`): mở ở vùng giữa bằng `⌥S`. |
| `StageCommands.swift` | `StageCommands`, `CountdownInput`, `StageInputTitles`, `AppEnvironment` (mở rộng): Menu "Đồng hồ": đếm ngược lớn và thông báo một dòng trên màn hình nhắc. |
| `TimersPanel.swift` | `TimerNames`, `TimersWindowState`, `TimersButton`, `TimersPanel`: Cửa sổ Đồng hồ nổi trên cùng (mở từ nút Đồng hồ trên thanh công cụ): bốn khe, Chạy hoặc Dừng, Đặt lại, LED, Kiểu, đặt nhanh |
| `WebPageViews.swift` | `AddWebPageCard`, `WebPageSheet`, `CaptureSourceCard.webState`: ô "Thêm trang web", hộp Thêm/Thiết lập trang web, dòng trạng thái thẻ trang web (TH.1 PR 3) |
| `ZoomLiveView.swift` | `ZoomLiveView`, `ZoomLiveLayerView`: Hình Zoom "Nhận về" ở ô Zoom: lấy thẳng khung mới nhất của luồng bắt hình đang chạy (dùng chung, không chụp thêm), gắn bề mặt IOSurface của khung vào một lớp Core Animation 15 lần mỗi giây. |
| `ZoomRibbonCommands.swift` | `AppEnvironment` (mở rộng): Dải Zoom dưới màn LED (TB.6 PR 2, `plans/giai-doan-2/TB.6-dai-zoom-duoi-led.md`): bật tắt dải (`⌃⌘U`, nút ở ô Zoom, ⌘K, Bảng bấm nhanh, remote web), sửa kiểu dải. |
| `ZoomRibbonPanel.swift` | `ZoomRibbonButton`, `ZoomRibbonStyleButton`, `ZoomRibbonPanel`: Nút "Dải ⌃⌘U" và bánh răng ở cột Lên màn của ô Zoom (ô thẻ hẹp: hàng nút dưới khung) (chuột phải: ghim Bảng bấm nhanh) và bảng kiểu Dải Zoom (Trôi/Tĩnh, tốc độ, giây mỗi trang, cỡ khung, tràn xuống phần khuất, ẩn người tắt camera, viền người nói), TB.6 PR 2. |
| `ZoomRoomsPopover.swift` | `ZoomRoomButton`, `ZoomRoomsPopover`, `ZoomAccountRow`, `ZoomStatusText`: Lớp nổi Phòng Zoom: phòng đã lưu (Vào, Rời), phòng tạm (dán cả lời mời), trạng thái Cầu nối. |

<!-- /ban-do:tep -->
