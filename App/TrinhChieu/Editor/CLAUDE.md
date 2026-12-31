# App/Editor: chế độ Soạn thảo

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `editor`.

## Việc

Trình soạn bộ trình chiếu: danh sách đoạn và trang, khung vẽ, bảng thuộc tính, ô soạn lời, thanh thứ tự hát, hành động theo trang, Cửa sổ Soạn thảo riêng.

## Kiểu chính

`PresentationEditing`, `EditorWorkspace`, `EditorCanvasView`, `SectionList`, `LyricsPanel`, `PresentationInspector`, `ElementInspector`, `SongEditorWindow`, `ThemeEditorWindow`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/EditorTests.swift`, `App/TrinhChieuTests/SlideActionsUITests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ArrangementBar.swift` | `DocumentHeader`, `ArrangementBar`, `ArrangementChip`, `ArrangementNaming`, `ArrangementNameSheet`, `GroupOccurrence`, ...: Thứ tự hát ở đầu lưới trang: một hàng chip kéo đổi chỗ, chip thừa vào "+N" mở khung nổi danh sách dọc; chuột phải nhân đôi, gỡ; hộp đặt tên thứ tự. |
| `CanvasCommands.swift` | `NewElementKind`, `AppEnvironment` (mở rộng): Loại phần tử thêm từ thanh công cụ. |
| `CanvasView.swift` | `CanvasView`, `EditorCanvasView`, `ClosureMenuItem`: Khung vẽ của trình soạn (đặc tả T1.9 mục 2): ảnh dựng của trang ở dưới, lớp điều khiển AppKit ở trên vẽ khung chọn, tay nắm, đường gióng. |
| `DeviceCommandSheet.swift` | `DeviceCommandSheet`: Hộp "Gửi lệnh ra thiết bị" (N11.5, mẫu `design/service-flow.html` trạng thái `device-cmd`): chọn thiết bị, rồi lệnh; grandMA2 chọn loại lệnh, executor, xem trước dòng lệnh (TL.13, mẫu `design/grandma2-midi.html`). |
| `DraftBar.swift` | `DraftBar`, `LiveSwitch`, `DraftBarModel`: Dải nháp cao 36 px dưới thanh công cụ của trình soạn (T1.14, mẫu `design/editor.html` Phuoc duyệt 2026-12-16). |
| `DynamicTagMenu.swift` | `DynamicTagMenu`, `InsertDynamicValueButton`: "Chèn giá trị" (TD.5 PR 2, mẫu `design/service-flow.html` phần "Đồng hồ và chữ động"): danh sách thẻ chữ động theo tên trên giao diện, chèn vào ô chữ đang sửa tại con trỏ |
| `EditorCommands.swift` | `PresentationEditing`, `InspectorTab`, `EditorImportReport`, `AppEnvironment` (mở rộng), `DraftDiskQueue`: Bộ trình chiếu đang mở ở chế độ Soạn thảo: bản soạn có hoàn tác, trang đang chọn, giờ lưu gần nhất. |
| `EditorContent.swift` | `EditorContentProvider`, `AppEnvironment` (mở rộng): Nguồn nội dung cho ảnh thu nhỏ và khung vẽ của trình soạn: mọi thứ lấy từ thư viện, riêng bộ đang soạn lấy từ bản soạn và trải phẳng theo thứ tự gốc (mọi đoạn, kể cả đoạn không có trong thứ tự hát). |
| `EditorControls.swift` | `EditorPlateStyle`, `EditorPlateBody`, `SlideSizeControl`, `EditorFieldStyle`, `EditorFieldPlate`: Nút và thanh kéo riêng của Soạn thảo (mẫu `design/editor-lean.html`): nút biểu tượng không viền có hover, `SlideSizeControl` (cỡ slide, `⌘−` `⌘+`), ô nhập không viền `EditorFieldStyle`. |
| `EditorLayoutState.swift` | `EditorLayoutState`, `AppEnvironment` (mở rộng): Trạng thái bố cục Soạn thảo (T1.32): chế độ Lời / Thiết kế nhớ theo loại bộ, khung Thư viện và Thuộc tính nhớ theo chế độ, ngăn trượt ở cửa sổ hẹp; `setEditorMode`. |
| `EditorLibraryPane.swift` | `ContentKindStyle`, `EditorLibraryPane`: Khung Thư viện trong trình soạn (T1.26 cách A, mẫu `design/editor.html` trạng thái `lib`, `lib-content`): hai kệ Bài hát và Nội dung, ô tìm không dấu, lọc nhanh |
| `EditorStage.swift` | `EditorStage`, `RenderKey`, `RenderCounter`: Vùng giữa của trình soạn: trang đang chọn dựng bằng `RenderEngine.renderOffscreen` vừa khung, dựng lại có hoãn 50 ms khi trang đổi. |
| `EditorStyle.swift` | `GroupColors`, `DeleteConfirmation`, `EditorCaption`: Màu đoạn: màu đặt riêng của đoạn, không thì theo loại đoạn (`--g-*` của mẫu). |
| `EditorToolbar.swift` | `EditorToolbarItems`, `AddElementButtons`, `LiveHoldToggle`, `SaveMeter`: Thanh công cụ cửa sổ Soạn thảo (T1.32): hoàn tác, thêm phần tử (chỉ ở Thiết kế), tên bài sửa tại chỗ, đèn lưu, nút Lời / Thiết kế `⌥⌘T`, Mới, hai nút gập khung `⌃⌘S` `⌃⌘I`, Lên màn. |
| `EditorWorkspace.swift` | `EditorWorkspace`, `EditorStart`, `RecentRow`, `EditorImport`, `ImportReportSheet`: Dựng cửa sổ Soạn thảo theo chế độ (T1.32): Lời = Thư viện, cột lời, Thứ tự hát và lưới trang; Thiết kế = cột Trang, khung vẽ, Thuộc tính; vạch kéo đổi bề rộng cột; màn bắt đầu, nhập tệp. |
| `ElementInspector.swift` | `TextInspector`, `TextFields`, `FontFamilies`, `FontWeights`, `LayoutInspector`, `LayoutFields`, ...: Thẻ Phần tử (mục Chữ, Hiệu ứng chữ, phần riêng ảnh/video/hình, Vị trí và lớp) và thẻ Trang (nền, gọi mục hành động); các ô nhập dùng chung (`InspectorField`, `InspectorSlider`, `NumberField`, `ColorField`). |
| `InspectorParts.swift` | `InspectorMetrics`, `SwitchKnob`, `SwitchRow`, `OverrideDot`, `View` (mở rộng), `InspectorSection`: Thành phần chung của bảng thuộc tính (T1.32): lề 16 và lề chấm, dòng công tắc `SwitchRow` sát lề phải, chấm khác mẫu treo trong lề, mục gập được nhớ trạng thái (`editor.section.<key>.collapsed`). |
| `LyricsPanel.swift` | `LyricsPanel`, `LyricsTextView`, `LyricsStyle`: Cột lời của chế độ Lời: lời bài hát hoặc Soạn nhanh của bộ Nội dung (dòng `#` là tiêu đề); nối con trỏ với trang đang chọn hai chiều bằng `SlideTextMap`, tô nền khối; Dán lời…, Trình bày bằng AI…, Chia trang gọn, nút ?. |
| `PageGrid.swift` | `PageGrid`, `PageGridHeader`, `PageCard`: Lưới mọi trang của chế độ Lời: thẻ 16:9 theo đoạn, chọn, bấm đúp sang Thiết kế, kéo thả, menu, mũi tên; đáy có thanh cỡ slide (`editor.gridCardWidth`, số cột tính ở `EditorLayout.gridColumns`). |
| `PageTimingSection.swift` | `PageTimingSection`, `PlayerBox`: Mục "Nhịp trang" (TA.6 PR 3) và công tắc "Dò theo lời hát" (TA.7) ở thẻ Bài của trình soạn. |
| `PresentationInspector.swift` | `PresentationInspector`, `InspectorTabs`, `PresentationFields`, `ListField`: Cột phải của trình soạn: ba thẻ theo phạm vi Phần tử / Trang / Bài (T1.32); các trường của thẻ Bài. |
| `SectionList.swift` | `SectionList`, `DragPayload`, `GroupSection`, `SlideRow`, `SlideActions`, `SlideMenu`, ...: Cột Trang của chế độ Thiết kế (thanh cỡ slide ở đáy đổi bề rộng cột) và phần dùng chung với lưới trang: `SlideActions` (thêm, nhân đôi, xoá, thả), `SlideThumbnail` (thẻ rộng thì dựng hình nét), menu trang, menu đoạn, hộp đổi nhãn. |
| `SlideActionsInspector.swift` | `SlideActionsSection`, `SlideActionAddMenu`: Mục "Hành động" của trang trong trình soạn (TD.4 PR 2, mẫu `design/service-flow.html`, "Soạn thảo: mục Hành động của trang"): danh sách hành động đọc bằng lời, nút xếp lên xuống và xoá, dòng "Tự sang |
| `SlideImport.swift` | `DropItem`, `AppEnvironment` (mở rộng), `PPTXImportMode`: Một thứ thả vào danh sách trang hoặc Chương trình: mã kéo trong app (chữ) hoặc tệp từ Finder (TN.1). |
| `SongEditorWindow.swift` | `SongEditorWindow`: Cửa sổ Soạn thảo riêng (Phuoc 2026-12-03): "Sửa bài hát…" ở màn Trực tiếp mở bài trong cửa sổ này, cửa sổ chính vẫn ở màn Trực tiếp. |
| `TextTemplatesSection.swift` | `TextTemplatesSection`, `TextTemplateMenu`, `AppEnvironment` (mở rộng): Menu "Mẫu chữ" của ô đang chọn (thẻ Phần tử) và của cả bài (thẻ Bài, lưới Trực tiếp): lưu, áp, xoá mẫu có tên. |
| `ThemeEditorInspector.swift` | `ThemeEditorTab`, `ThemeEditorInspector`, `ThemeTextFields`, `ThemeBackgroundFields`, `ThemePagingFields`: Cột phải của cửa sổ Sửa mẫu: hàng thẻ Chữ, Nền, Chia trang và các trường của thẻ đang mở. |
| `ThemeEditorWindow.swift` | `ThemeEditorWindow`, `PreviewKey`: Cửa sổ Sửa mẫu (mẫu `design/theme-edit.html` trạng thái `edit*`, `save*`, `cancel`, Phuoc duyệt 2026-12-20): trái là Trang thử, giữa là khung vẽ có ba ô mẫu (kéo để dời, kéo góc đổi cỡ), phải là thẻ C |
| `ThemeSamples.swift` | `ThemeSample`: Trang thử của cửa sổ Sửa mẫu (mẫu `design/theme-edit.html`, cột trái): vài trang lời và Kinh Thánh để xem mẫu đang sửa trông ra sao. |

<!-- /ban-do:tep -->
