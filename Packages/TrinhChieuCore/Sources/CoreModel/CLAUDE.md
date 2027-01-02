# CoreModel: lõi mô hình và điều khiển trình chiếu

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `show` (lệnh, trạng thái, cảnh), `doc` (định dạng tệp), `diag` (sự cố).

## Việc

Mô hình dữ liệu (`Document/`), lệnh và trạng thái trình chiếu (`Show/`), giải cảnh đầu ra (`SceneResolver`), hợp đồng với lõi dựng hình (`Render/RenderScene.swift`), phép soạn thuần (`Editing/`), Sân khấu Zoom thuần (`Stage/`, `Zoom/`), kiểm tra trước buổi nhóm (`Preflight/`), chẩn đoán thuần (`Diagnostics/`). Swift thuần, chạy được trên Linux.

## Kiểu chính

`ShowController`, `ShowCommand`, `ShowState`, `SceneResolver`, `RenderScene`, `Presentation`, `ServicePlan`, `OutputLook`, `SlideAction`, `ControlAction`, `KeyBindingSet`, `StageLayoutSolver`, `ZoomSubscriptionPlanner`, `IncidentRecord`, `DiagnosticEvent`, `EventCatalog`, `LinkSupervisor`, `HealthBoard`, `LogSink`, `LogModule`

## Tệp nguy hiểm

`Show/ShowCommand.swift`, `Show/ShowState.swift`, `Render/RenderScene.swift`, mọi tệp `Document/` (định dạng tệp: đổi thì phải có migration và giữ `.bak`).

## Test

`Packages/TrinhChieuCore/Tests/CoreModelTests/` (chạy `swift test --package-path Packages/TrinhChieuCore --filter CoreModelTests`).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Control/ControlAction.swift` | `ControlAction`: Một việc gán được vào phím, nút cứng hay remote web (giai đoạn 5, `plans/giai-doan-5/remote-web-va-phim-gan.md` mục 3.1). |
| `Control/ControlBinding.swift` | `ControlTrigger`, `ControlContext`, `ControlBinding`, `KeyBindingSet`, `TriggerSlot`: phím, nút MIDI, địa chỉ OSC gán cho hành động theo ngữ cảnh; bảng phím chỉ lưu phần khác mặc định, giải mã khoan dung. |
| `Control/ExternalDevice.swift` | `ExternalDevice`, `PJLinkCommand`, `MIDIOutMessage`, `DeviceCommand`, `DeviceCommandSink`, `RecordingDeviceCommandSink`: Thiết bị ngoài và Lệnh ra thiết bị (N11, ĐC14): máy chiếu PJLink, OSC cho bàn trộn, bàn đèn, MIDI, grandMA2 qua Telnet (TL.13); nơi nhận `DeviceCommandSink` (không đổi `ShowState`, không vào Sổ trạng thái). |
| `Control/GrandMA2Command.swift` | `GrandMA2Command`: Lệnh grandMA2 (TL.13): Go, GoBack, Off, Goto Cue theo Executor trang.số, fader phần trăm, Macro, dòng gõ tay; kiểm hợp lệ, JSON khoá `type`. |
| `Control/KeyBindingCatalog.swift` | `KeyBindingRow`, `KeyBindingGroup`, `KeyBindingCatalog`: Danh mục các việc gán được phím, theo nhóm của mẫu `design/settings-shortcuts.html` (giai đoạn 5, K3). |
| `Control/KeyBindingConflicts.swift` | `KeyBindingIssue`, `ReservedChords`, `KeyBindingConflicts`: Kiểm một phím trước khi gán hay gỡ. |
| `Control/KeyBindingDefaults.swift` | `KeyBindingDefaults`, `KeyBindingResolver`: phím mặc định chép đúng `LiveKeyMap` của App; tìm hành động theo phím (Bảng Sân khấu, luật khi gõ chữ). |
| `Control/KeyBindingEditor.swift` | `KeyBindingEditor`: Phần không giao diện của tab Phím tắt (giai đoạn 5, K3): gán, đổi, gỡ, trả mặc định một phím, kèm báo trùng theo `KeyBindingConflicts`. |
| `Control/KeyChord.swift` | `KeyModifiers`, `KeyChord`, `KeyCode`: Một tổ hợp phím: mã phím vật lý (Carbon `kVK_*`) cộng phím bổ trợ. |
| `Control/LightingSink.swift` | `LightSceneRef`, `LightSceneDirectory`, `LightingSinkResult`, `LightingSink`, `RecordingLightingSink`, `LightSceneUsage`: Đường duy nhất trình chiếu nói với mảng Đèn (TL.8, kiến trúc mục 9 quy tắc 2): chạy và nhả cảnh, hỏi cảnh đang sáng. |
| `Control/LiveReveal.swift` | `LiveReveal`: "Về đang chiếu" (Phuoc 2026-12-20, `⌃⌘L`): chọn thẻ media khung Media mở tới (Clip, Nền, Lớp phủ; bấm lặp trong 4 giây sang lớp kế). |
| `Control/MIDIFaderBinding.swift` | `MIDIFaderBinding`: Một cần gạt (CC) trên bàn MIDI gán cho một mức (TL.13 mục 5): cần tổng của mảng Đèn hay fader một executor của grandMA2; danh sách đọc khoan dung, một CC một việc. |
| `Control/MIDITrigger.swift` | `MIDITrigger`: Nút MIDI (N11): nốt, CC hay đổi chương trình gán cho một hành động; kênh, thiết bị để trống là nhận mọi; khớp lần nhấn, báo chồng. |
| `Control/OSCMessage.swift` | `OSCArgument`, `OSCMessage`: thông điệp OSC (địa chỉ, tham số `i f s T F N`), dùng chung cho lệnh vào, ra. |
| `Control/ShowEvent.swift` | `ShowEvent`, `ShowEventDeriver`: Sự kiện phát ra (N11, ĐC14): so hai trạng thái liền nhau thành tin đổi trang, mục, lớp, Cảnh, đóng băng, khoá, đồng hồ; không mang chữ trang. |
| `Control/SlideNumberEntry.swift` | `SlideNumberEntry`: Ô gõ số trang ở màn Trực tiếp (Phuoc 2026-12-23 "Cho bấm số rồi enter mới nhảy"): gõ số chỉ hiện ô "Tới trang", `↩` mới đưa trang lên màn, `Esc` bỏ, `⌫` xoá số cuối. |
| `Control/VISCACommand.swift` | `VISCATransport`, `VISCAFraming`, `VISCAProfile`, `VISCACommand`, `PTZPreset`, `LossyPTZPreset`: Lệnh camera PTZ (TV.4 mục 4). |
| `Diagnostics/ActivityMarker.swift` | `ActivityMarker`, `CommandObserving`, `CommandBreadcrumbs`: Dấu việc đang chạy trên luồng chính (TR.4 mục 1.2): việc nặng tự đặt một nhãn ("mở thư viện", "lưu bài hát") |
| `Diagnostics/DeviceIncidentTracker.swift` | `DeviceIncidentTracker`: Theo dõi thiết bị rớt và cắm lại để ghi nhật ký sự cố (TR.6, phần ghi vào nhật ký của TR.4). |
| `Diagnostics/DiagnosticEvent.swift` | `EventSeverity`, `EventCode`, `DiagnosticEvent`: Mã sự kiện `<module>-<số>`, mức, và một sự kiện của Sổ sự kiện (TR.9 mục 3.2): không có chữ tự do, chỉ mã, vai thiết bị và vài con số; đọc khoan dung. |
| `Diagnostics/DiagnosticRedactor.swift` | `DiagnosticRedactor`, `DiagnosticAllowlist`: Bộ quét che dữ liệu nhạy cảm của gói chẩn đoán (TR.9 mục 2.3), chạy lại trên mọi tệp chữ trước khi ghi ZIP. |
| `Diagnostics/DiagnosticSummary.swift` | `DiagnosticBundleRange`, `DiagnosticSummary`: `TOM-TAT.md` của gói chẩn đoán (TR.9 mục 2.3): tệp đầu tiên, đọc được ngay, người nhận không cần mở JSON. |
| `Diagnostics/DisplayLinkGate.swift` | `DisplayLinkGate`: Cổng gắn lại màn đầu ra theo luật giữ kết nối chung (TR.9 PR 5, ``LinkSupervisor``). |
| `Diagnostics/EventCatalog.swift` | `EventDefinition`, `EventCode` (mở rộng), `EventCatalog`: Bảng mã sự kiện (TR.9 mục 3.2): nguồn duy nhất của nghĩa từng mã. |
| `Diagnostics/EventJournal.swift` | `EventJournalMerger`, `EventTimeline`, `EventJournalCodec`, `EventJournalFiles`: Phần thuần của Sổ sự kiện (TR.9 mục 3.2): gộp sự kiện lặp, giữ dòng thời gian gần đây, trần mỗi lần chạy. |
| `Diagnostics/HealthBoard.swift` | `HealthBoard`, `String` (mở rộng): Phần thuần của Bảng Tình trạng (TR.9 mục 2, mẫu `design/diagnostics.html` mục 1): từ sổ sự kiện và số đo sức khoẻ dựng các hàng thiết bị có dải nhịp 10 phút, kết luận đầu bảng, các ô sức khoẻ máy và d |
| `Diagnostics/HealthSample.swift` | `ThermalLevel`, `HealthSample`, `HealthSampleCodec`, `HealthWatch`: Một số đo của bộ đo sức khoẻ (TR.9 mục 3.4), mỗi 10 giây, một dòng của `suc-khoe.jsonl`. |
| `Diagnostics/IncidentNotice.swift` | `IncidentNotice`: Lời báo nhẹ ở màn điều khiển về sự cố (TR.4 mục 3), dựng từ bản ghi nhật ký. |
| `Diagnostics/IncidentRecord.swift` | `IncidentKind`, `DeviceRole`, `IncidentRecord`, `IncidentSummary`: Một dòng của nhật ký sự cố; `DeviceRole` gồm mười vai (TR.9) kèm module và mã sự kiện rớt, có lại, chập chờn. |
| `Diagnostics/IncidentThrottle.swift` | `IncidentThrottle`: Giới hạn tần suất của nhật ký sự cố (TR.4 mục 2): nhật ký không được tự trở thành nguồn gây khựng. |
| `Diagnostics/LinkObserver.swift` | `LinkObserver`: Bộ nghe chập chờn (TR.9 PR 5, bước 1): chạy ``LinkSupervisor`` ở chế độ chỉ quan sát cho những thiết bị mà phần gắn lại vẫn do mã cũ làm (màn đầu ra ở `OutputRouter`, loa ở `DeviceWatcher`). |
| `Diagnostics/LinkPresenceBook.swift` | `LinkPresenceBook`: Sổ "vắng từ lúc nào" của các thiết bị chỉ được quan sát (TR.9 PR 6: camera, tiếng vào, bàn MIDI, dây USB-DMX, Cầu nối Zoom). |
| `Diagnostics/LinkSupervisor.swift` | `LinkPolicy`, `LinkHealth`, `LinkAction`, `LinkSupervisor`: Luật giữ kết nối chung của một vai thiết bị (TR.9 mục 4.2): chỉ gắn lại đúng định danh cũ, chờ đứng yên, nhận ra chập chờn (3 lần rớt trong 60 giây) và một cảnh báo cho cả đợt, mỗi lúc một lần gắn có hạn, thử lại 1, 2, 5 giây; hàm thuần của thời gian. |
| `Diagnostics/MemoryTrendDetector.swift` | `MemoryTrendFinding`, `MemoryTrendDetector`: Bộ dò bộ nhớ tăng đều (TR.9 mục 3.4): bắt rò rỉ chậm như vụ 5,3 MB mỗi phút ngày 25/12 trước khi app chậm hay văng. |
| `Diagnostics/StallDetector.swift` | `StallEvent`, `StallLimits`, `StallDetector`, `RenderStallDetector`: Phát hiện luồng chính nghẽn từ các mốc do bộ canh đọc (TR.4 mục 2). |
| `Diagnostics/SurfaceDropWatch.swift` | `SurfaceDropWatch`: Theo dõi một đầu ra bề mặt (ghi hình, camera ảo gửi Zoom, Hình chia sẻ) bỏ nhịp vì bên nhận chậm, để hình đứng không im lặng (dò lỗi 25/12, M19). |
| `Diagnostics/WatchdogSampler.swift` | `WatchdogFinding`, `WatchdogSampler`: Phần thuần của bộ canh luồng chính (TR.4 PR 2): nhận mẫu mốc bận, rảnh do luồng canh đọc mỗi 50 ms, bỏ mẫu khi máy vừa ngủ hoặc chính luồng canh bị dừng (trình gỡ lỗi, máy quá tải), rồi đưa vào ``Stal |
| `Document/DocumentCoding.swift` | `DocumentCoding`, `DocumentError`: Bộ mã hoá JSON dùng chung cho mọi tệp tài liệu của thư viện. |
| `Document/Element.swift` | `ThemeSlotKind`, `ShapeKind`, `TextElement`, `ImageElement`, `VideoElement`, `ShapeElement`, ...: Một phần tử trên trang chiếu. |
| `Document/EndAction.swift` | `EndAction`: Khi phát hết (T1.19): việc một video làm với lớp của nó khi chạy tới cuối. |
| `Document/GeneratedBackground.swift` | `GeneratedBackground`, `GeneratedBackgroundError`, `GeneratedPalette`: Nền chuyển động (N7, ĐC9): nền do Hệ thống tự vẽ bằng shader, không cần tệp video. |
| `Document/LibraryInfo.swift` | `LibraryInfo`: Thông tin thư viện (`library.json`). |
| `Document/MediaAssetInfo.swift` | `MediaKind`, `MediaOriginKind`, `MediaOrigin`, `MediaAssetInfo`: Thông tin media (`media/<id>.json`). |
| `Document/MediaCue.swift` | `MediaCue`, `MediaCueSchedule`: Mốc trên video (N3b, ĐC10): thời điểm trong clip để gửi lời nhắn lên màn hình nhắc, chạy Thao tác nhanh, sang trang hay mục kế; lịch thuần. |
| `Document/MediaPlaylist.swift` | `PlaylistLayer`, `PlaylistEndBehavior`, `MediaPlaylist`: Danh sách phát của khung Media (T1.21): tên, thứ tự và các media của một ngăn (`defaultLayer`, 2026-12-29). |
| `Document/MediaPlaylistSplit.swift` | `MediaPlaylistSplit`, `PlaylistLayer` (mở rộng): mỗi ngăn (Nền, Clip, Lớp phủ, Âm thanh) danh sách phát riêng (Phuoc 2026-12-29); tách danh sách cũ lẫn loại sang danh sách cùng tên ở ngăn kia, không mất mục, mã tất định; ngăn của một media. |
| `Document/MediaRole.swift` | `MediaRole`, `MediaAssetInfo` (mở rộng): Ngăn media (T1.23): lớp mà một ảnh hoặc video thuộc về trong khung Media. |
| `Document/Migration.swift` | `DocumentKind`, `DocumentMigration`: Loại tài liệu trong thư viện. |
| `Document/OutputLook.swift` | `LookComponent`, `LookFilters`, `LookRegion`, `OutputLook`, `SlideTextLayout`: Cảnh đầu ra: thành phần nào hiện ở đâu, lớn bao nhiêu, trên dưới thế nào trên một đầu ra; "Chữ dàn theo vùng" của vùng trang chiếu (TV.2). |
| `Document/PlanTemplate.swift` | `PlanTemplate`, `ServicePlanItem` (mở rộng): Chương trình mẫu: khung của một buổi nhóm (tiêu đề phần, ghi chú, thời lượng dự kiến, mục cố định) để mỗi tuần tạo chương trình mới trong vài giây (TD.1). |
| `Document/Presentation.swift` | `PresentationKind`, `GroupLabelKind`, `GroupLabel`, `SlideGroup`, `Arrangement`, `SongInfo`, ...: Bộ trình chiếu: một bài hát, một bài giảng. |
| `Document/QuickBoard.swift` | `QuickBoard`, `QuickItem`, `QuickMediaLayer`, `QuickTarget`: Bảng bấm nhanh (TD.7): các ô ghim của thư viện, tệp `quick-board.json` ở gốc thư viện. |
| `Document/ServicePlan.swift` | `PlanHeaderItem`, `PlanItemAudio`, `PlannedStartBehavior`, `PlanPresentationItem`, `PlanScriptureItem`, `PlanMediaItem`, ...: Chương trình buổi nhóm. |
| `Document/Slide.swift` | `BackgroundKind`, `SlideBackground`, `Slide`: Một trang chiếu. |
| `Document/SlideAction.swift` | `AdvanceTarget`, `SlideAction`, `LossyAction`, `Macro`: Một việc trang chiếu làm khi nó lên màn (TD.4). |
| `Document/StageBlockRegion.swift` | `StageBlockRegion`, `LossyStageBlock`: Một khối màn nhắc đặt trong Cảnh đầu ra (TB.7) |
| `Document/TextStyle.swift` | `TextAlignment`, `VerticalAlignment`, `TextTransform`, `TextStroke`, `TextShadow`, `TextBox`, ...: Kiểu chữ đầy đủ, mọi trường bắt buộc. |
| `Document/Theme.swift` | `ThemeSlot`, `ThemeSlots`, `LyricsSettings`, `ReferencePosition`, `VerseNumberStyle`, `ScriptureSettings`, ...: Mẫu trình bày: hình thức áp cho nội dung. |
| `Editing/CanvasEditing.swift` | `GuideAxis`, `GuideSource`, `CanvasGuide`, `ResizeHandle`, `CanvasSnapping`, `Element` (mở rộng), ...: Hướng của một đường gióng: dọc (theo trục x) hoặc ngang (theo trục y). |
| `Editing/DocumentEditor.swift` | `DocumentEditor`: Soạn một tài liệu với hoàn tác và làm lại theo ảnh chụp giá trị. |
| `Editing/DraftPolicy.swift` | `LiveEditMode`, `DraftRoute`, `DraftPolicy`, `ShowState` (mở rộng): Quy tắc chung cho trình soạn bài và trình soạn Cảnh đầu ra: khi nào thay đổi vào bản nháp. |
| `Editing/EditGuard.swift` | `GuardedEdit`, `EditVerdict`, `ShowState` (mở rộng), `LockReminder`: Một thao tác sửa mà Khoá khi đang nhóm có thể chặn (TD.2). |
| `Editing/EditorLayout.swift` | `EditorMode`, `EditorLayout`: Hai chế độ Lời, Thiết kế của cửa sổ Soạn thảo (T1.32): chế độ mặc định theo loại bộ, khung mở sẵn, bề rộng cột lời, cột Trang, số cột lưới trang. |
| `Editing/EditorSessions.swift` | `EditorSessions`: Quy tắc "một bộ trình chiếu chỉ có một phiên soạn" (T1.14): chế độ Soạn thảo của cửa sổ chính và các Cửa sổ Soạn thảo. |
| `Editing/ImageSlides.swift` | `ImageSlideSource`, `Slide` (mở rộng), `Presentation` (mở rộng): Một ảnh sẽ thành một trang chiếu (TN.1): media đã nhập và tên trang. |
| `Editing/ItemActionsEditing.swift` | `ItemActionsEditing`: Sửa hành động của mục chương trình (TD.9 PR 2, mẫu `design/service-flow.html?state=item-actions`). |
| `Editing/LookEditing.swift` | `LookAlignment`, `LookIssue`, `LookEditing`, `UnitRect` (mở rộng), `OutputLook` (mở rộng): Phép tính của trình soạn Cảnh đầu ra (đặc tả TB.2a): hút, đổi cỡ, kiểm tra bố cục. |
| `Editing/OnAir.swift` | `ShowState` (mở rộng) |
| `Editing/PlanDeletion.swift` | `PlanDeletionBlock`, `ShowState` (mở rộng): chương trình buổi nhóm có xoá được lúc này không: chặn khi đang khoá chương trình đang chạy hoặc một mục của nó đang lên màn (2026-12-20). |
| `Editing/PlanReorder.swift` | `PlanReorder`: Kéo một dòng Chương trình để đổi thứ tự (Phuoc 2026-12-23: "Cho phép kéo thay đổi trình tự trong khung chương trình"). |
| `Editing/PreServiceLoop.swift` | `PreServiceLoop`: Vòng trước giờ nhóm (TD.6): dựng một bộ trình chiếu thường từ danh sách ảnh, video. |
| `Editing/PresentationDiff.swift` | `PresentationComparison`, `ConflictChoices`, `PresentationDiff`: So và gộp hai bản của một bộ trình chiếu (TS.2 mục 4.1). |
| `Editing/PresentationEdits.swift` | `SlideLocation`, `Presentation` (mở rộng), `Arrangement` (mở rộng): Vị trí của một trang trong bộ trình chiếu: chỉ số đoạn và chỉ số trang trong đoạn. |
| `Editing/SectionAssign.swift` | `Presentation` (mở rộng), `GroupLabel` (mở rộng): Gán nhanh đoạn cho một trang (chuột phải › Đoạn, Phuoc 2026-12-30): trang được chọn mở đầu đoạn mang nhãn mới, các trang sau nó trong cùng đoạn đi theo. |
| `Editing/SlideAttachEditing.swift` | `SlideAttachment`, `SlideAttachEditing`, `LiveEditImpact`: Gắn, gỡ nền riêng và hành động của một trang (T1.29). |
| `Editing/SlideText.swift` | `Slide` (mở rộng), `Element` (mở rộng) |
| `Editing/SongOrderFit.swift` | `SongOrderFit`: chọn dải chip thứ tự hát vừa một hàng (chip thừa gom vào "+N", giữ chip đang chiếu, không vừa thì rỗng) và bề rộng danh sách khung nổi theo tên đoạn dài nhất; hàm thuần cho `SongOrderRow` ở `App/TrinhChieu/Live/SlideStage.swift`. Phuoc 2026-12-30. |
| `Editing/StageBlockEditing.swift` | `LookEditing` (mở rộng): Phép soạn khối màn nhắc của một Cảnh (TB.7, ``OutputLook/stageBlocks``): thêm, xoá, dời, đổi cỡ, ẩn hiện, bộ khối mặc định. |
| `Editing/UndoOrder.swift` | `UndoOrder`: Thứ tự hoàn tác giữa nhiều nơi giữ bước hoàn tác riêng (G3: xoá media, chuyển ngăn, xoá bài hát, sửa chương trình…). |
| `Input/AudioDelayLine.swift` | `AudioDelayLine`: Trễ tiếng (N3a, TV.3b): đường trễ một kênh cho tiếng gửi Zoom và tiếng bản ghi, để tiếng khớp môi với hình camera đến chậm hơn. |
| `Input/BlackFrameWatch.swift` | `BlackFrameWatch`: Canh khung đen của Nguồn bắt hình (TH.1 mục 9): đen liền 3 giây thì báo một lần, gợi ý dùng Nguồn trang web. |
| `Input/CameraFormatPicker.swift` | `CameraFormat`, `CameraFormatPicker`: Chọn định dạng xin camera (TV.1): mặc định 1080p 30, không tự lấy định dạng dưới 24 khung (FX30 qua USB khai cả 4K 15). |
| `Input/CameraMatcher.swift` | `CameraIdentity`, `CameraCandidate`, `CameraMatcher`: Nhận lại đúng camera của một nguồn sau khi rút cắm, đổi cổng hay khởi động lại (TV.1): khớp mã, rồi kiểu máy + tên; `assign` cho cả danh sách, `missing` cho phép kiểm trước buổi nhóm. |
| `Input/CaptureSupervisor.swift` | `CaptureSupervisor`: Vòng đời các luồng bắt hình (TZ.4 PR 2): khi nào bắt đầu, dừng, thử lại. |
| `Input/ChromaKey.swift` | `ChromaKey`, `MatteMode`: Khoá màu (TV.7): tham số phông (màu, độ giống, viền mềm, khử ám), bộ số cho shader theo BT.709 và bản tham chiếu CPU; `MatteMode` chọn khoá màu hay tách người. |
| `Input/ClipAudioActivity.swift` | `ClipAudioActivity`: clip có tiếng đang phát hay không, mốc đổi kế tiếp; có thì tiếng gửi Zoom bỏ Trễ tiếng camera. |
| `Input/CutoutGovernor.swift` | `CutoutLevel`, `CutoutSample`, `CutoutNotice`, `CutoutTuning`, `CutoutGovernor`: Bộ điều tiết tách nền của một camera. |
| `Input/InputSource.swift` | `InputSource`, `Unicode` (mở rộng), `InputSourceList`: Một Nguồn vào của **máy này**: cửa sổ, ứng dụng, màn hình (TZ.4), luồng Zoom, camera (TV.1), trang web (TH.1); danh sách giữ Camera chính và đổi bí danh `camera-main` ra mã thật (`resolved`, `inputRef`). |
| `Input/SourceAdjust.swift` | `SourceAdjust`, `ColorMatrix3x4`: Chỉnh hình một Nguồn vào (N3a = TV.3, ĐC11): sáng, tương phản, bão hoà, cân trắng, xoay 180, Lấy trắng; gộp thành một ma trận màu cho bộ trộn. |
| `Input/VideoOnlyOptions.swift` | `VideoOnlyOptions`: Tuỳ chọn "Chỉ video" của một Nguồn trang web có địa chỉ là video YouTube (TH.2 mục 4) |
| `Input/WebPageDraft.swift` | `WebPageDraft`: Nội dung hộp "Thêm trang web" / "Thiết lập trang web" (TH.1 PR 3, mẫu `design/web-source.html` mục 2): mọi ô đã có giá trị sẵn, chỉ cần dán địa chỉ. |
| `Input/WebPagePark.swift` | `WebPagePark`, `WebPageLifecycle`: Chỗ đỗ cửa sổ trang của Nguồn trang web (TH.1, hướng Phuoc chọn 24/12 "Đỗ trang ngoài màn hình"). |
| `Input/WebPagePolicy.swift` | `WebPageRef`, `WebPagePolicy`: Nguồn trang web (TH.1): cài đặt trang (cỡ khung, thu phóng, CSS riêng, tắt tiếng, Luôn chạy sẵn) và luật địa chỉ (https, http chỉ mạng nội bộ, cấm file/javascript/mật khẩu trong địa chỉ, nhận trang Zoom). |
| `Input/WindowMatcher.swift` | `WindowCandidate`, `WindowMatcher`, `InputDemand`: Nhận lại đúng cửa sổ của một Nguồn bắt hình sau khi ứng dụng kia đóng mở (TZ.4); `InputDemand` tính nguồn cần chạy, ngân sách camera riêng (TV.1), ngân sách trang web riêng (TH.1). |
| `Input/YouTubeLink.swift` | `YouTubeLink`: Một link video YouTube nhận ra được trong ô địa chỉ của Nguồn trang web (TH.2 mục 4). |
| `Input/YouTubePlayback.swift` | `YouTubePlayerError`, `YouTubePlayback`: Máy trạng thái phát của nguồn Chỉ video (TH.2 mục 5), thuần, chạy được trên Linux. |
| `Input/YouTubePlayerPage.swift` | `YouTubePlayerPage`, `YouTubePlayerMessage`, `YouTubePlayerState`, `MessageBudget`: Trang trình phát của Hệ thống cho nguồn Chỉ video (TH.2 mục 3): một trang HTML nhỏ nạp trình phát nhúng chính thức của YouTube (IFrame Player API) đầy khung, không thanh điều khiển. |
| `Library/ContentClassifier.swift` | `ContentClassification`, `ContentClassifier`: Đoán loại cho bộ cũ chưa có trường `category` (T1.26 mục 3.2). |
| `Library/ContentEdits.swift` | `Presentation` (mở rộng): Tạo, nhân bản, đổi loại bộ ở kệ Nội dung (T1.26 mục 3.2). |
| `Library/ContentShelf.swift` | `ContentShelfItem`, `ContentShelfPlan`, `ContentShelfGroupKind`, `ContentShelfEntry`, `ContentShelfGroup`, `ContentShelf`: Xếp kệ Nội dung theo tuần (T1.26 mục 3.2). |
| `Library/LibraryShelf.swift` | `LibraryShelf`, `Presentation` (mở rộng): Kệ của thư viện (T1.26) |
| `Localization/UIText.swift` | `UIText`: Chữ giao diện sinh ở lõi (cảnh báo, phép kiểm trước buổi nhóm, thông báo) theo ngôn ngữ giao diện đã chọn (TQ.1, `plans/giai-doan-8/TQ.1-giao-dien-anh-viet.md` mục 3.2). |
| `Logging/LogModule.swift` | `LogModule`: Mã module trong nhật ký hệ thống và nhật ký sự cố (`docs/ban-do-ma.md` mục 3). |
| `Logging/LogSink.swift` | `LogLevel`, `LogEntry`, `LogSink`, `NullLogSink`, `InMemoryLogSink`: Nơi ghi log của lõi. |
| `Preflight/Preflight.swift` | `PreflightCheck`, `Preflight`, `ResumeOnce`: Kiểm tra trước buổi nhóm (TD.8): chạy các phép kiểm song song, mỗi phép có thời hạn, gộp và sắp kết quả. |
| `Preflight/PreflightChecks.swift` | `MissingContentCheck`, `MediaFileCheck`, `EmptyContentCheck`, `ThemeLookCheck`, `InputSourceCheck`, `PlannedTimeCheck`, ...: Mục trỏ tới bài, media, bản dịch Kinh Thánh không còn (mức Chặn). |
| `Preflight/PreflightContent.swift` | `PreflightContent`, `ServicePlanItem` (mở rộng): Dữ liệu một chương trình cần cho kiểm tra trước buổi nhóm (TD.8), chụp một lần trên luồng chính rồi kiểm ở nền. |
| `Preflight/PreflightExternal.swift` | `PreflightExternalFinding`: Một dòng kết quả do phần khác của Hệ thống kiểm (TM.18: phòng phụ, xét ở `NodeSync`) đưa vào Kiểm tra trước buổi nhóm. |
| `Preflight/PreflightMachine.swift` | `PreflightMachineFacts`, `PreflightFontUse`, `PreflightContent` (mở rộng), `MachineFactsCheck`: Những gì tầng Mac đọc được về máy lúc bấm "Kiểm tra" (TD.8 PR 2). |
| `Preflight/PreflightReport.swift` | `PreflightFinding`, `PreflightGroup`, `PreflightReport`: Kết quả một lần kiểm tra trước buổi nhóm. |
| `Preflight/PreflightStandby.swift` | `PreflightStandbyFacts`, `PreflightStandbyIssue`: phép kiểm Máy dự phòng trước buổi nhóm (TM.11): chưa nối, khác phiên bản, thiếu tệp, chưa có khoá API, chưa cài Cầu nối Zoom, chưa diễn tập trong 30 ngày; chưa nối vào `PreflightFinding.Kind` (làm cùng câu chữ ở ứng dụng). |
| `Preflight/PreflightTextFit.swift` | `PreflightTextBox`, `PreflightContent` (mở rộng), `TextOverflowCheck`: Một ô chữ của chương trình cần đo xem có tràn không (TD.8 PR 3): khối chữ đúng như lúc lên màn và khung của nó theo điểm ảnh khung vẽ của mẫu. |
| `Primitives/ChannelPair.swift` | `ChannelPair`: Một cặp kênh liền nhau của thiết bị âm thanh (TK.1): kênh `first` là trái, `first + 1` là phải, đếm từ 0. |
| `Primitives/Geometry.swift` | `PixelSize`, `PixelPoint`, `PixelRect`, `EdgeInsets`, `ContentFit`: Kích thước tính bằng điểm ảnh. |
| `Primitives/Identifiers.swift` | `MediaID`, `UUID` (mở rộng), `InputSourceID`: Mã media trong thư viện: 12 ký tự đầu của SHA-256 nội dung, hoặc `l-` + 10 ký tự cho media liên kết. |
| `Primitives/MediaKind+FileExtension.swift` | `MediaKind` (mở rộng) |
| `Primitives/RGBA.swift` | `RGBA`: Màu 8 bit mỗi kênh. |
| `Primitives/SHA256.swift` | `StreamingSHA256`, `HMACSHA256`: SHA-256 tính theo luồng, viết bằng Swift thuần để chạy được trên Linux (không có CryptoKit). |
| `Primitives/SaturatingInt.swift` | `Int` (mở rộng): `Int(saturating:)` đổi số thực sang số nguyên không văng (NaN thành 0, ngoài khoảng thì kẹp); dùng cho số đọc từ tệp, mạng, thiết bị. |
| `Primitives/UnitRect.swift` | `UnitRect`: Hình chữ nhật theo tỉ lệ của một khung (0...1 mỗi chiều), gốc ở góc trên trái. |
| `Recording/RecordingActionGuard.swift` | `RecordingActionSink`, `CapturingRecordingActionSink`, `RecordingActionGuard`: Bộ canh lần ghi do hành động mở (TG.2 mục 4). |
| `Recording/RecordingAudioTimeline.swift` | `RecordingAudioTimeline`: Dòng thời gian tiếng của bản ghi (TG.1 PR 2). |
| `Recording/RecordingChapterLog.swift` | `RecordingChapterLog`: Mốc chương của bản ghi (TG.1): mỗi lần mục chương trình đang lên đổi thì thêm một mốc. |
| `Recording/RecordingFileNamer.swift` | `RecordingFileNamer`: Tên tệp của bản ghi (TG.1): `yyyy-MM-dd HH.mm <tên chương trình>.mov`, phần sau khi đổi ổ thêm ` (phần 2)`, trùng tên thì thêm ` 2`, ` 3`. |
| `Recording/RecordingMachine.swift` | `RecordingMachine`: Máy trạng thái của bản ghi (TG.1). |
| `Recording/RecordingSession.swift` | `RecordingSession`, `RecordingRecovery`, `RecordingStats`: Sổ ghi dở (TG.1): ghi ra `recording-session.json` khi bắt đầu và sau mỗi lần mở phần mới, xoá khi dừng sạch. |
| `Recording/RecordingSettings.swift` | `RecordingSettings`: Cài đặt ghi hình (TG.1), lưu trong cài đặt ứng dụng của máy. |
| `Recording/RecordingSpaceGuard.swift` | `RecordingSpaceGuard`: Canh chỗ trống của thư mục ghi (TG.1). |
| `Render/AudioOffsetPlan.swift` | `AudioOffsetPlan`, `MediaAudioOffsetLocator`: Lệch tiếng của clip (Phuoc 2026-12-30): cách dời rãnh tiếng so với rãnh hình khi dựng bản phát. |
| `Render/BroadcastPacing.swift` | `BroadcastPacing`: Nhịp vẽ riêng của Cửa sổ phát (TR.7, biện pháp B2) |
| `Render/GeneratedBackgroundCadence.swift` | `GeneratedBackgroundCadence`: Nhịp vẽ của Nền chuyển động (`.tcbg`), tách khỏi Metal để test được trên Linux. |
| `Render/LayerMorph.swift` | `LayerMorphPace`, `LayerMorph`, `LayerMorphTrack`, `PixelRect` (mở rộng): Morph lớp trên LED (Phuoc chọn A 2026-12-28): nhịp, đường cong ease in-out, bám tay khi kéo, lớp nào chỉ đổi chỗ, cỡ, ánh xạ khung, lượt morph đổi hướng giữa chừng. |
| `Render/LayerMotionPose.swift` | `LayerMotionPose`: Dáng của một lớp ở một thời điểm trong chuyển động riêng (TB.5, ``LayerMotion``): dời, phóng quanh tâm vùng lớp, độ đục và vùng cắt. |
| `Render/LookThumbnail.swift` | `LookThumbnail`: Hình thu nhỏ của một Cảnh đầu ra cho ô Cảnh ở dải màn hình (T1.20 PR 4): danh sách hình chữ nhật chuẩn hoá, vẽ theo thứ tự, không giải mã media nào. |
| `Render/OutputPressure.swift` | `OutputPressure`, `OutputPressureMeter`: Áp lực lên màn LED (TV.5 mục 3.6, TZ.18 mục 3.5): đo bằng số khung đầu ra chính bị rớt. |
| `Render/OutputWarp.swift` | `Matrix3x3`, `OutputWarp`: Kéo góc, Che mép, Mặt nạ đầu ra của một màn thật (N8): bốn góc, ma trận chiếu và nghịch, sửa tứ giác hỏng, dịch góc theo điểm ảnh; lưu theo máy, không nằm trong `RenderScene`. |
| `Render/RenderItemTransform.swift` | `RegionTransform`, `PixelRect` (mở rộng), `ResolvedTextStyle` (mở rộng), `TextBlock` (mở rộng), `RenderItem` (mở rộng): Hệ số co và độ dời đưa nội dung soạn trên khung `content` vào vùng `region` (điểm ảnh), căn giữa. |
| `Render/RenderScene.swift` | `RenderScene`, `LayerKind`, `RenderLayer`, `LayerEffects`, `LayerBorder`, `LayerShadow`, ...: Cảnh cần vẽ cho một đầu ra. |
| `Render/SceneActivity.swift` | `SceneActivity`: Cảnh của một đầu ra đang đứng yên hay đang đổi (T1.16 mục 3): **định nghĩa duy nhất**, mọi biện pháp tiết kiệm (nhịp giữ ấm chỉ đưa lại khung cũ, ô xem trước vẽ theo thay đổi, nhịp của Cửa sổ phát ở T |
| `Render/SceneSink.swift` | `ScenePublication`, `SceneResolving`, `SceneSink`: Nơi nhận cảnh: lõi dựng hình (đầu ra) và giao diện (xem trước). |
| `Render/TestPattern.swift` | `TestPattern`: Ảnh thử cho một đầu ra (N6, chặng K2): dùng khi lắp đặt, chỉnh bộ xử lý LED, máy chiếu, kiểm khung hình bị cắt hay méo. |
| `Render/TextMotion.swift` | `TextMotion`, `TextMotionChoice`, `Theme` (mở rộng), `TextLinePose`, `TextMotionPose`, `TextMotionBurst`, `TextLineBands`: Hiệu ứng chữ khi đổi trang (TE.1): kiểu, nhịp, ghi đè cả buổi, dáng từng dòng theo thời gian, bấm nhanh nhảy cuối, tách dòng từ hàng có mực của ảnh chữ. |
| `Render/VideoAudioFade.swift` | `VideoAudioFade`: Tiếng của video mờ dần khi video rời đầu ra chính (Phuoc báo 2026-12-11: xoá clip khỏi màn thì tiếng bị cắt ngang). |
| `Resilience/BoundedFileReader.swift` | `BoundedReadError`, `BoundedFileReader`, `RetrySchedule`, `Guarded`: Đọc tệp ở nền, có thời hạn (TR.6 mục 3.1, quy tắc độ bền 0 và 1). |
| `Resilience/MediaFileAccess.swift` | `MediaFileAccess`: Đọc tệp media ở nền, có thời hạn, dùng chung cho cả tiến trình (TR.6 mục 3.1, quy tắc độ bền 1). |
| `Sharing/SharedOutputFill.swift` | `SharedOutputFill`, `RenderScene` (mở rộng): Kiểu nền của một Hình chia sẻ (TX.1, ĐC15): lớp nào của cảnh được giữ lại khi gửi sang app khác. |
| `Sharing/SharedOutputGovernor.swift` | `SharedOutputTier`, `SharedOutputGovernor`: Bộ canh Hình chia sẻ: nhường màn LED khi máy bận (TX.1 mục 3.3). |
| `Sharing/SharedOutputPlanner.swift` | `SharedOutputPlan`, `SharedOutputPlanner`: Chuẩn hoá cài đặt Chia sẻ hình thành danh sách ``SharedOutputPlan`` (TX.1 mục 3.5). |
| `Sharing/SharedOutputSettings.swift` | `SharedOutputSettings`: Cài đặt Chia sẻ hình qua Syphon (TX.1, ĐC16), lưu trong cài đặt ứng dụng của máy (`AppSettings.sharedOutputs`). |
| `Sharing/SharedOutputText.swift` | `SharedOutputText`: Câu chữ của Chia sẻ hình (TX.1) dùng chung cho Cài đặt, cảnh báo, Kiểm tra trước buổi nhóm và bảng lệnh. |
| `Show/AttachedLook.swift` | `AttachedLookOwner`, `AttachedLookRestore`, `ProgramLookBorrower`, `ProgramLookUnlink`, `ShowState` (mở rộng), `ShowContentProvider` (mở rộng): Cảnh đi kèm của bài và media (T1.31): chuỗi những thứ đang mượn Cảnh Màn LED (bài, clip, Zoom, mục); thứ nào rời màn thì trả Cảnh hoặc giao Cảnh trước cho thứ đang ở trên, người trực đã đổi thì thôi. |
| `Show/AudioSink.swift` | `AudioSink`, `RecordingAudioSink`: Nơi nhận lớp Âm thanh (T1.18): bộ phát tiếng ở `TrinhChieuMedia`. |
| `Show/BilingualLyrics.swift` | `BilingualLyrics`: Lời song ngữ (sự kiện 2026-12-03, chưa đổi định dạng tệp): trong ô chữ của trang, một dòng chỉ có `//` tách lời chính (trên) và lời dịch (dưới). |
| `Show/BroadcastOverrides.swift` | `BroadcastOverrides`, `RenderScene` (mở rộng): ghi đè riêng cho hình gửi Zoom cả buổi (TE.1, TV.6): chữ chỉ Mờ chéo, mờ phông camera nhanh; áp sau khi dựng cảnh Cửa sổ phát. |
| `Show/Captions.swift` | `CaptionFrameSnapshot`, `CaptionStyle`, `CaptionState`: Khung phụ đề mà dịch vụ phiên dịch đẩy vào lõi (TP.1): mã ngôn ngữ ("vi", "en") tới các dòng chữ, dòng cũ trước. |
| `Show/CountdownStyleLibrary.swift` | `CountdownStyleLibrary`: Các Kiểu đếm ngược của máy này và kiểu của từng khe Đồng hồ (TB.5 PR 2) |
| `Show/DynamicText.swift` | `DynamicText`, `DynamicContext`: Giá trị sống đặt vào ô chữ (TD.5): thẻ dạng `{{clock}}` nằm ngay trong chuỗi chữ. |
| `Show/GroupLabel+DisplayName.swift` | `GroupLabel` (mở rộng) |
| `Show/ItemRestore.swift` | `ItemRestoreKey`, `ItemRestoreValue`, `ItemRestore`, `ShowState` (mở rộng), `SlideAction` (mở rộng): Bản ghi trả lại khi rời mục (TD.9): những gì lúc vào mục đã đổi, giá trị trước và giá trị mục đặt. |
| `Show/LedCountdown.swift` | `CountdownStyle`, `LedCountdown`, `LedCountdownLayout`, `CountdownEnd`, `CountdownAnchor`, ...: Đếm ngược trên LED (TB.5): kiểu, khối đang lên, dựng mỗi ký tự thành một lớp có khe và chuyển động riêng. |
| `Show/LightOrderQueue.swift` | `LightOrder`, `LightOrderQueue`, `LightIntent`: Bộ giữ lệnh đèn của `ShowController` (TL.8 mục 5.2): một lần bấm, một lần đổi đèn; `LightIntent` biết mục sắp vào tự đặt đèn gì để rời mục trước không đổi đèn hai lần. |
| `Show/LivePlacement.swift` | `PlacedLayer`, `LivePlacement`, `LivePlacements`, `OutputLook` (mở rộng): Vị trí trực tiếp (TB.8): cỡ và chỗ của khối Zoom, khối phụ đề theo từng Cảnh, lưu ở thiết lập máy, đọc bỏ phần hỏng; `applying(_:zoomInput:)` áp lên Cảnh khi dựng. |
| `Show/LiveReferences.swift` | `LiveReferences`: Các mã mà nội dung đang chiếu dựa vào: bộ trình chiếu (nguồn trực tiếp, mục chương trình trỏ tới, mọi trang của chuỗi), và mã khác (trang đang chiếu, chương trình, mục, mẫu, media). |
| `Show/MacroCapture.swift` | `MacroCapture`: Lưu những gì đang chiếu thành các bước Thao tác nhanh (TD.10, Phuoc chọn 2A 2027-01-01, mẫu `design/macro-slide-capture.html`). |
| `Show/MediaCueRunner.swift` | `MediaCueRunner`: Bộ chạy Mốc trên video (N3b, ĐC10) của `ShowController`: theo dõi từng lần phát video ghim ở lớp Nền, Clip, Lớp phủ, mỗi nhịp tính mốc tới hạn và trả việc cần làm. |
| `Show/MeetingLoad.swift` | `MeetingLoad`: Cờ "đang dưới tải họp" (TR.7, biện pháp B6): Hệ thống trong phòng Zoom qua Cầu nối, hoặc phần mềm họp đang chạy và hình đang đi sang nó; `hasMeeting` là cờ rộng cho việc nền nặng. |
| `Show/OutputTarget.swift` | `OutputTarget`: Đầu ra đích: nơi một cảnh được đưa tới. |
| `Show/PageTiming.swift` | `PageTimingTrack`, `PageTimingRecorder`, `PageTimingPlayer`: Nhịp trang (TA.6, ĐC17): các mốc chuyển trang của một bộ trình chiếu theo một bản nhạc thu sẵn. |
| `Show/PlanLiveMedia.swift` | `PlanLiveMedia`: Mục media của chương trình đang chạy trên một lớp (Phuoc 2026-12-20: "Chỗ dòng rundown đang chạy chưa có gradient"). |
| `Show/PlaylistFollow.swift` | `PlaylistFollow`: phát tiếp video theo danh sách phát (T1.21): mỗi bước đặt đổi ý tại chỗ "Phát tiếp…" tới mục kế; thôi theo khi lớp đổi media khác. |
| `Show/QuickBoardResolver.swift` | `QuickBoardResolver`: Giải Bảng bấm nhanh (TD.7) thành các ô hiện trên màn điều khiển và thành lệnh khi bấm. |
| `Show/QuickMedia.swift` | `QuickMedia`: Hàng "Hay dùng" ở đầu khung Media (T1.17): bấm hoặc `⌃1` đến `⌃9` là lên lớp. |
| `Show/QuickPressedTone.swift` | `QuickPressedTone`: Số dập "Ép tối" của ô Bảng bấm nhanh (Phuoc 2027-01-02 chọn hướng 1: "luôn nhìn rõ trong mọi màu, hoa văn, nhưng dập chìm, có thể thay đổi màu nền để không cạnh tranh"). |
| `Show/QuickRun.swift` | `QuickRun`, `QuickBoardResolver` (mở rộng): Ô Bảng bấm nhanh đang chạy (Phuoc 2027-01-02 chọn "Mỗi lúc chỉ một ô"): mã ô và từng thứ ô đã đưa lên, kèm dấu của nó lúc đó. |
| `Show/SceneResolver+Camera.swift` | `SceneResolver` (mở rộng): Cảnh "camera + lời" (TV.2): vùng camera luôn bật và "Chữ dàn theo vùng". |
| `Show/SceneResolver+EndAction.swift` | `LivePlayback`, `LayerKind` (mở rộng), `SceneResolver` (mở rộng): Một lần phát video đang trên màn (T1.19): bộ phát báo hết theo `playbackID`, bộ điều khiển tra ở đây để biết video đó nằm đâu và phải làm gì. |
| `Show/SceneResolver+Layers.swift` | `SceneResolver` (mở rộng), `RenderItem` (mở rộng): Cảnh đầu ra nhiều lớp và bộ lọc (TB.3 PR 2). |
| `Show/SceneResolver+PinnedInput.swift` | `SceneResolver` (mở rộng): Nguồn vào ghim ở lớp Nền hoặc Lớp phủ (T1.27): camera làm nền dưới lời, khung người tách nền trên cùng. |
| `Show/SceneResolver+StageBlocks.swift` | `SceneResolver` (mở rộng), `Double` (mở rộng): Khối màn nhắc đặt trong Cảnh đầu ra (TB.7, ``OutputLook/stageBlocks``): chỉ dựng cho màn hình nhắc. |
| `Show/SceneResolver.swift` | `SceneResolver`, `BackgroundPlayback`, `LiveContext`, `StageLayout`, `RenderScene` (mở rộng): Biến `ShowState` thành ba cảnh: đầu ra chính, cửa sổ phát và màn hình nhắc. |
| `Show/ServiceLog.swift` | `ServiceLogEventType`, `ServiceLogEvent`, `ServiceLog`, `ServiceLogSink`, `InMemoryServiceLog`: Tệp nhật ký buổi nhóm (`logs/<yyyy-mm-dd>-<uuid>.json`). |
| `Show/ServiceLogReport.swift` | `ServiceLogCatalog`, `ServiceLogReport`, `Builder`, `ServiceLogExport`: Báo cáo một buổi nhóm đã qua, dựng từ nhật ký (TS.1): dòng thời gian theo mục, bài hát đã dùng, sự cố. |
| `Show/ShowClock.swift` | `ShowClock`, `SystemShowClock`: Đồng hồ của trình chiếu: thời điểm hiện tại và nhịp mỗi giây để màn hình nhắc cập nhật đồng hồ. |
| `Show/ShowCommand.swift` | `LiveSource`, `ShowCommand`: Lệnh điều khiển trình chiếu. |
| `Show/ShowContentProvider.swift` | `ShowContentProvider`, `InMemoryContentProvider`: Nguồn nội dung cho `ShowController` và `SceneResolving`. |
| `Show/ShowController.swift` | `CommandResult`, `IgnoreReason`, `ShowController`, `ShowCommand` (mở rộng): Lõi điều phối: nhận `ShowCommand`, đổi `ShowState`, dựng cảnh và giao cho đầu ra. |
| `Show/ShowPreview.swift` | `PreviewChange`, `PreviewScene`, `SceneResolver` (mở rộng): Thay đổi được Xem thử (T1.28, `⌥` bấm thẻ): media lên một lớp, hoặc Cảnh của một đầu ra. |
| `Show/ShowSnapshot.swift` | `ShowSnapshot`, `ShowJournaling`: Ảnh chụp trạng thái buổi nhóm để mở lại sau crash (TR.2). |
| `Show/ShowState.swift` | `ShowState`, `AutoAdvanceState`, `PlannedStartEvent`, `LayerClear`, `AudioLayerState`, `LayerTransport`, ...: Ảnh chụp trạng thái trình chiếu. |
| `Show/ShowTimers.swift` | `TimerSetup`, `TimerState`: Cách chạy của một Đồng hồ (TD.5). |
| `Show/SlideGridArrangement.swift` | `SlideGridSection`, `SlideGridArrangement`, `SectionColorSlot`: Phép xếp lưới Slides (mẫu `design/slide-section-strip.html`): lưới đều đủ cột, thẻ = hình 16:9 + dải đoạn ở đáy, chữ trên dải (tên ở thẻ đầu đoạn, nhắc mờ khi đoạn rớt hàng), ô màu riêng cho chín loại đoạn (Câu 5 lặp Câu 1). Thuần, test trên Linux |
| `Show/SlidePlainText.swift` | `Slide.plainText`: chữ các phần tử chữ của trang (không ghi chú), dùng chung cho Màn hình nhắc, remote web, trang hội chúng |
| `Show/SlideSequence+GroupJump.swift` | `SlideSequence` (mở rộng): Phím theo đoạn (Phuoc 2026-12-23): `C` tới Điệp khúc, `V` câu kế tiếp, `B` Cầu nối… của bài đang xem. |
| `Show/SlideSequence.swift` | `SlideSequence`, `SequencedSlide`: Chuỗi trang phẳng của một nguồn, theo đúng thứ tự chiếu. |
| `Show/SlideTextBalance.swift` | `SlideTextBalance`: Luật cân dòng chung cho chữ trên nút trang và chữ trên LED (Phuoc 2026-12-30): cân từng dòng lời, giữ số dòng tham lam, không rớt một chữ, ưu tiên ngắt sau dấu câu, không tách hai chữ viết hoa liền nhau; canh trái, phải chỉ chống rớt chữ. Thuần, đo chữ qua hàm truyền vào. |
| `Show/ViewingArea.swift` | `ViewingArea`, `RegionPlacement`, `LookComponent` (mở rộng), `LookRegion` (mở rộng), `OutputLook` (mở rộng): Vùng xem chính của một đầu ra (TB.4): phần trên của khung vẽ mà người xem thấy rõ. |
| `Show/ZoomLook.swift` | `ZoomLookRestore`, `InputSourceID` (mở rộng): Bản ghi trả lại Cảnh Màn LED khi tắt Zoom (Phuoc 2026-12-16: "Có cue khi bấm nguồn zoom với scene chưa", chọn A). |
| `Stage/StageAudioPolicy.swift` | `StageAudioPolicy`, `StageVideoFade`: Ai trong phòng Zoom được nghe ra hội trường, theo Sân khấu đang lên (TZ.10, lõi chọn tiếng cho TZ.13a). |
| `Stage/StageDirector.swift` | `StageDirector`: Người điều Sân khấu (TZ.8 + TZ.12 đợt 1b, `plans/giai-doan-1b/TZ.8-TZ.12-giao-som.md` L2): nối danh sách người dự của Cầu nối và lệnh của người trực vào ``StageState``, giải bố cục và giữ lần chuyển đ |
| `Stage/StageLayoutSolver.swift` | `StageLayoutParameters`, `StageTarget`, `StagePageInfo`, `StageFrame`, `StageLayoutSolver`: Giải bố cục Sân khấu (TZ.10): hàm thuần từ ``StageState`` và vùng được giao ra ô đích của từng khung. |
| `Stage/StageMotion.swift` | `StageMotionStyle`, `StageGap`, `StageCorner`, `StageMotion`, `StagePace` (mở rộng): Chuyển động và dáng ô của Sân khấu Zoom mà người trực chỉnh ở Bảng Sân khấu (Phuoc 2026-12-10: "animation cho khung zoom cố định hay có bảng chọn điều chỉnh trên app?"). |
| `Stage/StagePreset.swift` | `StagePreset`, `StagePresetBook`, `StageState` (mở rộng): Bố cục sân khấu đã lưu có tên (TZ.10): gọi lại một chạm, gắn được vào mục chương trình như "Cảnh khi vào mục". |
| `Stage/StageState.swift` | `StageLayoutKind`, `StageStripEdge`, `StageMember`, `StageState`: Trạng thái Sân khấu: ai có mặt, thứ tự, ai ẩn, ai được tiêu điểm, bố cục, trang, khoá (TZ.10). |
| `Stage/StageTransition.swift` | `StagePace`, `StageTiming`, `StageVisual`, `StageTransition`, `StagePose`, `StageTrack`, ...: Chuyển động giữa hai lần giải bố cục (TZ.10): hàm thuần của thời gian, kiểm được bằng đồng hồ giả. |
| `Stage/StageVideoLevels.swift` | `StageVideoLevels`: độ rõ hình từng khung Sân khấu Zoom; tắt camera thì về thẻ tên trong 0,12 s dù còn khung cuối, mạng chập chờn thì giữ hình, bật lại thì hình rõ dần khi khung đầu tới |
| `Stage/ZoomRibbon.swift` | `ZoomRibbonMotion`, `ZoomRibbonSpeed`, `ZoomRibbonStyle`, `ZoomRibbonPlacement`, `ZoomRibbonReel`: Dải Zoom dưới màn LED (TB.6): kiểu dải (Trôi/Tĩnh, tốc độ, cỡ khung, tràn phần khuất), chỗ dải và vùng chữ còn lại, chuyển động khung theo thời gian. |
| `Stage/ZoomStageCanvas.swift` | `ZoomStageCanvas`, `SceneResolver` (mở rộng): Hình dáng của Sân khấu Zoom theo khối Zoom trên Màn LED (sửa lỗi "to nhỏ vùng Zoom trên LED chưa được", Phuoc 2026-12-28). |
| `Zoom/ActiveSpeakerTracker.swift` | `ActiveSpeakerTracker`: Người đang nói có quán tính (TZ.6), cho luồng ``ZoomFeed/speaker`` và cho Sân khấu nhấn ô người nói. |
| `Zoom/ZoomAudioSendWatch.swift` | `ZoomAudioSendWatch`: Khi nào màn điều khiển báo phòng Zoom không nhận tiếng gửi (sự cố 16/12, 17/12/2026) và lời báo; Cầu nối tự gắn lại micro ảo. |
| `Zoom/ZoomBreakoutPresence.swift` | `ZoomBreakoutPresence`: Cầu nối đang ở phòng phụ (breakout room) của Zoom hay không, theo tin `room` của Cầu nối. |
| `Zoom/ZoomBridgeKit.swift` | `ZoomBridgeKit`, `ZoomBridgeKitPresence`, `ZoomBridgeKitStatus`, `ZoomBridgeKitAsset`, `ZoomBridgeKitFailure`: Gói Cầu nối Zoom tải riêng (TZ.16, `plans/giai-doan-1b/TZ.16-cai-cau-noi-trong-app.md`): quy ước tên trên kho riêng tư, đọc bản phát hành của GitHub, đánh giá gói trên máy và lời báo lỗi khi cài. |
| `Zoom/ZoomFeed.swift` | `ZoomFeed`, `InputSourceID` (mở rộng): Một luồng hình Zoom nhận riêng qua Cầu nối (TZ.6), đưa lên như một Nguồn vào có mã cố định. |
| `Zoom/ZoomJoinError.swift` | `ZoomJoinError`: Lời báo cho các mã lỗi vào phòng của Zoom Meeting SDK mà Cầu nối gửi qua dạng `sdk` (Phuoc gặp lỗi 63 ngày 1/1/2027, lời báo cũ chỉ có số và bảo "Thử nối lại" dù nối lại không giúp gì). |
| `Zoom/ZoomOAuth.swift` | `ZoomOAuth`, `ZoomAccountProfile`, `ZoomZAKCache`: Đăng nhập tài khoản Zoom cho Cầu nối (TZ.17) |
| `Zoom/ZoomReceiveFeedback.swift` | `ZoomReceiveFeedback`, `ZoomRejectionGuard`: Đối chiếu kế hoạch nhận với cỡ Cầu nối báo đang chạy thật (tin `streams`, TZ.15 mục 4.4, 4.5). |
| `Zoom/ZoomRoom.swift` | `ZoomRoom`, `ZoomRoomBook`, `ZoomInvite`, `String` (mở rộng): Phòng Zoom đã lưu (TZ.8): tên gợi nhớ và số phòng. |
| `Zoom/ZoomRoomSpotlight.swift` | `ZoomRoomSpotlight`: Tiêu điểm phòng Zoom (TZ.20): người được đặt lên khung lớn cho mọi người trong phòng Zoom ("Spotlight for everyone"), tách khỏi Tiêu điểm của Sân khấu trên LED. |
| `Zoom/ZoomRoster.swift` | `ZoomParticipant`, `ZoomShareSource`, `ZoomRoster`: Danh sách người dự và màn chia sẻ do Cầu nối gửi về. |
| `Zoom/ZoomSendGovernor.swift` | `ZoomSendTier`, `ZoomSendTuning`, `ZoomSendNotice`, `ZoomSendGovernor`: Bộ điều tiết luồng gửi phụ (TZ.18 mục 3.5): nhường LED khi máy bận. |
| `Zoom/ZoomSendJoin.swift` | `ZoomJoinIdentity`, `ZoomSendJoinStep`, `ZoomSendJoinPlan`, `ZoomSendRejection`, `ZoomSendLineStatus`, `ZoomSendSummary`: Cách một Cầu nối vào phòng (TZ.18 mục 3.6). |
| `Zoom/ZoomSendLineup.swift` | `ZoomSendSource`, `ZoomSendLine`, `ZoomSendLineupWarning`, `ZoomSendLineup`, `ZoomOwnParticipants`: Đội hình gửi Zoom (TZ.18): tối đa ba dòng, dòng đầu là Cầu nối Chính, hai dòng sau là Cầu nối gửi 1 và 2. |
| `Zoom/ZoomSendScene.swift` | `ZoomSendScene`: Cảnh một dòng gửi lên phòng Zoom (TZ.18 mục 3.3), dựng từ cảnh đã xuất bản. |
| `Zoom/ZoomSessionStatus.swift` | `ZoomFailure`, `ZoomSessionStatus`: Trạng thái phiên Zoom của một Cầu nối, và của cả phiên khi gộp nhiều Cầu nối (TZ.6). |
| `Zoom/ZoomSlotAssignments.swift` | `ZoomSlotAssignments`: Ai đang được gán vào Khe 1 đến 4 (TZ.6). |
| `Zoom/ZoomStreamBudget.swift` | `ZoomResolution`, `ZoomStreamBudget`, `ZoomBridgeRole`, `ZoomReceiveConfig`: Ngân sách luồng nhận của **một** Cầu nối (một tiến trình SDK), theo buổi đo trước TZ.7 (2026-12-10, `docs/ket-qua-ban-thu-zoom-sdk.md` mục 5.1). |
| `Zoom/ZoomStreamWatch.swift` | `ZoomStreamWatch`, `ZoomBridgeRestartPolicy`: Theo dõi từng luồng đã đăng ký (TZ.6, theo bản thử TZ.5): luồng im quá lâu thì đăng ký lại, luồng vừa huỷ thì chưa đăng ký lại được ngay, ô mất hình giữ khung cuối rồi thành thẻ tên. |
| `Zoom/ZoomSubscriptionPlanner.swift` | `ZoomStreamTarget`, `ZoomStreamDemand`, `ZoomSubscription`, `ZoomStreamKey`, `ZoomSubscriptionPlan`, `ZoomBridgeBudgets`, ...: Luồng nào cần đăng ký, ở Cầu nối nào, cỡ nào (TZ.6, `TZ.10-san-khau-zoom.md` mục 8.2, 8.3). |
| `Zoom/ZoomSwitchHold.swift` | `ZoomSwitchHold`: giữ khung Sân khấu Zoom trên LED khi Cầu nối đổi phòng (phòng phụ); có hình lại thì chuyển mờ 0,4 giây, quá 30 giây thì mờ về nền. |

<!-- /ban-do:tep -->
