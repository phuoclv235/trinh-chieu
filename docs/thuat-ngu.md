# Bảng thuật ngữ

Đã chốt cùng bản kế hoạch kiến trúc (Phuoc duyệt 2026-11-26). Một khái niệm một tên. Đổi tên một khái niệm thì đổi ở mọi nơi (code, giao diện, tài liệu) trong cùng một PR.

## Khái niệm sản phẩm

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Tệp nội dung gồm nhiều trang (một bài hát, một bài giảng) | Bộ trình chiếu | `Presentation` | Bài trình chiếu, deck, slideshow |
| Một trang trong bộ | Trang chiếu | `Slide` | Slide, khung |
| Nhóm trang có nhãn (Câu 1, Điệp khúc) | Đoạn | `SlideGroup` | Group, phân đoạn |
| Thứ tự trình bày các đoạn | Thứ tự hát | `Arrangement` | Arrangement, sắp xếp |
| Phần thư viện chứa bài hát (kho lâu dài, dùng lại nhiều năm) | Kệ Bài hát | `LibraryShelf.songs` | Database bài hát, kho bài hát |
| Phần thư viện chứa bộ soạn cho một buổi (thông báo, bài giảng, trình bày) | Kệ Nội dung | `LibraryShelf.content` | Slide tạm, slide nội dung, database |
| Loại của một bộ ở kệ Nội dung: Thông báo, Bài giảng, Trình bày, Khác | Loại nội dung | `PresentationCategory` (`announcement`, `sermon`, `talk`; thiếu là Khác) | Thể loại (tên này là của bài hát: Thánh ca, Tôn vinh), category |
| Bộ ở kệ Nội dung không bị xếp vào "Cũ hơn 4 tuần" và không bị Dọn | Giữ lâu dài | `Presentation.pinned` | Ghim (dùng cho nền ghim), lưu trữ |
| Danh sách các mục của một buổi | Chương trình buổi nhóm | `ServicePlan` | Playlist, danh sách phát (tên này là của khung Media, xem dòng Danh sách phát) |
| Một mục trong chương trình | Mục | `ServicePlanItem` | Cue |
| Hình thức áp cho nội dung | Mẫu trình bày | `Theme` | Theme, chủ đề, template |
| Ô chữ có vai trò trong mẫu (thân, tiêu đề, địa chỉ câu) | Ô mẫu | `ThemeSlot` | Placeholder |
| Đích nhận hình (màn hình, NDI, camera ảo) | Đầu ra | `Output` | Màn hình (khi nói chung) |
| Mặt phẳng điểm ảnh để dàn nội dung | Khung vẽ | `Canvas` | Canvas |
| Bộ thiết lập thành phần nào hiện ở đâu, lớn bao nhiêu, trên dưới thế nào trên một đầu ra | Cảnh đầu ra | `OutputLook` | Look, scene, layout |
| Một ô trong Cảnh đầu ra dành cho một thành phần | Vùng | `LookRegion` | Source, khung |
| Cảnh Màn LED gắn sẵn vào bài hát, bộ trình chiếu, clip hay ảnh; thứ đó lên màn thì đổi sang Cảnh này, rời màn thì trả Cảnh trước (T1.31) | Cảnh đi kèm | `Presentation.lookID`, `MediaAssetInfo.lookID`, `AttachedLookRestore` | Cảnh của bài, Cảnh mặc định, attached look |
| Phần trên của đầu ra mà người xem thấy rõ; Cảnh đầu ra dàn vùng trong phần này (TB.4) | Vùng xem chính | `ViewingArea` | Safe area, vùng an toàn (vùng an toàn là lề 3% trong trình soạn) |
| Dải dưới cùng của đầu ra dễ bị đầu người, bục che; chỉ có nền kéo xuống (TB.4) | Phần khuất | `ViewingArea.bottomInset`, `LookRegion.bleed` (Tràn xuống phần khuất), `OutputLook.usesBlindZone` (Dùng cả phần khuất) | Blind zone, vùng chết |
| Thứ được đặt vào một vùng (Trang chiếu, Nền, Phụ đề, Nguồn vào, Lớp phủ, ảnh, Mảng màu) | Thành phần | `LookComponent` | Nguồn (dễ lẫn Nguồn vào) |
| Tấm màu đặc hoặc trong suốt đặt làm một vùng, ví dụ tấm nền sau phụ đề | Mảng màu | `LookComponent.color` | Color source, solid |
| Phép chỉnh hình của một vùng: cắt, chỉnh màu, làm mờ, bo góc, lật ngang | Bộ lọc | `LookFilters` | Filter, hiệu ứng |
| Đầu ra chính, Cửa sổ phát hay Màn hình nhắc, khi một lệnh hay thiết lập nhắm tới | Đầu ra đích | `OutputTarget` | Target |
| Đầu ra dạng cửa sổ 16:9 để phần mềm họp (Zoom) chia sẻ | Cửa sổ phát | `BroadcastWindow` | Cửa sổ Zoom |
| Đầu ra mà phần mềm họp thấy như webcam | Camera ảo | `VirtualCamera` | Webcam ảo |
| Đầu ra gửi sang app khác trên cùng máy qua Syphon (OBS, Resolume, Millumin) | Hình chia sẻ | `SharedOutput` | Syphon output, chia sẻ màn hình (trùng nghĩa chia sẻ màn Zoom) |
| Lớp nào của cảnh được giữ khi gửi một Hình chia sẻ: Như màn chiếu, Bỏ nền, Chỉ chữ và lớp phủ | Kiểu nền | `SharedOutputFill` | Alpha mode, key/fill |
| Vùng không có nội dung của một khung có alpha 0, để app nhận đè lên hình khác | Nền trong suốt | `SharedOutputFill.isTransparent` | Nền alpha, khoá alpha |
| Màn cho người trên bục | Màn hình nhắc | `StageDisplay` | Stage display |
| Camera, NDI, cửa sổ chụp | Nguồn vào | `InputSource` | Input |
| Nguồn vào loại chụp cửa sổ Zoom | Nguồn Zoom | `InputSource` (`kind == .windowCapture`), mã `zoom-window` | Zoom feed |
| Tầng hình trong bộ trộn | Lớp | `Layer` | Layer |
| Hình đè lên trên (logo, đồng hồ, tên diễn giả) | Lớp phủ | `Overlay`, `LayerKind.overlay`, `overlayMedia` | Overlay, prop |
| Lớp video hoặc ảnh chiếu trên chữ, dưới Lớp phủ. Tên trên giao diện từng đổi thành "Clip/Ảnh" (2026-12-20), Phuoc đổi lại thành "Clip" (2026-12-29: "chỗ mà clip gạch ảnh thì đổi lại thành còn là clip thôi"); lớp vẫn nhận cả ảnh | Lớp Clip | `LayerKind.clip`, `clipMedia` | Clip/Ảnh (tên 20/12 đến 29/12), clip layer |
| Lớp mang nguồn vào đang ghim (Zoom, cửa sổ, màn hình), trên chữ, dưới Clip (T1.25) | Lớp Zoom | `LayerKind.zoom`, `pinnedInput` | Lớp nguồn, lớp input |
| Công tắc gắn hoặc gỡ màn LED khỏi Đầu ra chính; tắt thì lớp vẫn chạy, chỉ hiện ở xem trước (T1.25, không có phím tắt) | Nút LIVE; Live bật, Live tắt; Gắn màn LED, Gỡ màn LED | `AppSettings.mainOutputAttached`, `MainOutputHold` | Live On/Off, ngắt đầu ra |
| Biểu tượng riêng mang màu của từng lớp (Âm thanh, Lớp phủ, Clip, Zoom, Trang chiếu, Nền) | Nhãn lớp | `LayerTag`, `LayerTagKind` | Huy hiệu lớp |
| Chuỗi lệnh gộp một nút | Thao tác nhanh | `Macro` | Macro |
| Việc một trang chiếu làm khi lên màn: đổi Cảnh đầu ra, phát nhạc, chạy đồng hồ | Hành động theo trang | `SlideAction`, `Slide.actions` | Slide action, cue |
| Việc một mục chương trình làm khi lên màn (đổi bố cục, nền, nhạc, Zoom, đồng hồ), trả lại như trước khi rời mục | Hành động theo mục ("Khi vào mục", "Khi rời mục: Trả lại như trước") | `ServicePlanItem.entryActions`, `restoreOnLeave`, `ItemRestore` | Item cue, cue của tiết mục |
| Trang tự sang trang kế (hoặc về trang đầu của mục) sau một số giây, hoặc khi video của trang phát hết | Tự sang trang | `SlideAction.autoAdvance` (`onMediaEnd`), `AutoAdvanceState` | Auto-advance, timer to next |
| Việc một video làm khi chạy tới cuối: Lặp, Dừng ở khung cuối, Trả lớp, Phát tiếp… | Khi phát hết | `EndAction`, `MediaAssetInfo.endAction` | End action, end behavior |
| Bộ trình chiếu ảnh, video thông báo tự lặp trước giờ nhóm, có nhạc và đếm ngược | Vòng trước giờ nhóm | `PreServiceLoop`, `PlanPresentationItem.atPlannedStart` | Pre-service loop, walk-in loop |
| Đưa nội dung ra đầu ra | Lên màn | `goLive` | Go live, phát |
| Bỏ nội dung khỏi một lớp | Xoá lớp | `clearLayer` | Clear |
| Lớp bị xoá tan dần thay vì mất cụt, kể cả F1 xoá tất cả; bấm lại khi đang mờ là cắt ngay | Mờ dần khi xoá | `clearLayer(_:fade:)`, `clearFadeDuration` | Fade out, clear fade |
| Giữ nguyên hình đang chiếu, không nhận thay đổi | Đóng băng | `freeze` | Freeze |
| Chạy thật nhưng không đưa ra đầu ra chính | Tập dượt | `rehearsal` | Rehearsal |
| Tắt tiếng media đang phát, hình vẫn chạy | Tắt tiếng | `setMediaMuted` | Mute |
| Chặn sửa chương trình đang chạy trong buổi nhóm | Khoá khi đang nhóm | `isLocked`, `setLocked` | Lock, Show mode |
| Tệp ghi trạng thái buổi nhóm để mở lại đúng chỗ sau khi thoát đột ngột | Sổ trạng thái | `ShowJournal`, `ShowSnapshot` | Show state journal, crash recovery |
| Nhật ký cục bộ các lần Hệ thống đứng, khựng, thoát không sạch; không gửi đi đâu | Nhật ký sự cố | `IncidentLog`, `IncidentRecord` | Crash log, telemetry, báo cáo lỗi |
| Tiến trình phụ giữ khung hình cuối trên màn đầu ra khi Hệ thống dừng đột ngột và tự mở lại Hệ thống | Màn chắn | `Curtain`, `CurtainKit` | Curtain, màn che, watchdog |
| Nhãn việc nặng đang chạy trên luồng chính, ghi kèm sự cố | Dấu việc | `ActivityMarker` | Breadcrumb, nhãn hoạt động |
| Cảnh của một đầu ra không có gì đổi theo thời gian (không video, nguồn vào, chuyển cảnh, chữ động, phụ đề đang chạy) | Cảnh đứng yên | `SceneActivity.isStatic` | Idle scene, cảnh tĩnh (trong mã) |
| Số khung mỗi giây Cửa sổ phát được vẽ, tự hạ khi cảnh chỉ có chữ | Nhịp Cửa sổ phát | `BroadcastPacing` | Broadcast FPS |
| Phần mềm họp đang chạy và đang nhận hình của Hệ thống; việc nền tự nhường máy | Đang dưới tải họp | `MeetingLoad` | Meeting mode, Zoom mode |
| Mở sau nhiều lần thoát đột ngột liền nhau: không tự khôi phục, người trực tự quyết | Chế độ an toàn | `RecoveryDecision.safeMode` | Safe mode |
| Quét chương trình và máy trước giờ nhóm, liệt kê thứ sẽ hỏng kèm cách sửa | Kiểm tra trước buổi nhóm | `Preflight`, `PreflightReport` | Preflight, pre-service check |
| Một dòng trong kết quả kiểm tra trước buổi nhóm (Chặn, Nên sửa, Biết thôi) | Điểm cần xem | `PreflightFinding` | Issue, warning |
| Giá trị sống đặt vào ô chữ bằng thẻ `{{…}}`: giờ, đếm ngược, đồng hồ, video còn lại, mục kế tiếp | Chữ động | `DynamicText` | Dynamic text, text token |
| Một trong bốn đồng hồ của người trực: đếm ngược, đếm ngược tới giờ, đếm lên | Đồng hồ | `TimerState`, `TimerSetup` | Timer, stopwatch |
| Khối đếm ngược riêng trên LED, theo một khe Đồng hồ, có kiểu chữ và chuyển động (TB.5) | Đếm ngược trên LED | `LedCountdown`, `CountdownStyle`, `LedCountdownLayout` | Countdown overlay, đồng hồ LED |
| Kiểu của khối đếm ngược: phông, cỡ, màu, vị trí, nền, chuyển động, khi hết giờ | Kiểu đếm ngược | `CountdownStyle` | Giao diện đồng hồ |
| Lớp Zoom ở kiểu một hàng khung người dự nhỏ trôi hay đứng yên, mặc định ngay trên phần khuất của Màn LED, kéo tới chỗ khác được ở Chỉnh vị trí; dải nằm đè, chữ giữ nguyên cỡ (TB.6, đổi 2026-12-31) | Dải Zoom | `ZoomRibbonStyle`, `ZoomRibbonPlacement`, `ZoomRibbonReel`, `ShowState.zoomRibbon` | Filmstrip, ribbon, dải người dự |
| Cỡ và chỗ của khối Zoom hay khối phụ đề, kéo ngay trên khung xem trước LED, nhớ theo từng Cảnh đầu ra mà không sửa tệp Cảnh (TB.8); chế độ kéo là "Chỉnh vị trí" | Vị trí trực tiếp | `LivePlacement`, `LivePlacements`, `PlacedLayer`, `ShowSettings.livePlacements` | Override, ghi đè vị trí, khung tự do |
| Chuyển động riêng của một lớp có khe khi hiện, ẩn, đổi nội dung | Chuyển động của lớp | `LayerMotion` | Animation lớp |
| Webcam, máy quay (FX30 qua USB hoặc card thu) cắm vào máy này, đưa lên như một Nguồn vào | Camera | `InputSource` với `kind` `.camera`, `CameraIdentity` | Webcam, máy quay (trên giao diện) |
| Vùng trang chiếu chỉ lấy chữ của trang, dàn lại cho vừa vùng (dải chữ dưới hình camera gửi lên Zoom) | Chữ dàn theo vùng | `SlideTextLayout.band`, `LookRegion.textLayout` | Lower third (trên giao diện) |
| Camera được đánh dấu để bố cục trỏ vào mà không cần biết camera nào | Camera chính | `InputSourceID.mainCamera` (`camera-main`), `InputSourceList.mainCameraID` | Main camera |
| Camera cắm ở máy con, máy con nén và gửi hình về máy chủ, hiện ở máy chủ như một Nguồn vào (TM.12) | Camera máy con | `InputSource` với `kind` `.nodeCamera`, `NodeCameraRef`, `InputSourceID.nodeCamera(node:key:)` | Camera từ xa, remote camera |
| Ghi hình gửi Zoom (hoặc Màn LED) kèm tiếng ra tệp trên máy này | Ghi hình | `RecordingSettings`, `RecordingMachine`, `RecordingSession`, `toggleRecording` | Record, thu hình |
| Một tệp của bản ghi; bản ghi sang phần mới khi đổi ổ dự phòng | Phần (của bản ghi) | `RecordingSession.part`, `RecordingFileNamer` | Segment |
| Cửa sổ, ứng dụng hay màn hình của máy này đưa lên màn như một Nguồn vào | Nguồn bắt hình | `InputSource` với `kind` `.window`, `.application`, `.display`; `InputSourceList` | Screen capture source, window capture |
| Một trang web chạy ngay trong Hệ thống, đưa lên màn như một Nguồn vào (Kahoot, Slido, bảng điểm) | Nguồn trang web | `InputSource` với `kind` `.webPage(WebPageRef)`, luật địa chỉ `WebPagePolicy` | Nguồn web, trình duyệt nhúng, browser source |
| Bỏ phông một màu (xanh lá, xanh dương) của một Nguồn vào để người, đồ hoạ đứng trên nền của Hệ thống; cách thứ hai của Tách nền | Khoá màu | `ChromaKey`, `InputSource.chromaKey`, `MatteMode.chroma` | Chroma key, phông xanh (trên nhãn chính) |
| Cửa sổ rời để thao tác trực tiếp trên trang của một Nguồn trang web (đăng nhập, bấm Bắt đầu) | Cửa sổ điều khiển trang | (Mac, TH.1 PR 2) | Cửa sổ trình duyệt |
| Chế độ của Nguồn trang web có địa chỉ là video YouTube: mở trình phát nhúng chính thức đầy khung, điều khiển phát bằng nút của Hệ thống (TH.2) | Chỉ video | `WebPageRef.videoOnly` (`VideoOnlyOptions`), `YouTubeLink`, `YouTubePlayback` | Chế độ YouTube, phát YouTube, video only |
| Số giây Hệ thống dừng trước khi video YouTube hết, để thẻ cuối video không lên màn | Dừng sớm | `VideoOnlyOptions.stopEarly` | Cắt đuôi, bỏ đoạn cuối |
| Nguồn lỗi hay mất hình thì đầu ra giữ khung cuối thay vì hiện đen | Giữ hình | `BlackFrameWatch` (canh khung đen) | Đóng băng |
| Lớp không hình phát một bản nhạc, độc lập với các lớp hình | Lớp Âm thanh | `AudioLayerState`, `playAudio`, `stopAudio` | Audio layer, Audio bin |
| Bản nhạc gắn với một mục chương trình (nhạc đệm, bài thu sẵn), có thể tự phát khi lên màn | Nhạc của mục | `PlanItemAudio` | Slide audio, Item soundtrack |
| Danh sách bản chờ phát sau bản đang phát ở lớp Âm thanh | Hàng chờ | `audioQueue`, `setAudioQueue` | Playlist, Up next |
| Giữ một media ở lớp nền hoặc lớp phủ qua mọi trang, độc lập với trang đang chiếu | Ghim (nền ghim) | `setLayerMedia`, `backgroundOverride` | Lock, Pin background |
| Hàng ô bấm nhanh ở đầu khung Media (media, trang chiếu, bài, Thao tác nhanh), phím `⌃1` đến `⌃9` | Bảng bấm nhanh (giao diện còn ghi "Hay dùng" tới TD.7 PR 2) | `QuickBoard`, `QuickItem`, `QuickBoardResolver` (`QuickMedia` là vỏ cũ, gỡ sau TD.7 PR 2) | Quick board, favorites, Quick bar |
| Cách bấm của một ô Bảng bấm nhanh (Phuoc 2027-01-02): Gói là cả màn hình (gỡ lớp hình ô không dùng, nhạc theo gói), Lối tắt chỉ đổi lớp của ô | Loại ô: Gói, Lối tắt | `QuickKind` (`.package`, `.shortcut`), `QuickItem.kind` | Bộ, Preset, Cue |
| Ảnh, video, âm thanh trong thư viện | Media | `MediaAsset` | Tài nguyên, asset |
| Các mốc chuyển trang của một bộ trình chiếu ghi theo một bản nhạc thu sẵn; phát bản nhạc thì trang tự chuyển đúng nhịp (TA.6, ĐC17) | Nhịp trang | `PageTimingTrack`, `PageTimingRecorder`, `PageTimingPlayer` | Timeline, cue track, auto-sync |
| Danh sách media có tên và thứ tự trong khung Media (thay "Nhóm" cũ), có Khi phát hết theo danh sách. Mỗi danh sách thuộc một ngăn (Nền, Clip, Lớp phủ, Âm thanh; `defaultLayer`) và chỉ hiện ở ngăn đó (Phuoc 2026-12-29) | Danh sách phát | `MediaPlaylist`, `PlaylistLayer`, `PlaylistEndBehavior` | Playlist, Nhóm, bin |
| Lớp mà một ảnh hoặc video thuộc về trong khung Media (mỗi media một ngăn: Nền, Clip, Lớp phủ); bấm thẻ là lên lớp đó | Ngăn | `MediaRole`, `MediaAssetInfo.role` | Loại, nhóm, category, đích (công tắc "Bấm để lên" cũ) |
| Nền do Hệ thống tự vẽ bằng shader, không cần tệp video (N7, ĐC9); một media loại video có tệp `.tcbg` | Nền chuyển động | `GeneratedBackground` | Shader, nền động, motion background, nền sinh |
| Nền chỉ của một trang chiếu, thay nền của mẫu trình bày; trang sau về nền mẫu (T1.29) | Nền riêng của trang | `Slide.background`, `SlideAttachment.ownBackground` | Nền trang riêng, nền tuỳ chỉnh |
| Khung tĩnh dựng ngoài màn cho thấy đầu ra sẽ ra sao nếu bấm một thẻ media hay thẻ Cảnh (`⌥` bấm, T1.28); LED không đổi | Xem thử | `PreviewChange`, `PreviewScene`, `SceneResolver.previewScene` | Preview thử, xem nháp |
| Một ô thông tin của màn hình nhắc (Tiêu đề, Giờ, Đếm ngược, Clip còn lại, Trang kế, Ghi chú) đặt ở chỗ riêng trong một Cảnh đầu ra (TB.7) | Khối màn nhắc | `StageBlockRegion`, `OutputLook.stageBlocks` | Widget màn nhắc, ô màn nhắc |
| Sáng, tương phản, bão hoà, cân trắng, xoay 180 độ của một Nguồn vào, chỉnh một lần, mọi đầu ra cùng thấy (N3a, ĐC11) | Chỉnh hình nguồn | `SourceAdjust`, `InputSource.adjust` | Bộ lọc nguồn (dễ lẫn Bộ lọc của vùng), color grading |
| Bấm vào chỗ trắng trong hình để Hệ thống tự cân trắng | Lấy trắng | `SourceAdjust.whiteBalance(sample:keeping:)` | Cân bằng trắng tự động, eyedropper |
| Làm tiếng chậm lại cho khớp môi với hình camera đến trễ | Trễ tiếng | `AudioDelayLine` | Audio delay, độ trễ âm |
| Dời tiếng của một clip sớm hay trễ so với hình, lưu theo clip | Lệch tiếng | `MediaAssetInfo.audioOffsetMilliseconds`, `AudioOffsetPlan` | Offset, A/V sync, độ lệch âm |
| Thời điểm đặt trong một clip để Hệ thống tự gửi lời nhắn lên màn hình nhắc, chạy Thao tác nhanh, sang trang hay sang mục kế (N3b, ĐC10) | Mốc | `MediaCue`, `MediaAssetInfo.cues` | Cue, marker, điểm đánh dấu (dễ lẫn mốc chương của bản ghi) |
| Toàn bộ dữ liệu người dùng trên đĩa | Thư viện | `Library` | Kho, database |
| Một bản Kinh Thánh | Bản dịch | `BibleTranslation` | Phiên bản (dễ nhầm) |
| Địa chỉ câu Kinh Thánh (Giăng 3:16) | Địa chỉ câu | `ScriptureReference` | Tham chiếu |
| Ô tìm mọi thứ bằng ⌘K | Bảng lệnh | `CommandPalette` | Spotlight |
| Một ô tìm cùng lúc media, bài hát, Kinh Thánh (cả lời câu), mẫu, bằng ⌘F; kết quả gom theo nhóm | Tìm mọi thứ | `EverythingSearch` | Tìm toàn cục, global search |
| Gói xuất kèm media để mang sang máy khác | Gói mang đi | `PortableBundle` | Export, archive |
| Ghi mốc giờ từng mục, từng lần lên màn | Nhật ký buổi nhóm | `ServiceLog` | Log |
| Khung của một buổi nhóm để tạo chương trình mới | Chương trình mẫu | `PlanTemplate` | Template, bản mẫu (không nhầm với Mẫu trình bày) |
| Tính năng nghe, chép và dịch lời nói khi đang nhóm | Phiên dịch trực tiếp | `LiveTranslation` | Dịch thuật, thông dịch AI |
| Dòng chữ lời nói hiện theo thời gian | Phụ đề | `Caption` | Sub, caption |
| Chữ nhận dạng được bằng ngôn ngữ người nói | Lời gốc | `Transcript` | Transcript, bản ghi |
| Danh sách cách dịch cố định cho thuật ngữ | Bảng thuật ngữ dịch | `Glossary` | Từ điển |
| Tự chốt phần lời gốc đã ổn định trong bản nháp nhận dạng, không chờ bộ nhận dạng chốt câu | Chốt sớm | `DraftStabilizer` | Ổn định nháp, chốt tạm |
| Tự đoán lời gốc là tiếng Việt hay tiếng Anh khi bộ nhận dạng không báo | Nhận ngôn ngữ | `LanguageGuesser` | Phát hiện ngôn ngữ, detect |
| Chữ của trang đang chiếu, trang kế, tên mục và ghi chú người giảng gửi kèm yêu cầu dịch để dịch đúng thuật ngữ | Bối cảnh trang chiếu | `SlideContext` | Ngữ cảnh slide |
| Bản dịch làm trước cho từng dòng của trang đang chiếu và trang kế; người giảng đọc đúng dòng thì hiện ngay, không gọi bộ dịch | Dịch sẵn | `SlidePhraseBook` | Dịch trước, bộ nhớ cụm |
| Gửi dòng phụ đề đã chốt vào nút CC của chính Zoom qua mã API phụ đề của cuộc họp | Phụ đề gốc của Zoom | `ZoomCaptionSender` | Phụ đề CC, phụ đề Zoom |
| Câu Kinh Thánh Hệ thống nghe được trong lời giảng và đưa lên màn điều khiển để người trực bấm; không bao giờ tự lên màn | Gợi ý câu | `ScriptureSuggestion` | Đề xuất câu, tự nhận câu |
| Nhận ra câu Kinh Thánh người giảng đọc nguyên văn mà không nói địa chỉ | Dò theo lời đọc | `VerseQuoteIndex` | Tìm theo nội dung, khớp câu |
| Bản dịch chuẩn bị trước cho các dòng của trang, dùng khi người giảng đọc đúng dòng đó | Dịch sẵn | `SlidePhraseBook` | Dịch trước, đoán trước |
| Một người trong phòng Zoom | Người dự | `ZoomParticipant` | Participant, thành viên |
| Một luồng hình Zoom nhận riêng (người nói, chia sẻ, khe, Sân khấu), đưa lên như một Nguồn vào | Luồng Zoom | `ZoomFeed` | Zoom feed, stream |
| Chỗ cố định để gán một người dự lên màn | Khe | `ZoomFeed.slot`, `ZoomSlotAssignments` | Slot, ô |
| Tiến trình phụ nạp Zoom SDK, vào phòng như một người dự "Oneway Studio" | Cầu nối Zoom | `ZoomBridge`, vai `ZoomBridgeRole` (Chính, lưới) | Bot, helper |
| Cầu nối chỉ gửi một luồng hình vào phòng (camera, trang chiếu), không nghe, không nói, không nhận hình | Cầu nối gửi | `ZoomBridgeRole.send` | Người dự phụ gửi hình |
| Danh sách tối đa ba luồng hình Hệ thống gửi vào phòng Zoom, mỗi luồng một người dự | Đội hình gửi | `ZoomSendLineup` | Danh sách luồng gửi Zoom |
| Bỏ phông sau người trong hình camera để người đứng trên trang chiếu hay nền | Tách nền | `InputCutout`, `cutout` | Xoá phông, người không phông |
| Số luồng hình một Cầu nối nhận được cùng lúc theo cỡ | Ngân sách luồng | `ZoomStreamBudget` | Quota, giới hạn SDK |
| Vùng do Hệ thống tự xếp các khung người dự, có chuyển động | Sân khấu | `Stage` (`StageState`, `StageLayoutSolver`, `StageTransition`), nguồn `zoom-stage` | Gallery view, canvas |
| Ô chứa hình một người dự (hay một màn chia sẻ) trên Sân khấu, giữ danh tính qua mọi lần đổi bố cục | Khung người | `StageTileID`, `StageTarget`, `StageVisual` | Tile, ô |
| Bố cục chia đều mọi người, tối đa 25 ô một trang | Lưới | `StageLayoutKind.grid` | Gallery |
| Người được phóng lớn trên Sân khấu | Tiêu điểm | `spotlight`, `StageState.spotlit` | Spotlight, pin |
| Người Zoom đặt lên khung lớn cho mọi người trong phòng Zoom (lệnh của chủ phòng, không đổi LED) | Tiêu điểm phòng Zoom | `roomSpotlight`, `ZoomRoomSpotlight` | Spotlight for everyone, Tiêu điểm Zoom |
| Một người lớn, người còn lại thành một hàng nhỏ | Tiêu điểm kèm dải | `StageLayoutKind.spotlightStrip`, cạnh `StageStripEdge` | Filmstrip |
| Giữ nguyên các khung đang lên LED khi người vào, ra phòng | Khoá sân khấu | `StageState.lock()` | Freeze, ghim |
| Nhịp chuyển của Sân khấu: Cắt ngay, Nhanh, Mượt, Chậm | Nhịp chuyển | `StagePace` | Speed, tốc độ hiệu ứng |
| Cách xếp đã lưu có tên | Bố cục sân khấu | `StagePreset` | Preset, layout |
| Cửa sổ dán văn bản để Hệ thống chia trang lời bài hát (và sắp song ngữ bằng AI), dựng chương trình | Trợ lý soạn | `ComposeAssistant` | Trình soạn AI, wizard |
| Kết quả của Trợ lý soạn, chưa ghi vào thư viện cho tới khi bấm Áp dụng | Bản nháp của Trợ lý soạn | `LyricsDraft`, `PlanDraft` | Bản tạm, preview |
| Chế độ của cửa sổ Soạn thảo để gõ, dán, chia trang, xếp thứ tự hát (T1.32) | Chế độ Lời (bộ Nội dung: Soạn nhanh) | `EditorMode.lyrics` | Phóng to ô soạn, chế độ chữ |
| Chế độ của cửa sổ Soạn thảo để chỉnh kiểu chữ, vị trí, nền, hành động của trang (T1.32) | Chế độ Thiết kế | `EditorMode.design` | Chế độ trình bày, layout |
| Cho Claude (hay khách MCP khác) trên chính máy này tìm bài, soạn chương trình, đưa lên Xem trước qua máy chủ MCP không mạng (TY.1) | Kết nối Claude | `AgentLink`, `AgentSession`, cầu `trinhchieu-mcp` | Plugin AI, API cho AI |
| Một trong bốn phạm vi Claude được làm: Đọc, Soạn, Xem trước, Lên Màn LED | Quyền của Claude | `AgentToolGroup` | Scope |
| Công tắc của một bài hát: bật thì trang có dòng `//` chiếu lời chính và lời dịch, tắt thì chỉ chiếu lời chính | Song ngữ (công tắc) | `Presentation.translationHidden` (ngược nghĩa: `true` là tắt) | Đơn ngữ/song ngữ mode, bilingual flag |
| Thiết bị Core Audio phát tiếng của video và lớp Âm thanh (Wing qua USB, loa), nhận theo `uniqueID` | Thiết bị âm thanh | `AudioOutputDevice`, giữ vai bằng `AudioOutputGuard` | Sound card, loa ngoài |
| Hai kênh liền nhau của thiết bị âm thanh mang trái, phải (ví dụ Wing USB 25–26), ghi từ 1 trên giao diện | Cặp kênh | `ChannelPair` (`first` đếm từ 0) | Channel pair, output channels |
| Chỗ duy nhất nghe cắm, rút thiết bị ngoại vi, gộp sự kiện dồn dập trong 500 ms | (không hiện trên giao diện) | `DeviceWatcher` | Device monitor |
| Một việc gán được vào phím, nút cứng hay remote (xoá lớp, sang trang, chạy Thao tác nhanh) | Hành động điều khiển (khác Hành động theo trang, theo mục) | `ControlAction` | Action, lệnh (lệnh là `ShowCommand`) |
| Tổ hợp phím gán cho một hành động | Phím tắt | `KeyChord`, `ControlBinding`, `KeyBindingSet` | Hotkey, phím nóng |
| Nút trên bàn MIDI (hay bàn trộn gửi MIDI) gán cho một hành động | Nút MIDI | `MIDITrigger`, `ControlTrigger.midi` | MIDI mapping, phím MIDI |
| Lệnh điều khiển gửi qua mạng theo bảng địa chỉ `/trinhchieu/…` | Lệnh OSC | `OSCMessage`, `OSCAddressMap` | Open Sound Control (chỉ dùng chữ OSC) |
| Thiết bị nhận lệnh từ Hệ thống (máy chiếu, bàn trộn, bàn đèn) | Thiết bị ngoài | `ExternalDevice` | External device, thiết bị phụ |
| Camera quay, ngẩng, phóng điều khiển được qua mạng (VISCA) | Camera PTZ | `ExternalDevice` với `link` `.visca`, `VISCACommand` | Camera robot, camera xoay |
| Một góc máy đã lưu của camera PTZ, gọi lại một chạm | Vị trí nhớ | `PTZPreset` | Preset (trên giao diện tiếng Việt), điểm nhớ |
| Một lệnh gửi tới thiết bị ngoài | Lệnh ra thiết bị | `DeviceCommand`, `SlideAction.sendDeviceCommand` | Device command, lệnh thiết bị |
| Tin Hệ thống phát ra khi trang, mục, lớp đổi | Sự kiện phát ra | `ShowEvent`, `ShowEventDeriver` | Event, webhook |
| Kéo bốn góc hình của một màn đầu ra để bù máy chiếu đặt lệch | Kéo góc | `OutputWarp.corners`, `OutputWarp.homography` | Keystone, warp, corner pin |
| Che bớt mép của một màn đầu ra | Che mép | `OutputWarp.edgeMask` | Edge mask, crop đầu ra |
| Che mép cộng các ô che chữ nhật trên một màn đầu ra | Mặt nạ đầu ra | `OutputWarp.blocks`, `OutputWarp.feather` | Output mask, mask đầu ra |
| Trang web trên điện thoại để điều khiển buổi nhóm trong mạng nội bộ | Điều khiển từ xa | `ControlWeb`, `ControlWebRouter`, `RemoteHub` | Remote, tay điều khiển |
| Điện thoại, máy tính bảng đã được cho điều khiển | Thiết bị đã ghép | `RemoteDevice` | Client, người dùng |
| Mã 6 số để ghép thiết bị | Mã ghép | `PairingCode` | PIN, mã OTP |
| Quyền của thiết bị đã ghép: chỉ sang trang, hoặc điều khiển đầy đủ | Chỉ sang trang, Điều khiển đầy đủ | `RemoteRole.advance`, `RemoteRole.operator` | Vai trò, cấp quyền |
| Máy đang điều khiển buổi nhóm, phát cảnh cho các máy khác | Máy chủ | `NodeHub`, `masterID` | Server, master |
| Máy Mac nhận cảnh từ máy chủ và tự dựng hình ra màn của nó | Máy con | `Node` | Nút trình chiếu, client, slave |
| Cách chạy của ứng dụng trên máy con | Chế độ máy con | `AppMode.node` | Node mode |
| Cách chạy thường của ứng dụng: có thư viện, soạn, điều khiển buổi nhóm | Chế độ đầy đủ | `AppMode.full` | Chế độ chính, full mode |
| Việc nối một máy con với máy chủ bằng mã 6 số | Ghép máy con | `NodeRegistry` | Pair |
| Danh sách media và phông máy con cần có | Danh sách cần có | `MediaManifest` | Manifest |
| Tiếng chung của buổi nhóm (đường ra của bàn trộn hay card tiếng) máy chủ gửi cho máy con phát (TM.15) | Tiếng chương trình | `NodeProgramAudio` | Tiếng Wing, program audio, audio feed |
| Lựa chọn máy con phát tiếng gì: tắt, tự phát tiếng video và nhạc nền, hay nhận Tiếng chương trình | Tiếng trên máy con | `NodeAudioSource` (`off`, `local`, `program`) | Nguồn âm thanh, audio source |
| Máy con ở nơi khác, nối về máy chủ qua VPN (TM.14) | Đường xa | `NodeLink.far` | Remote node, WAN |
| Mức tốc độ hình máy chủ gửi tới một máy con đường xa: tự động hay có trần (TM.17) | Hình gửi đi | `NodeFarRateSetting` | Bitrate, chất lượng stream |
| Các địa chỉ VPN mà máy chủ cho máy con nối vào (TM.14) | Dải địa chỉ VPN | `RemoteRange` | Subnet, CIDR |
| Máy con đường xa trình mọi thứ chậm hơn máy chủ chừng nào, để hình, tiếng, phụ đề đi cùng nhau (TM.16) | Độ trễ phát | `NodePlayout` | Delay, buffer, latency |
| Phòng nhóm ở nơi khác, xem hình và nghe tiếng của hội trường chính qua máy con đường xa (TM.18) | Phòng phụ | `NodeRemoteReadiness` | Remote room, overflow room |
| Ảnh hay video máy con đường xa hiện khi mất liên lạc đủ lâu (TM.18) | Trang chờ | `NodeHoldingPage` | Standby, holding slide |
| Bản nén riêng của một Nguồn vào cho máy con đường xa, tới 1080p, tốc độ theo đường truyền (TM.17) | Hồ sơ đường xa | `NodeInputProfile.far` | Profile far, luồng phụ |
| Nguồn vào lớn nhất trên màn máy con đường xa, được giữ hình trước khi đường yếu; các nguồn còn lại là nguồn phụ (TM.17) | Nguồn chính | `NodeFarGrant.isMain` | Main source, primary |
| Danh sách sự cố của phòng phụ trong một buổi nhóm (TM.18) | Nhật ký phòng phụ | `NodeServiceJournal` | Log, history |
| Máy đang điều khiển buổi nhóm khi có cặp dự phòng (TM.11) | Máy chính | (vẫn là máy chủ, `NodeHub`) | Primary, master |
| Máy con giữ sẵn thư viện, trạng thái để điều khiển thay (TM.11) | Máy dự phòng | `Standby` | Backup, slave, failover |
| Việc máy dự phòng trở thành máy điều khiển (TM.11) | Nhận điều khiển | `Takeover` | Failover |
| Việc chủ động giao quyền sang máy kia (TM.11) | Chuyển quyền điều khiển | `Handover` | Switchover |
| Số thứ tự của lần cầm quyền (TM.11) | (không hiện) | `term` | |
| Một thiết bị đèn đã gán địa chỉ | Đèn | `Fixture` | Fixture, thiết bị |
| Mô tả một mẫu đèn của hãng: có những kênh nào | Loại đèn | `FixtureProfile` | Fixture type, thư viện đèn |
| Một cách bố trí kênh của loại đèn (7 kênh, 14 kênh) | Chế độ kênh | `FixtureMode` | Mode, personality |
| Một đường tín hiệu DMX 512 kênh | Đường DMX | `DMXUniverse` (số đường trong `DMXAddress.universe`) | Universe, vũ trụ |
| Toàn bộ đèn của một địa điểm kèm địa chỉ và đường xuất | Giàn đèn | `LightRig` | Patch, sơ đồ đấu nối |
| Tập đèn có tên và thứ tự | Nhóm đèn | `FixtureGroup` | Group |
| Thứ chỉnh được của đèn (độ sáng, màu, pan…) | Thuộc tính | `LightAttribute` | Parameter, kênh (kênh là của DMX) |
| Nơi đặt giá trị cho đèn đang chọn trước khi lưu (hoãn ở bản gọn) | Bàn chỉnh đèn | `LightProgrammer` | Programmer, bộ lập trình |
| Bộ giá trị có tên của Màu, Vị trí hoặc Chùm, cảnh tham chiếu tới (hoãn ở bản gọn) | Mẫu đèn | `LightPreset` | Preset, palette |
| Trạng thái đèn đã lưu, bấm là chạy ("Cảnh" đứng riêng vẫn là Cảnh đầu ra) | Cảnh đèn | `LightScene` | Scene, look, cue |
| Cảnh đèn thay cảnh nền trước bằng mờ chéo; luôn có tối đa một cảnh nền | Cảnh đèn nền | `LightScene.Stacking.base` | Base look |
| Cảnh đèn chồng lên cảnh nền, nhả ra là về như cũ | Cảnh đèn chồng | `LightScene.Stacking.overlay` | Layer, overlay |
| Cho một Cảnh đèn chồng mờ dần rồi thôi tác động | Nhả | `release` | Release, off |
| Hành động của trang, mục hay Thao tác nhanh chạy một Cảnh đèn (TL.8) | Chạy Cảnh đèn | `SlideAction.runLightScene` | Light cue |
| Hành động nhả một Cảnh đèn chồng (TL.8) | Nhả Cảnh đèn chồng | `SlideAction.releaseLightScene` | Release cue |
| Nơi trình chiếu giao lệnh đèn; trình chiếu chỉ biết giao thức này (TL.8) | Nơi nhận đèn | `LightingSink` | Light output |
| Tỉ lệ trắng ấm và trắng lạnh của đèn hai màu, 0 ấm, 0,5 trung tính, 1 lạnh | Sắc trắng | `LightTone.white(balance:)` | Nhiệt độ màu, CCT |
| Cho đèn thật chạy thử cảnh đang soạn, chưa lưu | Xem thử trên đèn | `preview` | Preview, live preview |
| Dây cắm cổng USB của Mac, có chip, đưa DMX ra đèn | Dây USB-DMX | `DMXCable` | Dongle, interface |
| Cho từng đèn sáng lần lượt từng màu để kiểm địa chỉ và dây | Thử kênh | `ChannelTest` | Channel check |
| Dãy Cảnh đèn có thứ tự, bấm Kế tiếp để đi (hoãn ở bản gọn) | Chuỗi đèn | `LightCueList` | Cue list, sequence |
| Một dòng của Chuỗi đèn | Bước | `LightCue` | Cue |
| Chuyển động lặp của thuộc tính (đuổi, sóng, xoay tròn) | Hiệu ứng đèn | `LightEffect` | Effect, chase, FX |
| Mức nhân độ sáng của mọi đèn | Cần tổng | `grandMaster` | Grand master |
| Đưa mọi đèn sân khấu về tối, bấm lại là về như cũ | Tắt đèn | `blackout` | Blackout, B.O. |
| Soạn và lưu mà không đổi đèn thật | Soạn không ra đèn | `isBlind` | Blind |
| Bộ chuyển tín hiệu mạng sang DMX | Bộ chuyển DMX | `DMXNode` | Node, gateway |
| Hình vẽ 2D vị trí đèn, tô màu đang ra | Sơ đồ sân khấu | `StagePlot` | Visualizer, layout (không nhầm Sân khấu của Zoom) |
| Cửa sổ xem tình trạng thiết bị, kết nối, sức khoẻ máy và dòng thời gian của buổi (TR.9) | Bảng Tình trạng | `HealthBoard` | Dashboard, Status, bảng trạng thái |
| Sổ ghi sự kiện có mã `<module>-<số>`, lưu tệp theo ngày (TR.9) | Sổ sự kiện | `EventJournal` | Log, nhật ký lỗi (khác Nhật ký buổi nhóm và nhật ký sự cố) |
| Mã của một sự kiện, ví dụ `audio-012`; nghĩa ở `docs/ma-su-kien.md` | Mã sự kiện | `EventCode` | Error code |
| Thiết bị rớt rồi có lại nhiều lần trong thời gian ngắn | Chập chờn | `flapping` | Flapping, nhấp nháy |

## Phân biệt các từ dễ nhầm

- **Phiên bản phần mềm** (1.2.0) khác **phiên bản định dạng tệp** (`schemaVersion`) khác **bản dịch** Kinh Thánh. Không gọi bản dịch là "phiên bản".
- **Đầu ra** là đích (một màn hình cụ thể). **Màn hình nhắc** là một loại nội dung có thể gửi tới một đầu ra.
- **Mẫu trình bày** là hình thức. **Bộ trình chiếu** là nội dung. Đổi mẫu không sửa nội dung.

## Thuật ngữ tôn giáo (Tin Lành)

| Dùng | Không dùng |
| --- | --- |
| Hội Thánh | Giáo hội |
| Buổi nhóm, nhóm thờ phượng | Thánh lễ |
| Mục sư, Truyền đạo | Linh mục, Cha |
| Chúa Nhật | Chủ nhật (trong ngữ cảnh Hội Thánh) |
| Thánh ca, Thi thiên | Thánh vịnh |
| Kinh Thánh | Thánh Kinh (trừ khi trích tên riêng) |
| Lời cầu nguyện | Kinh nguyện |

## Tên tiếng Anh trên giao diện (TQ.1)

Giao diện tiếng Anh (Phuoc chọn 2026-12-24, `plans/giai-doan-8/TQ.1-giao-dien-anh-viet.md`) dùng đúng một tên cho mỗi khái niệm, theo cách gọi quen của phần mềm trình chiếu nhà thờ. Từ Tin Lành: Church, service, Pastor, hymn, sermon, Scripture; không dùng Mass, Priest, homily, liturgy. Viết hoa kiểu câu như macOS ("Service plan", không "Service Plan").

| Tên trên giao diện (Việt) | Tên tiếng Anh |
| --- | --- |
| Bộ trình chiếu | Presentation |
| Trang chiếu | Slide |
| Đoạn | Group |
| Thứ tự hát | Arrangement |
| Kệ Bài hát, Kệ Nội dung | Songs shelf, Content shelf |
| Chương trình buổi nhóm | Service plan |
| Mục | Item |
| Mẫu trình bày | Theme |
| Ô mẫu | Theme slot |
| Đầu ra | Output |
| Khung vẽ | Canvas |
| Cảnh đầu ra | Output look |
| Cảnh đi kèm | Attached look |
| Vùng | Region |
| Vùng xem chính, Phần khuất | Main viewing area, Hidden zone |
| Thành phần | Component |
| Mảng màu | Color fill |
| Bộ lọc | Filters |
| Cửa sổ phát | Broadcast window |
| Camera ảo | Virtual camera |
| Hình chia sẻ | Shared output |
| Màn hình nhắc | Stage display |
| Màn LED | LED wall |
| Nguồn vào | Input |
| Nguồn Zoom | Zoom source |
| Lớp | Layer |
| Lớp phủ | Overlay |
| Nền | Background |
| Xem trước | Preview |
| Lên màn | Go live |
| Màn đen | Black |
| Xoá chữ | Clear text |
| Máy con | Node |
| Cầu nối (Zoom) | Bridge |
| Phiên dịch | Interpretation |
| Hội Thánh, buổi nhóm, Mục sư, thánh ca, bài giảng | Church, service, Pastor, hymn, sermon |
| Cảnh | Look |
| Cảnh đèn | Light cue |
| Bảng bấm nhanh | Quick board |
| Gói (ô) | Package |
| Lối tắt | Shortcut |
| Loại ô | Cell type |
| Thao tác nhanh | Quick action |
| Nền chuyển động | Motion background |
| Ngăn (khung Media) | Bin |
| Danh sách phát | Playlist |
| Mốc (của clip) | Marker |
| Vòng trước giờ nhóm | Pre-service loop |
| Đồng hồ | Timers |
| Tập dượt | Rehearsal |
| Khoá khi đang nhóm | Lock during the service |
| Bảng Sân khấu, Sân khấu Zoom | Stage board, Zoom Stage |
| Dải Zoom | Zoom strip |
| Mẫu chữ khi chiếu | Live text style |
| Hiệu ứng chữ | Text transition |
| Soạn thảo | Editor |
| Lời (chế độ Soạn thảo) | Lyrics |
| Soạn nhanh | Quick text |
| Thiết kế (chế độ Soạn thảo) | Design |
| Thư viện | Library |

