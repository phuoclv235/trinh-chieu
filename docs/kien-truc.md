# Kiến trúc

Bản tóm tắt kỹ thuật của kế hoạch đã duyệt (2026-11-26). Bản đầy đủ có phân tích phương án: [Kế hoạch kiến trúc phần mềm trình chiếu macOS](https://claude.ai/artifact/AdLpn5X4dR9YjvBy6C2mYu). Tệp này là **hợp đồng**: code phải theo đúng ranh giới ở đây. Muốn đổi ranh giới thì sửa tệp này trong cùng PR và nêu trong mô tả PR.

## 1. Quyết định đã chốt

| Chủ đề | Quyết định |
| --- | --- |
| Ngôn ngữ | Swift 6, bật strict concurrency ở mọi target |
| Nền tảng | macOS 15 trở lên, chỉ Apple Silicon (`arm64`) |
| Giao diện | SwiftUI cho khung, thanh bên, bảng thuộc tính, cài đặt. AppKit cho lưới trang chiếu (`NSCollectionView`), khung soạn trang, sau này là trình soạn bố cục LED và dòng thời gian |
| Dựng hình | Bộ trộn lớp tự viết trên Metal. Mỗi đầu ra một `CAMetalLayer` và một `CAMetalDisplayLink` riêng. Màu 8 bit sRGB, định dạng `bgra8Unorm`, trộn trong không gian gamma |
| Chữ | Core Text vẽ ra bitmap rồi đưa lên texture; viền, bóng, nền chữ làm bằng shader |
| Video | `AVPlayer` + `AVPlayerItemVideoOutput` (IOSurface) + `CVMetalTextureCache`. Tệp lạ chuyển mã lúc nhập (giai đoạn sau) |
| Âm thanh giai đoạn 1 | Âm thanh của media phát qua `AVPlayer.audioOutputDeviceUniqueID` (chọn thiết bị trong Cài đặt). Lõi âm thanh riêng (`AudioEngine`) để giai đoạn 3 |
| Lưu trữ | Tệp JSON trong thư mục thư viện + chỉ mục SQLite FTS5 dựng lại được. Chi tiết: `docs/dinh-dang-tep.md` |
| Tiến trình | Một tiến trình ở giai đoạn 0 đến 7. Ranh giới giao diện và lõi là lệnh và ảnh chụp trạng thái tuần tự hoá được, để giai đoạn 8 tách tiến trình mà không viết lại |
| Phân phối | Ngoài App Store, Developer ID, notarize |

## 2. Bốn tầng và quy tắc phụ thuộc

```
Tầng điều khiển   App (SwiftUI/AppKit), sau này: ControlServer, plugin, AI
        │ ShowCommand            ▲ ShowState (ảnh chụp)
        ▼                        │
Lõi điều phối     ShowController (CoreModel)
        │ RenderScene / StageScene
        ▼
Lõi thời gian thực RenderEngine (Metal), sau này AudioEngine
        ▲
Dịch vụ, dữ liệu  LibraryStore, LibraryIndex, Scripture, Importers
```

Quy tắc bắt buộc:

1. **Giao diện không gọi thẳng `RenderEngine`.** Mọi thao tác trực tiếp là một `ShowCommand` gửi tới `ShowController.send(_:)`. Giao diện chỉ đọc `ShowState`.
2. **`RenderEngine` không biết thư viện, bài hát, Kinh Thánh.** Nó chỉ nhận `RenderScene` (giá trị thuần mô tả cái cần vẽ) và trả khung hình. Mọi việc "nội dung này trông ra sao" do `SceneResolver` trong `CoreModel` làm.
3. **`TrinhChieuCore` không import AppKit, SwiftUI, Metal, AVFoundation, CoreText.** Nó phải build và test được trên Linux. Ngoại lệ duy nhất là mã đặt sau `#if canImport(...)` cho tiện ích không bắt buộc.
4. Lệnh và trạng thái là `Codable` và `Sendable`, tên lệnh ổn định (dùng cho remote và nhật ký về sau). Đổi tên một case là thay đổi phá vỡ: cần ghi trong mô tả PR.

## 3. Bản đồ module

Tra theo triệu chứng, mã nhật ký và danh sách mọi tệp: `docs/ban-do-ma.md` và `CLAUDE.md` trong từng module. Mục này giữ bảng target và phụ thuộc.

| Đường dẫn | Target | Chạy trên | Nội dung |
| --- | --- | --- | --- |
| `Packages/TrinhChieuCore` | `VietText` | Linux, Mac | Gộp dấu tiếng Việt, chuẩn hoá Unicode, so khớp không dấu |
| | `CoreModel` | Linux, Mac | Mô hình dữ liệu (`Presentation`, `Theme`, `ServicePlan`...), `ShowCommand`, `ShowState`, `ShowController`, `SceneResolver`, `RenderScene`, mã hoá tệp và migration; phép soạn thuần trong `Editing/`: khung vẽ trang (`CanvasSnapping`), sửa bài trình chiếu, soạn Cảnh đầu ra (`LookEditing`: dời, đổi cỡ, hút, căn, thứ tự, nhân bản, kiểm tra bố cục `LookIssue`), bộ đang lên màn (`ShowState.presentationsOnAir`), quy tắc một bộ một phiên soạn (`EditorSessions`); hành động và phím tắt gán được trong `Control/` (`ControlAction`: việc gán được vào phím, remote web, sau này MIDI và Stream Deck, tên `type` trong JSON là hợp đồng như `ShowCommand`; `KeyChord`, `KeyBindingSet` chỉ lưu phần khác mặc định, `KeyBindingDefaults` chép bảng `LiveKeyMap`, `KeyBindingResolver`, `KeyBindingConflicts`) |
| | `Scripture` | Linux, Mac | Danh mục sách, phân tích địa chỉ câu, kho bản dịch (SQLite), chia câu thành trang |
| | `LibraryIndex` | Linux, Mac | Chỉ mục SQLite FTS5, tìm kiếm |
| | `LibraryStore` | Linux, Mac | Đọc ghi thư mục thư viện, theo dõi thay đổi, sao lưu, gói mang đi, bản nháp khi sửa bộ đang lên màn (`DraftStore`, `.cache/drafts/`), sổ trạng thái buổi nhóm để mở lại sau crash (`ShowJournal`, TR.2) |
| | `Importers` | Linux, Mac | Văn bản lời bài hát, OpenLyrics, OSIS, USFM, Zefania |
| | `LiveCaption` | Linux, Mac | Phiên dịch trực tiếp, phần thuần: mô hình lời gốc và phụ đề, ghép và tách dòng phụ đề (`CaptionComposer`), gom đoạn lời gốc thành câu để dịch (`SentenceAssembler`), lời nhắc chung cho bộ dịch (`TranslationPrompt`) và làm sạch, kiểm kết quả dịch (`TranslationOutput`), phiên phụ đề nối mọi thứ từ lời gốc tới khung (`CaptionSession`, hàng dịch giữ thứ tự câu, hết giờ, dồn ứ, sức khoẻ), bảng thuật ngữ dịch, nhận địa chỉ câu trong lời nói, định tuyến dịch máy hay lấy Kinh Thánh, giao thức cho bộ nhận dạng và bộ dịch; bộ dịch `ClaudeTranslator` gọi API Messages của Anthropic qua `HTTPTransport` (`URLSession`, khoá qua `SecretProviding`), kèm công cụ thử tay `translate-probe`; gợi ý câu Kinh Thánh khi nghe giảng ở `Suggestion/` (`ScriptureSuggester`: địa chỉ nói rõ, nối tiếp "câu 17", dò câu đọc nguyên văn bằng `VerseQuoteIndex` trong bộ nhớ; không phát lệnh trình chiếu nào) |
| | `LocalWeb` | Linux, Mac | Máy chủ web nội bộ, phần không đụng mạng, dùng chung cho trang phụ đề và remote web (giai đoạn 5, X1): bộ đọc yêu cầu HTTP/1.1 nạp dần, nhận thân có trần khi được phép (`HTTPRequestParser`), hằng số tầng mạng (`ConnectionPolicy`), chọn địa chỉ cho mã QR (`JoinInfo`), luồng SSE chung (`SSEFanout`: số thứ tự, nối lại bằng `Last-Event-ID`, người nghe chậm nhận một `resync`, sự kiện cuối, dòng giữ kết nối). Target lá, chỉ Foundation |
| | `CaptionWeb` | Linux, Mac | Trang phụ đề trên điện thoại (TP.7), phần không đụng mạng: hub phát phụ đề (`CaptionBroadcastHub`: so ảnh chụp khung theo id dòng, sự kiện SSE `line`, `revise`, `status`, `resync`, nối lại bằng `Last-Event-ID`, trần người xem và hàng đợi), bảng đường cố định chỉ đọc (`CaptionWebRouter`), ba tệp trang ở `Resources/phone`; xuất lại `LocalWeb` (`@_exported`) để mã cũ không đổi. Giao thức: `docs/giao-thuc-phu-de-web.md` |
| | `AudienceWeb` | Linux, Mac | Trang hội chúng (TI.1), phần không đụng mạng: dựng trạng thái công khai từ trang đang lên Màn LED (`AudienceStateBuilder`: không ghi chú trang, không chữ Màn hình nhắc, tập dượt thì trống), bộ phát SSE có gộp 150 ms trên `SSEFanout` (`AudienceHub`), bảng đường chỉ đọc dưới `/live/` (`AudienceRouter`), ba tệp trang ở `Resources/audience`. Giao thức: `docs/giao-thuc-trang-hoi-chung.md` |
| | `SemanticSearch` | Linux, Mac | Tìm theo nghĩa (TA.5 PR 2): giao thức bộ nhúng `TextEmbedding`, bộ nhúng băm tất định `HashingEmbedding`, kho vectơ `EmbeddingStore` (bộ đệm `.cache/embeddings/*.tcvec`, lượng tử `Int8`, tìm vét cạn), trộn thứ hạng `RankFusion`. Chỉ phụ thuộc `VietText`; `LibraryStore` dùng nó để dựng kho và trộn nhóm "Gần nghĩa" |
| | `ControlWeb` | Linux, Mac | Điều khiển từ xa bằng trang web (giai đoạn 5, X2), phần không đụng mạng: ghép thiết bị bằng mã 6 số (`PairingRegistry`: mã dùng một lần 2 phút, chặn dò mã, tối đa 8 thiết bị, mã thiết bị 32 byte), quyền `RemoteRole` (Chỉ sang trang, Điều khiển đầy đủ; lọc theo `ControlAction.isRemoteSafe`), giữ trong mạng nội bộ (`PeerPolicy`: địa chỉ, `Host`, `Origin`), chống bấm đúp và giới hạn tốc độ (`RemoteCommandLedger`), trạng thái đẩy về theo quyền (`RemoteStateBuilder`, `RemoteHub` mỗi quyền một `SSEFanout`), bảng đường `/remote/…` (`ControlWebRouter`, chạy hành động qua hàm ứng dụng truyền vào). Giao thức: `docs/giao-thuc-remote-web.md` |
| | `AgentLink` | Linux, Mac | Kết nối Claude (TY.1), máy chủ MCP không qua mạng, phần thuần: JSON-RPC từng dòng, bắt tay MCP (`2025-11-25`, `2025-06-18`, `2025-03-26`) và đời `2026-07-28` (`AgentSession`), danh mục 15 công cụ có lược đồ chặt (`AgentToolCatalog`, `AgentShape`), nhóm quyền Đọc, Soạn, Xem trước, Lên Màn LED (tắt sẵn), Khoá chặn mọi việc trừ đọc, hạn mức, dòng mã của ổ cắm (`AgentHello`). Máy nghe ổ cắm Unix `AgentSocketServer` (thư mục 0700, ổ cắm và mã 0600, kiểm người nối cùng người dùng). Ứng dụng cài đặt `AgentToolHost`. Target lá, chỉ Foundation. Giao thức: `docs/giao-thuc-ket-noi-claude.md` |
| | `AgentRelay` (công cụ `trinhchieu-mcp`) | Linux, Mac | Cầu stdio ↔ ổ cắm Unix mà Claude Desktop, Claude Code chạy; đóng gói vào `Contents/Helpers` của ứng dụng |
| | `AgentLibrary` | Linux, Mac | Công cụ thư viện của Kết nối Claude (TY.1 PR 2): tìm, đọc bài, Kinh Thánh, liệt kê, tạo chương trình, thêm, dời, gỡ mục, tạo bài từ lời dán. Không xoá, không sửa bài đã có |
| | `ControlLink` | Linux, Mac | Điều khiển ngoài (N11, ĐC14), phần thuần: tách tin MIDI thành lần nhấn (`MIDIParser`, `MIDIPressDetector`), mã OSC 1.0 (`OSCCodec`), bảng địa chỉ cố định `/trinhchieu/…` (`OSCAddressMap`), luật nhận OSC (`OSCInboundPolicy`). Tầng CoreMIDI, UDP ở `App/TrinhChieu/Control` (N11.3). Giao thức: `docs/giao-thuc-osc.md` |
| | `NodeSync` | Linux, Mac | Máy con trình chiếu đồng bộ (giai đoạn 2b, TM.1 đến TM.4), phần không đụng mạng: kiểu giao thức và mã hoá JSON chung (`NodeCoding`, `NodeEventName`, `NodeSceneEnvelope`, `NodeAssignment`, `NodeReport`), ước lượng độ lệch đồng hồ kiểu NTP (`ClockEstimator`), cổng nhận cảnh phía máy con (`NodeSceneGate`: thứ tự theo `epoch`, `revision`, cảnh hỏng, thay lớp thiếu media), nhịp nối lại và sức khoẻ đường nối (`NodeReconnectPolicy`, `NodeLinkHealth`); đọc luồng SSE bằng `SSEParser` của `LocalWeb`. Phía máy chủ (TM.2): ghép máy con bằng mã 6 số và mã thiết bị (`NodeRegistry`, lưu Keychain bằng `NodeRegistryArchive`), phát cảnh theo Đầu ra đích được gán qua một `SSEFanout` mỗi máy con và bảng tình trạng, cảnh báo (`NodeHub`, `NodeStatus`, `NodeWarning`), bảng đường `/node/…` (`NodeRouter`, hợp đồng ở `docs/giao-thuc-may-con.md`). Media (TM.3): Danh sách cần có (`MediaManifest`, dựng bằng `MediaManifestBuilder`, phát qua `NodeHub.setManifest`), kế hoạch tải nối tiếp và dọn bộ đệm (`MediaSyncPlanner`), bộ đệm trên đĩa của máy con (`NodeMediaStore`: tệp `.part`, đổi tên khi đủ, chỉ mục ghi nguyên tử, dựng lại khi hỏng; cùng `StandbyLibraryStore`, `StandbyStateStore` của máy dự phòng (TM.11) là phần đụng đĩa của target), cách trả `GET /node/media/<MediaID>` có `Range` (`NodeMediaResponse`, đọc tiêu đề bằng `HTTPRange` của `LocalWeb`). Phía máy con (TM.4): máy trạng thái `NodeClient` (sự kiện vào, việc cần làm ra; tầng ứng dụng chỉ thực hiện `NodeClientEffect` bằng `URLSession`, Bonjour) và mô phỏng tất định `NodeSimulation` (máy chủ thật trong bộ nhớ, nhiều máy con, mạng giả). Phía máy chủ trong ứng dụng (TM.5): phục vụ một kết nối `/node/…` (`NodeConnection`: luồng SSE, tệp media theo khúc ở hàng đợi riêng, bộ hãm khi LIVE), chính sách (`NodeBonjour`, `NodeWarningGate`, `NodeManifestSources`) và câu chữ (`NodeHostText`, `NodeRow`); tầng mạng ở `App/TrinhChieu/Web/LocalWebHost.swift` (một `LocalWebServer` cho cả remote và máy con, đường `/node/…` gắn qua `RemoteConnection.Takeover` của `ControlWeb`) và `App/TrinhChieu/Nodes`. Chế độ máy con (TM.6): chép media qua `NodeMediaSyncer` (actor, tầng ứng dụng cấp `NodeMediaTransport`), chia màn và câu chữ (`NodeScreenPlan`, `NodeModeText`); tầng ứng dụng ở `App/TrinhChieu/NodeMode` (Bonjour `NWBrowser`, `URLSession`, lõi dựng hình và `OutputRouter` riêng; `AppEnvironment.start()` không chạy ở chế độ này). Không dùng `ControlWeb`: lọc máy gọi trong mạng nội bộ do tầng ứng dụng đưa vào. Kế hoạch: `plans/giai-doan-2b/README.md` |
| | `RemoteReplay` (công cụ `remote-replay`) | Linux, Mac | Phát lại kịch bản lệnh JSONL qua bảng đường remote với đồng hồ giả, in yêu cầu và luồng SSE: `swift run --package-path Packages/TrinhChieuCore remote-replay <kịch bản.jsonl>`; `scripts/check.sh` so với tệp mẫu |
| | `NodeReplay` (công cụ `node-replay`) | Linux, Mac | Chạy kịch bản máy con JSONL qua `NodeSimulation`: một máy chủ và nhiều máy con trong bộ nhớ, đồng hồ, mạng có trễ, nhiễu, đứt đều giả, in sự kiện quan sát được: `swift run --package-path Packages/TrinhChieuCore node-replay [--seed <số>] <kịch bản.jsonl>`; `scripts/check.sh` so với tệp mẫu |
| | `ComposeAssistant` | Linux, Mac | Trợ lý soạn (TA.2), phần luật thuần, không gọi mạng, không ghi đĩa: làm sạch văn bản dán (`PastedText.clean`), chia trang lời bài hát kể cả song ngữ, gỡ hợp âm và dấu lặp, thứ tự hát gợi ý (`LyricsComposer`, `LyricsDraft`), dựng chương trình buổi nhóm từ văn bản (`PlanComposer`, `PlanDraft`: giờ, người phụ trách, bài hát nối với `SongCatalog`, địa chỉ Kinh Thánh kiểm bằng `ScriptureBounds`). Kết quả luôn là bản nháp, chỉ ghi vào thư viện khi bạn Áp dụng. Không phụ thuộc `LibraryStore`. Lớp AI "Sắp song ngữ bằng AI" (TA.2 PR 4, bấm tay): `BilingualSource` (lời đã làm sạch, tách từ), `BilingualPrompt`, `BilingualArranger` (gọi Claude Sonnet 5.5 qua `HTTPTransport`), `BilingualAssembler` (kiểm vị trí từ AI trả về, dựng bản nháp từ chính các từ gốc) |
| | `ComposeDraft` (công cụ `compose-draft`) | Linux, Mac | Chạy trợ lý soạn trên một tệp: `swift run --package-path Packages/TrinhChieuCore compose-draft lyrics <tệp.txt>` hoặc `compose-draft plan <tệp.txt> --songs <danh-muc.json> [--bounds <gioi-han.json>]`, tuỳ chọn `--expect <tệp mong đợi>`, `--repeat <n>` để đo |
| | `CaptionReplay` (công cụ `caption-replay`) | Linux, Mac | Phát lại bản chép lời JSONL qua `CaptionSession` với đồng hồ giả: `swift run --package-path Packages/TrinhChieuCore caption-replay --targets vi,en --translator <echo, table:tệp hoặc delay:giây> [--mode interleaved] [--bible <thư mục>] [--glossary <tệp>] [--sse vi|en|src] [--suggest <tệp> [--paraphrase --hints <tệp>]] <tệp.jsonl>`; khung JSONL ra stdout (hoặc luồng SSE của trang điện thoại khi có `--sse`), thống kê ra stderr. Không đưa bản chép lời buổi nhóm thật vào repo |
| | `Lighting` | Linux, Mac | Điều khiển đèn (mảng TL, `plans/den/`): loại đèn, chế độ kênh, Giàn đèn, nhóm, đường xuất (`FixtureProfile`, `LightRig`), kiểm Giàn đèn (`RigValidator`), sửa Giàn đèn thuần (`RigEditing`), loại đèn dựng sẵn (`BuiltInProfiles`), đọc ghi `lighting/` (`LightingCodec`). Chỉ Foundation, không phụ thuộc `CoreModel`. Xem mục 9 |
| | `LightingIO` | Linux, Mac | Đường xuất DMX (TL.0, TL.2): mã hoá gói sACN, Art-Net 4, khung ENTTEC DMX USB Pro; gửi UDP và cổng nối tiếp bằng POSIX; đường gửi và vòng gửi `LightingRunner` 40 Hz. Xem mục 9 |
| | `DMXProbe` (công cụ `dmx-probe`) | Linux, Mac | Thử tay đường xuất từ dòng lệnh: `swift run --package-path Packages/TrinhChieuCore dmx-probe` |
| `Packages/TrinhChieuMedia` | `RenderEngine` | Mac | Thiết bị Metal, bộ trộn, dựng chữ, ảnh, video, chuyển cảnh, cửa sổ đầu ra, dựng ngoài màn hình để test |
| | `MediaImport` | Mac | Nhập PDF (PDFKit), tạo ảnh thu nhỏ, đọc thông tin video |
| | `Recording` | Mac | Ghi hình một đầu ra kèm tiếng (TG.1): `MovieRecorder` bọc `AVAssetWriter`, tệp `.mov` phân mảnh, không chặn vòng vẽ, tiếng đi qua `RecordingAudioTimeline` (CoreModel). Chỉ phụ thuộc `CoreModel` |
| `App` | `TrinhChieu` (ứng dụng) | Mac | Giao diện, cài đặt, bảng lệnh, nối `ShowController` với `RenderEngine` |

Bên trong `App/TrinhChieu` (T1.7):

| Thư mục | Nội dung |
| --- | --- |
| `Environment` | `AppEnvironment` (tạo lõi theo thứ tự, giữ suốt phiên), `AppSettings` (khoá `app.settings.v1`), `AppSceneSink`, `LibraryMediaLocator`, `FSEventsWatcher`, `OSLogSink`, thiết bị âm thanh |
| `Outputs` | `OutputPlanner` (thuần: vai nào lên màn nào, theo UUID màn), `OutputRouter` (gắn, gỡ, theo dõi cắm rút và màn chứa cửa sổ chính), `VirtualCameraController` và `VirtualCameraSink` (cài, gỡ camera ảo; đẩy khung của đầu ra bề mặt vào luồng nhận của tiện ích qua API C CoreMediaIO, TZ.2) |
| `Status` | `FrameHealth` (chỉ báo khung hình), `WarningCenter` (thanh cảnh báo) |
| `Design` | Màu, cỡ chữ, bo góc chép từ `design/tokens.css`; thành phần dùng chung (nút, đèn trạng thái, điều khiển phân đoạn) |
| `Views`, `Settings` | Cửa sổ chính, thanh công cụ, xem trước, màn chào; bốn tab Cài đặt |
| `Live` | Chế độ Trực tiếp (T1.8): lưới trang, phím, chương trình buổi nhóm, thư viện thu gọn, Kinh Thánh |
| `Editor` | Chế độ Soạn thảo (T1.9): `PresentationEditing` (bản soạn `DocumentEditor<Presentation>`), danh sách đoạn và trang, ô soạn lời, thanh thứ tự hát, nhập |
| `Updates` | Tự cập nhật (TU.1): `AppUpdater` (Sparkle, chỉ bản phát hành của CI), `UpdateGate` (thuần: chặn khi đang trình chiếu), `PreviousVersion` (lưu và quay về bản trước). Phát hành: `docs/phat-hanh.md` |
| `Zoom` | Cầu nối Zoom phía Hệ thống (TZ.7): `ZoomBridgeClient` (mở dịch vụ XPC, vào phòng, trạng thái, người dự, tiêu điểm; giám sát ping, mở lại theo `ZoomBridgeRestartPolicy`, thời hạn mở và vào phòng), `ZoomFeedHub` (khung từ bể IOSurface của cầu nối thành texture Metal, Nguồn vào `zoom-speaker`, `zoom-share`, `zoom-slot-N` trong `InputFrameHub`, giữ khung cuối 5 giây), `ZoomJWT` (ký mã HS256 từ khoá trong Keychain), `ZoomBridgeDebug` (thử tay bằng tham số `-zoomBridgeJoin` khi chưa có giao diện) |

Tiện ích camera ảo `Extensions/VirtualCamera` (target `TrinhChieuCamera`, system extension CoreMediaIO, TZ.2): một thiết bị "Hệ thống: Camera ảo" có luồng phát (phần mềm họp đọc) và luồng nhận (ứng dụng đẩy khung). Phát đều 30 khung mỗi giây theo nhịp riêng: khung của ứng dụng nếu nhận trong 1 giây qua, không thì khung chờ "Hệ thống chưa phát hình". Hằng và phần thuần dùng chung ở `Extensions/VirtualCamera/Shared`, biên dịch vào cả hai target. Ký: `App/Signing.base.xcconfig` (mặc định ký cục bộ, không có quyền cài tiện ích) nạp `App/Signing.xcconfig` của từng máy nếu có.

Cầu nối Zoom `Extensions/ZoomBridge` (TZ.7): dịch vụ XPC `TrinhChieuZoomBridge` đóng trong ứng dụng, không liên kết ZoomSDK (`Service`: kiểm chữ ký thành phần cùng Team ID rồi `execv` sang nó; thiếu hay hỏng thì trả lỗi). Thành phần tải riêng `ZoomBridgeHost.app` (`Kit`, Objective-C, mang ZoomSDK, dựng bằng `scripts/dung-zoom-bridge-kit.sh`) đặt ở `~/Library/Application Support/TrinhChieu/ZoomBridge/`. Giao thức JSON qua XPC ở `Shared` (biên dịch vào cả ứng dụng) và `Kit/ZBEngine.h`; khung hình đi riêng: mỗi luồng một bể 3 IOSurface BGRA (`Kit/ZBStream.m` đổi YUV420p bằng vImage), gửi bể một lần rồi chỉ gửi số thứ tự khung.

Màn chắn `Extensions/Curtain` (TR.3, target `TrinhChieuCurtain`): ứng dụng phụ rất nhỏ ở `Contents/Helpers/TrinhChieuCurtain.app`, không hiện ở Dock, ký cùng ứng dụng, chỉ liên kết `CurtainKit`. Hệ thống mở nó bằng `NSWorkspace` nên nó sống độc lập (không như dịch vụ XPC chết theo ứng dụng). Mỗi đầu ra màn hình có một vùng nhớ chung POSIX hai ngăn (`CurtainOutputBuffer`; bọc `shm_open` ở target C `CCurtainShm`); vòng vẽ chụp khung qua `OutputFrameTap` (một lần mỗi lần đổi cảnh, có chuyển động thì tối đa 5 lần mỗi giây), báo bằng tin JSON qua ổ cắm Unix (`CurtainMessage`). Màn chắn giữ một cửa sổ ngay dưới mỗi cửa sổ đầu ra; ổ cắm đóng mà không có `bye` thì hình giữ lộ ra và nó mở lại Hệ thống theo `CurtainRelaunchPolicy`. Phía Hệ thống: `App/TrinhChieu/Outputs/CurtainClient.swift`.

Phụ thuộc giữa target (mũi tên là "dùng"):

```
VietText    ← CoreModel
CoreModel   ← Scripture
Scripture   ← LibraryIndex ← LibraryStore
VietText    ← SemanticSearch ← LibraryStore
Scripture   ← Importers
Scripture   ← LiveCaption ← CaptionWeb
LocalWeb    ← CaptionWeb
CoreModel, LocalWeb ← AudienceWeb
CoreModel, LocalWeb ← ControlWeb ← RemoteReplay
CoreModel, VietText ← ControlLink
AgentLink   ← AgentRelay
AgentLink, LibraryStore, Scripture, ComposeAssistant ← AgentLibrary
CoreModel, LocalWeb ← NodeSync ← NodeReplay
Importers, LiveCaption ← ComposeAssistant ← ComposeDraft
CoreModel   ← RenderEngine
Lighting    ← LightingIO ← DMXProbe (sau này Lighting ← LightingImport)
Mọi target  ← App
```

(Đọc "A ← B" là "B dùng A".)

`Scripture` dùng `CoreModel` vì `ScriptureReference` và chia trang trả về `Slide`. `LibraryIndex` dùng `Scripture` để lập chỉ mục câu. `LiveCaption` dùng `Scripture` để nhận địa chỉ câu trong lời nói (và `CoreModel`, `VietText`). `CaptionWeb` dùng `LiveCaption` (khung và dòng phụ đề), `CoreModel` và `LocalWeb` (bộ đọc HTTP, hằng số mạng); `AudienceWeb` dùng `CoreModel` (`Slide.plainText`, `BilingualLyrics`) và `LocalWeb` (`SSEFanout`, `HTTPRequest`). `ControlWeb` dùng `CoreModel` (`ControlAction`, `LayerKind`) và `LocalWeb`, chỉ đọc `ShowState` ở `RemoteStateMapper` (thuần, chép sang `RemoteStateInput`, X3) để phần chép test được trên Linux; tầng mạng `NWListener` ở `App/TrinhChieu/Web`; không giữ tham chiếu tới `CaptionSession`. `ComposeAssistant` dùng `Importers` (bộ phân tích lời bài hát, chia trang), `LiveCaption` (`ScriptureBounds`), `Scripture` (phân tích địa chỉ), `CoreModel` và `VietText`; là target lá, chưa target nào dùng nó ngoài công cụ `compose-draft` (ứng dụng nối ở TA.2 PR 3). Lớp AI dùng thêm `HTTPTransport`, `SecretProviding`, `CaptionClock` và bảng giá `ClaudeTranslatorConfiguration.prices(for:)` của `LiveCaption`; đường gửi do ứng dụng truyền vào (`URLSessionTransport`), target không tự tạo phiên mạng. Không có phụ thuộc ngược.

Đường mạng ra ngoài của phần dịch là `URLSession` tới `api.anthropic.com` (`ClaudeTranslator`); chỉ gửi chữ của buổi nhóm và bảng thuật ngữ, khoá API chỉ nằm ở tiêu đề `x-api-key`. Trợ lý soạn (`BilingualArranger`, TA.2 PR 4) thêm một đường thứ hai tới `api.anthropic.com`, chỉ khi bạn bấm "Sắp song ngữ bằng AI" (không bao giờ tự chạy khi dán): gửi các từ của lời bài hát đã làm sạch (lời Việt và lời Anh bạn dán, sau khi luật bỏ hợp âm, dấu lặp, đường dẫn, dòng nhãn), tên đoạn ("Câu 1", "Điệp khúc") và tuỳ chọn số dòng mỗi trang; không gửi tiêu đề, tác giả, tên Hội Thánh hay thông tin máy. Tối đa 30 lần mỗi giờ, thời hạn 30 giây. Khoá dùng chung khoá `anthropic` trong Keychain, chỉ nằm ở tiêu đề `x-api-key`. Phụ đề gốc của Zoom (`ZoomCaptionSender`, TP.6) thêm một đường tới `*.zoom.us` hoặc `*.zoomgov.com`, chỉ khi người trực đã dán mã API phụ đề của cuộc họp: thân yêu cầu chỉ có chữ phụ đề, mã chỉ giữ trong bộ nhớ.

## 4. Luồng và đồng thời

| Thành phần | Chạy ở đâu |
| --- | --- |
| Giao diện, `ShowController` | `@MainActor` |
| `RenderEngine` | Mỗi đầu ra có vòng `CAMetalDisplayLink` trên luồng riêng. Cảnh mới được giao qua một hộp thư khoá nhẹ (`OSAllocatedUnfairLock`), vòng vẽ lấy cảnh mới nhất mỗi khung |
| Dựng chữ (Core Text) | Hàng đợi nền, kết quả lưu đệm theo khoá nội dung; vòng vẽ không bao giờ chờ dựng chữ: chưa có thì vẽ khung trước |
| `LibraryStore` | Dữ liệu trong bộ nhớ ở `@MainActor` (`@Observable`) để `ShowController` đọc đồng bộ; đọc, ghi, băm, nén chạy ngoài luồng chính (`Task.detached`), thứ tự ghi giữ bằng khoá theo đường dẫn (sửa ở T1.3 cho khớp đặc tả T1.3) |
| `LibraryIndex` | `actor` riêng; đọc ghi đĩa không chạm luồng chính |

Nguyên tắc "không bao giờ đen màn": khi một nguồn lỗi (video hỏng, ảnh mất), lõi dựng hình giữ texture cuối của lớp đó và ghi log, không hiện màn đen hay chữ lỗi lên đầu ra. Lỗi chỉ hiện trên màn điều khiển.

### 4.1 Đường trình chiếu và độ trễ (rà soát 2026-11-27)

Cửa sổ đầu ra là cửa sổ không viền phủ kín màn, đi qua bộ ghép hình của macOS (WindowServer). Trên đường này, từ lúc display link gọi vẽ tới lúc khung lên màn là 2 chu kỳ làm tươi (một để ứng dụng dựng và nộp, một để bộ ghép hình ghép và quét); `preferredFrameLatency = 1` không rút ngắn được ở chế độ cửa sổ, đúng như tài liệu Apple ghi. Cảnh mới chờ thêm 0 đến 1 chu kỳ tới lần gọi kế tiếp. Trễ đổi cảnh đầu cuối vì vậy là 2 đến 3 chu kỳ (33 đến 50 ms ở 60 Hz). Số đo: `docs/ket-qua-ban-thu-metal.md`. Bản rà soát đầy đủ có ưu khuyết từng phương án: [Rà soát kiến trúc dựng hình Metal](https://claude.ai/artifact/RDPnnuySkmW4wnXpQFkUdW).

Quy tắc:

- Thứ phải giữ là **trễ đường ống ổn định**, không phải trễ ngắn nhất. Video chọn khung theo `targetPresentationTimestamp`, đồng bộ nhiều máy đặt thời điểm áp dụng theo đồng hồ chung; cả hai tự bù một độ trễ cố định.
- Display link chạy theo tần số gốc của từng màn. Không vẽ hay present ngoài nhịp display link. Không tắt đồng bộ quét (`displaySyncEnabled`).
  - Ngoại lệ có chủ ý (TZ.2): đầu ra bề mặt của camera ảo (`SurfaceLoop`) không gắn màn nên vẽ theo `DispatchSourceTimer` 30 lần mỗi giây trên hàng đợi riêng, vào đệm IOSurface, và dừng hẳn khi không phần mềm nào mở camera. Quy tắc trên chỉ dành cho đầu ra lên màn.
- Không thiết kế dựa vào trình chiếu trực tiếp (direct-to-display): macOS tự bật tắt theo điều kiện (toàn màn hình gốc, lớp đục, không gì đè lên), trễ sẽ nhảy một khung giữa buổi. Không dùng `enterFullScreenMode` hay `CGDisplayCapture` (đã đo: trễ 64 đến 81 ms).
- Ngân sách trễ cho camera trực tiếp lên màn trong hội trường được xét riêng ở giai đoạn 3.
- Mỗi đầu ra một `MTLCommandQueue` riêng trên cùng một `MTLDevice`.
- **Lớp giữ nhịp:** mọi màn đang bật mà không phải đầu ra (màn điều khiển) phải có một lớp của Hệ thống được vẽ đều theo display link (lớp xem trước, 15 khung/giây là đủ). Đã đo: khi màn điều khiển chỉ có nội dung của ứng dụng khác cập nhật thất thường, bộ ghép hình làm lỡ nhịp đầu ra trên màn khác; phủ đen màn đó không giúp, lớp vẽ đều thì giúp.
- Rớt khung phụ thuộc mạnh vào tải nền của máy (ứng dụng khác chiếm GPU, máy bị hãm nhiệt). Số đo chỉ có giá trị khi ghi kèm môi trường.
- **Hệ thống phải mượt khi Zoom và ứng dụng web cùng chạy (Phuoc, 2026-11-27).** Tiêu chí hai mức: máy lặng dưới 1 khung rớt mỗi phút; dưới tải chuẩn không lần khựng nào từ 3 khung liên tiếp và tổng dưới 6 khung mỗi phút. Ngân sách của chính Hệ thống với 2 đầu ra 1080p có nền video: CPU dưới 25% một nhân, GPU dưới 3 ms mỗi khung, RAM dưới 500 MB; cảnh tĩnh thì gần 0. Biện pháp tối ưu được chọn bằng số đo ở T0.6.

## 5. Hợp đồng `RenderScene`

`RenderScene` là giá trị thuần, `Sendable`, `Equatable`, nằm ở `CoreModel`. Đây là tệp nguy hiểm: đổi nó là đổi cả hai phía.

```swift
public struct RenderScene: Sendable, Equatable, Codable {
    public var revision: UInt64               // tăng dần mỗi lần xuất
    public var canvasSize: PixelSize          // kích thước khung vẽ của mẫu, ví dụ 1920x1080
    public var layers: [RenderLayer]          // theo thứ tự vẽ, dưới lên trên
    public var transition: TransitionSpec     // cách chuyển từ cảnh trước sang cảnh này
}

public enum LayerKind: String, Sendable, Codable, CaseIterable {
    case background, slide, zoom, clip, overlay, message, mask   // thứ tự khai báo = thứ tự chồng (T1.25)
}

public struct RenderLayer: Sendable, Equatable, Codable {
    public var kind: LayerKind
    public var contentID: UUID                // đổi khi nội dung đổi; dùng để quyết định chuyển cảnh theo lớp
    public var items: [RenderItem]
    public var key: UUID?                     // TB.3: khe riêng trong bộ trộn (mã vùng); nil là khe theo kind
    public var effects: LayerEffects?         // TB.3: bộ lọc áp lên cả lớp; nil là không lọc
}

/// TB.3. Tính sẵn theo điểm ảnh của khung vẽ thật.
public struct LayerEffects: Sendable, Equatable, Codable {
    public var opacity: Double                // 0...1
    public var colorAdjust: ColorAdjust?      // sáng -1...1 cộng thêm; tương phản, bão hoà 0...2 nhân
    public var blurRadius: Double             // điểm ảnh; 0 là không mờ
    public var cornerRadius: Double           // điểm ảnh, bo góc của clip
    public var clip: PixelRect?               // vùng của lớp: bo góc, giới hạn làm mờ, cắt phần ngoài; nil là cả khung
}

public enum RenderItem: Sendable, Equatable, Codable {
    case color(RGBA, frame: PixelRect)
    case image(MediaRef, frame: PixelRect, fit: ContentFit)
    case video(VideoRef, frame: PixelRect, fit: ContentFit)
    case text(TextBlock, frame: PixelRect)
    case input(InputRef, frame: PixelRect, fit: ContentFit)   // "type": "input" (TZ.3)
}

/// Mã một nguồn vào trực tiếp (cửa sổ chụp, sau này camera, NDI). Chỉ có nghĩa trên máy đang có nguồn đó.
public struct InputSourceID: RawRepresentable, Sendable, Hashable, Codable { public var rawValue: String }
public struct InputRef: Sendable, Hashable, Codable {
    public var id: InputSourceID
    public var crop: UnitRect                 // vùng cắt trên hình nguồn, 0...1; mặc định toàn hình
    public var source: UnitRect?              // TB.3: vùng nguồn sau crop; bề rộng âm là lật ngang; nil là toàn phần
    public var cutout: InputCutout?           // TV.5: "person" là tách nền người; nil là nguyên khung; có thì mục không đục
}
// MediaRef cũng có `source: UnitRect?` (TB.3), cùng nghĩa, áp cho ảnh và khung video.
```

`RenderItem.input` (TZ.3) là **thay đổi hợp đồng có thêm case**: cảnh cũ giải mã như trước, nhưng bộ giải mã cũ gặp `"type": "input"` sẽ lỗi. Máy chủ và máy con phải cùng bản khi dùng nguồn vào (máy con khác bản giữ hình, báo "khác phiên bản": `NodeSceneGate`).

**Nhiều lớp và bộ lọc (TB.3 PR 2)** là thay đổi cộng thêm: `key`, `effects`, `source` bỏ khỏi JSON khi `nil`, nên cảnh không dùng chúng giống hệt trước và bộ giải mã cũ vẫn đọc được (bỏ qua khoá lạ). `SceneResolver` chỉ đặt chúng khi Cảnh đầu ra có lớp thêm (ảnh, mảng màu, lớp phủ, một nguồn vào ở nhiều vùng) hoặc có vùng lọc, mờ; khi đó mọi lớp vùng mang `key` là mã vùng. Bộ trộn lấy khe theo `key ?? kind`: khe có `key` biến mất khỏi cảnh thì hoà tan ra rồi giải phóng; lớp cùng `key` ở hai cảnh mà `contentID` không đổi thì chỉ đổi thông số (kéo thanh trượt bộ lọc không gây hoà tan). Cắt và lật không nằm trong `effects`: chúng là `source` của mục ảnh, video, nguồn vào; lớp chỉ có màu hay chữ thì cắt bằng `clip`. Thứ tự vẽ vẫn là thứ tự `layers`; phụ đề luôn là lớp cuối để không bao giờ bị che. Ảnh của lớp ảnh mất thì `SceneResolver` bỏ lớp, không vẽ ô trống.

`MediaRef` và `VideoRef` chỉ mang `MediaID`, **không** mang đường dẫn: mỗi máy tự tìm tệp qua `MediaLocator`. Cảnh vì vậy gửi được sang máy khác nguyên vẹn (mục 7). `TextBlock` mang chuỗi đã chuẩn hoá NFC, kiểu chữ đã giải xong (không còn tham chiếu tới mẫu), căn lề, quy tắc co chữ. `RenderEngine` chịu trách nhiệm đo và co chữ thật bằng Core Text. Đầy đủ các trường ở đặc tả task T0.5.

## 6. Thư viện ngoài đã duyệt

| Thư viện | Dùng cho | Giấy phép | Giai đoạn |
| --- | --- | --- | --- |
| GRDB | SQLite, FTS5 | MIT | 1 (có điều kiện, xem T1.1) |
| ZIPFoundation | Gói mang đi, đọc PPTX | MIT | 1 |
| Sparkle | Tự cập nhật | MIT | 8 |
| Syphon-Framework (**Phuoc duyệt 2026-12-23**, phương án A) | Chia sẻ hình cho app khác cùng máy (TX.1): chỉ phần máy chủ Metal, chép mã nguồn vào `Packages/Vendor/Syphon/` ở commit cố định, cập nhật bằng `scripts/cap-nhat-syphon.sh` | BSD-3 | 3 |
| NDI SDK | NDI vào và ra | Có điều kiện | 3 |
| Blackmagic DeckLink SDK | Card capture, SDI | Có điều kiện | 3 |
| swift-protobuf | Đọc ProPresenter 7 | Apache 2.0 | 6 |
| WhisperKit hoặc tương đương | Nhận dạng giọng nói trên máy | MIT | 7 |
| Phông Inter (**Phuoc chọn 2026-12-30**) | Chữ trên nút trang của lưới Slides (`SlideTextFont`): `App/Resources/Fonts/Inter-Medium.ttf`, `Inter-SemiBold.ttf` bản 4.1 từ github.com/rsms/inter, kèm `Inter-LICENSE.txt` | SIL OFL 1.1 | 1 |
| Zoom Meeting SDK cho macOS (**Phuoc duyệt 2026-12-03**; trước khi bản thử TZ.5 kết luận chỉ được dùng trong bản thử) | Nhận hình từng người dự và màn chia sẻ của Zoom thành Nguồn vào. Chỉ tiến trình phụ "Cầu nối Zoom" (`ZoomBridgeHost.app`, thành phần tải riêng) được liên kết; ứng dụng chính và dịch vụ XPC trong gói không nạp. Không đưa tệp SDK vào repo | Mã đóng của Zoom, miễn phí, theo điều khoản của Zoom; chỉ vào phòng thuộc tài khoản đã đăng ký ứng dụng; phải cập nhật định kỳ | 4 (TZ.5 đến TZ.9, `plans/giai-doan-1b/TZ.5-tach-luong-zoom-meeting-sdk.md`) |

Công cụ phát triển (không đóng gói vào sản phẩm): **XcodeGen** để sinh dự án Xcode từ `App/project.yml`, cài bằng Homebrew trên máy Mac. **Phuoc đã cho phép ngày 2026-11-26.**

Mọi thư viện khác: phải xin Phuoc (nêu tên, lý do, kích thước, phương án thay thế).

## 7. Đồng bộ nhiều máy (máy chủ và máy con)

Yêu cầu của Phuoc (2026-11-26): thay vì mọi đầu ra đi từ một máy, các máy con nhận tín hiệu từ máy chủ và tự đẩy ra đầu ra của mình, đồng bộ qua mạng, để linh động khi bị giới hạn vị trí hoặc số cổng ra vật lý. **Phuoc chốt (2026-11-26): các máy cùng một mạng nội bộ; media lấy từ NAS qua đường dẫn trực tiếp (direct link) do Slate xuất ra.** Làm ở giai đoạn 2b; chưa nằm trong giai đoạn 0, 1. **Kế hoạch chi tiết và giao thức (2026-12-17): `plans/giai-doan-2b/README.md`**; chỗ nào mục này khác kế hoạch đó thì theo kế hoạch. Những điểm đã đổi so với thiết kế dự kiến dưới đây: thời điểm áp, chiều ghép, một đường tải ở đợt đầu, chưa TLS (ghi ngay trong từng gạch).

Thiết kế dự kiến (phương án lai, khuyến nghị):

- **Máy chủ** chạy `ShowController` như bình thường. **Máy con** là cùng ứng dụng chạy ở chế độ máy con: không có thư viện để soạn, chỉ có `RenderEngine` và các đầu ra của máy đó. Chọn chế độ lúc mở (`AppSettings.appMode`, thiếu trường là chế độ đầy đủ); đổi chế độ thì mở lại ứng dụng (TM.6).
- **Đường chính, đồng bộ cảnh:** máy chủ gửi `RenderScene` (đã `Codable`, không chứa đường dẫn) cho từng máy con theo vai đầu ra được gán, qua HTTP + SSE trên chính `LocalWebServer` (đường `/node/…`). Máy con tự dựng hình bằng Metal ở chất lượng gốc. Băng thông chỉ vài KB mỗi lần đổi trang.
- **Media từ NAS:** media có thể là "media liên kết": không chép vào thư viện mà trỏ tới đường dẫn trực tiếp trên NAS (HTTP hoặc HTTPS). Máy chủ tự tải từ NAS về bộ đệm cục bộ `.cache/media/` trước buổi nhóm, rồi phát từ đĩa cục bộ (không phát thẳng qua mạng khi đang chiếu, để mạng chập chờn không làm giật hình). **Đợt đầu máy con lấy mọi tệp từ máy chủ**, kể cả media liên kết (máy chủ đã có bản đệm); máy con tải thẳng từ NAS để sang TM.3b.
- **Đọc đường dẫn trực tiếp của Slate** (Phuoc duyệt hướng này 2026-11-26; tích hợp sâu "Chọn từ Slate" là đề xuất 7, chưa duyệt) (đã đọc mã Slate 2026-11-26, `share-links.service.ts` hàm `direct()`): dạng `https://<API Slate>/d/<mã>/<tên tệp>`. Lưu nguyên đường dẫn `/d/` này làm `url` (ổn định); không lưu URL ký sẵn vì nó hết hạn sau 600 giây. Khi tải:
  - Gửi kèm header `x-slate-net: lan`: Slate ký URL theo địa chỉ LAN của NAS, nên dữ liệu đi trong mạng nội bộ, không qua Internet. Nếu tải qua LAN thất bại thì thử lại không có header (đi địa chỉ công khai) và ghi nhật ký.
  - `302`: theo chuyển hướng và tải ngay (URL ký sống 600 giây; tải tiếp tục bằng HTTP Range nếu đứt giữa chừng thì xin lại `/d/`).
  - `202` kèm `retry-after`: Slate đang chuẩn bị bản xem, chờ đúng số giây rồi hỏi lại (tối đa 10 lần).
  - `404`, `410`: liên kết bị thu hồi, hết hạn hoặc không còn cho link trực tiếp. Giữ bản đã tải trong `.cache/media/` nếu có, màn hình điều khiển báo "Liên kết Slate không còn dùng được" để bạn chọn lại.
  - Điều kiện phía Slate: liên kết chia sẻ một tệp, bật "Cho phép link trực tiếp" và "Cho tải" (để nhận tệp gốc, không phải bản xem nén), không đặt mã mở, không giới hạn lượt xem, nên không đặt hạn hoặc đặt hạn sau ngày nhóm. Video có watermark không có link trực tiếp.
  - Kiểm tra tệp: so `Content-Length` và lưu `ETag` để lần sau chỉ tải lại khi tệp trên Slate đổi.
- **Nguồn vào trực tiếp (TZ.3):** `RenderItem.input` chỉ có nghĩa trên máy có nguồn đó. Máy con không có nguồn thì giữ khung cuối của lớp đó (chưa từng có khung thì bỏ qua mục, lớp dưới lộ ra) và báo về máy chủ; truyền hình nguồn sang máy con là TM.9.
- **Media đồng bộ trước:** trước buổi nhóm, máy con tải các media mà chương trình cần (theo `MediaID`) vào bộ đệm cục bộ. Khi lên màn mà media chưa có thì máy con giữ lớp đó của cảnh đang chiếu (chữ vẫn đổi ngay) và báo về máy chủ, không bao giờ hiện màn đen.
- **Đồng hồ chung:** máy con đo lệch đồng hồ với máy chủ liên tục (kiểu NTP, nhiều mẫu, lấy trung vị; `ClockEstimator`). **Thời điểm áp: mặc định áp ngay khi nhận** (mạng nối dây lệch nhiều nhất một khung, màn LED của máy chủ không bị làm chậm); trường `applyAt` tuỳ chọn chỉ dùng khi bật "Đổi đồng khung" (TM.7). Cách cũ (mọi máy chờ thêm 100 ms) bị bỏ làm mặc định. Video dùng `VideoRef.startedAt` để khớp vị trí phát.
- **Đường phụ, truyền hình:** nguồn chỉ máy chủ có (camera cắm vào máy chủ, cửa sổ Zoom, lớp web) thì máy chủ mã hoá và gửi dạng video: NDI trong mạng nội bộ, SRT hoặc WebRTC qua Internet.
- **Mạng:** trong mạng nội bộ, máy con tự tìm máy chủ bằng Bonjour, ghép bằng mã 6 số theo chiều ngược remote web: **máy con hiện mã trên màn của nó, bạn gõ mã ở máy chủ**. **Đợt đầu chưa có TLS** (mức bảo vệ như remote web: mã thiết bị, `PeerPolicy` giữ trong mạng nội bộ); kênh TLS ghi thành đề xuất. Qua Internet để sau (không nằm trong phạm vi đã chốt).
- **Chịu lỗi:** mất kết nối thì máy con giữ hình cuối, hiện chấm báo trên màn điều khiển máy chủ; kết nối lại thì nhận ngay trạng thái hiện tại.

Ràng buộc đã áp vào đặc tả giai đoạn 0, 1 để sau này không phải viết lại: `RenderScene` `Codable` có `revision`, `MediaRef` chỉ mang `MediaID`, `RenderEngine` tìm tệp qua `MediaLocator`, `VideoRef` có `startedAt`.

## 8. Chẩn đoán cục bộ (TR.4)

Mục đích: biết lúc nào Hệ thống bị khựng hay đứng, bao lâu, đang làm gì, mà không cần ai nhớ lại. **Mọi thứ nằm trên máy, không có đường mạng nào.**

- **Kiểu lõi** (`CoreModel/Diagnostics/`): `IncidentRecord` (một sự cố), `StallDetector` và `RenderStallDetector` (ngưỡng 100 ms, 2 giây, 500 ms; không đọc đồng hồ thật), `IncidentThrottle` (gộp khựng cùng việc trong 10 giây, tối đa 200 bản ghi mỗi lần chạy), `ActivityMarker` (dấu việc, chỉ nhận `StaticString`), `CommandBreadcrumbs` (20 tên loại lệnh gần nhất, nhận qua `CommandObserving` mà `ShowController` gọi nếu được gắn).
- **Ghi tệp** (`LibraryStore/IncidentLog`): thư mục `diagnostics/` cạnh thư mục thiết lập của ứng dụng, **không** nằm trong thư viện nên không theo gói mang đi. `incidents.jsonl` mỗi dòng một bản ghi, ghi ở hàng đợi nền, xoay khi quá 1 MB (giữ 3 tệp), bỏ bản ghi quá 60 ngày. Đọc khoan dung: tệp hỏng, không có quyền, đĩa đầy chỉ làm mất bản ghi đó, không ném lỗi, không sập.
- **Có ghi:** loại sự cố, thời điểm, thời lượng, nhãn việc (chuỗi cố định trong mã), tên loại lệnh (`goLive`, `next`, không có tham số), chế độ, có đang chiếu hay không, phiên bản ứng dụng và macOS, tên tệp MetricKit kèm theo.
- **Không ghi:** lời bài hát, câu Kinh Thánh, tên bài, tên tệp, đường dẫn, tên Hội Thánh, lời phiên dịch. Có test dò chuỗi đánh dấu để giữ điều này.
- **Xuất:** `exportBundle(to:)` gom nhật ký và tệp MetricKit thành ZIP để người dùng tự tay gửi khi muốn.
- **Phần Mac (TR.4 PR 2, `App/TrinhChieu/Diagnostics/`):** `MainThreadWatchdog` gắn hai `CFRunLoopObserver` vào vòng chạy chính (chế độ chung; một bộ chạy đầu mỗi bước ghi mốc bận, một bộ chạy cuối trước khi nghỉ ghi mốc rảnh, bằng số nguyên tử, không đánh thức thêm luồng chính); một `DispatchSourceTimer` ưu tiên thấp mỗi 50 ms đưa mốc vào `WatchdogSampler` (lõi, bỏ mẫu khi máy vừa ngủ hoặc trình gỡ lỗi dừng chương trình). `MetricKitReceiver` lưu JSON gốc vào `Diagnostics/metrickit/` (giữ 20 tệp). Lúc mở: cờ thoát không sạch của `ShowJournal` thành bản ghi `uncleanExit`; sự cố nghiêm trọng của lần chạy trước thành một cảnh báo nhẹ qua `WarningCenter` (`IncidentNotice`), mỗi sự cố báo một lần. Thư mục: `Application Support/TrinhChieu/Diagnostics`. Trình đơn Trợ giúp: "Mở thư mục chẩn đoán", "Xuất gói chẩn đoán…". `renderStall` chưa gắn vào vòng dựng hình (để PR sau).

## 9. Điều khiển đèn

Kế hoạch và đặc tả: `plans/den/README.md` (bản gọn ở mục 0). Đèn sân khấu nhận DMX512; Hệ thống đưa DMX ra qua dây USB-DMX có chip (ENTTEC DMX USB Pro) hoặc qua mạng (sACN, Art-Net) tới bộ chuyển DMX.

```
Giao diện Đèn (App/TrinhChieu/Lighting)        ShowController (hình)
        │ LightingCommand   ▲ LightingState          │ LightingSink (4 lệnh phát)
        ▼                   │                         ▼
   LightingController (Lighting, @MainActor) ◄────────┘
        │ LightingSnapshot (giá trị thuần, qua hộp thư khoá nhẹ)
        ▼
   LightingEngine: vòng 40 Hz trên luồng riêng
        │ UniverseFrame (512 byte mỗi đường DMX)
        ▼
   DMXTransport: sACN · Art-Net · ENTTEC Pro (LightingIO, ổ cắm POSIX)
```

Năm quy tắc bắt buộc:

1. Giao diện không gọi thẳng `LightingEngine` hay `DMXTransport`. Mọi thao tác là một `LightingCommand` gửi tới `LightingController.send(_:)`; giao diện chỉ đọc `LightingState`.
2. `ShowController` không biết gì về đèn ngoài giao thức `LightingSink` đặt ở `CoreModel` (`Control/LightingSink.swift`, TL.8): chạy Cảnh đèn, nhả một cảnh chồng, hỏi cảnh nền và cảnh chồng đang sáng; danh mục cảnh đi qua `ShowContentProvider.lightSceneDirectory()`. Không có `LightingSink`, hoặc danh mục `.unavailable` (công tắc Đèn tắt), thì các hành động đèn là việc rỗng. Lệnh đèn của một lần bấm gom ở bộ giữ `LightOrderQueue`, xả một lần ở cuối lệnh ngoài cùng, giữ khi Đóng băng.
3. `Lighting` và `LightingIO` không import AppKit, SwiftUI, Metal, AVFoundation, Network. Chúng build và test được trên Linux. `Lighting` không phụ thuộc `CoreModel` (hai bên chỉ trao nhau `UUID` và số).
4. `LightingEngine` không đọc đĩa, không chờ khoá, không cấp phát bộ nhớ trong vòng 40 Hz; mỗi nhịp dưới 1 ms cho 4 đường DMX.
5. Lệnh và trạng thái `Codable`, `Sendable`, tên ổn định (dùng cho MIDI, OSC, remote về sau).

| Đường dẫn | Target | Chạy trên | Nội dung | Có từ |
| --- | --- | --- | --- | --- |
| `Packages/TrinhChieuCore` | `Lighting` | Linux, Mac | Mô hình đèn, Giàn đèn, kiểm và sửa Giàn đèn, định dạng tệp; về sau Cảnh đèn, `LightingController`, `LightingEngine` | TL.1 |
| | `LightingIO` | Linux, Mac | Mã hoá gói Art-Net 4, sACN E1.31, khung ENTTEC Pro; gửi UDP và cổng nối tiếp bằng POSIX | TL.0, TL.2 |
| | `LightingImport` | Linux, Mac | Nhập loại đèn từ Open Fixture Library và GDTF | TL.10 (hoãn) |
| | `DMXProbe` (công cụ `dmx-probe`) | Linux, Mac | Thử tay đường xuất từ dòng lệnh | TL.0 |
| `App/TrinhChieu` | `Lighting/` | Mac | Cài đặt › Đèn, trình soạn Cảnh đèn, ô Đèn ở Trực tiếp | TL.5 |

Phụ thuộc: `Lighting ← LightingIO`, `Lighting ← LightingImport`, `Lighting, LightingIO ← DMXProbe`, mọi target `← App`. `CoreModel` và `Lighting` không dùng nhau. Định dạng tệp: `docs/dinh-dang-tep.md` mục 21.

**Phát Cảnh đèn (TL.3).** `LightingReducer` là hàm thuần trên `LightingPlayback`; `LightingSnapshotBuilder` đổi trạng thái phát thành các nguồn của ảnh chụp theo dải ưu tiên:

| Nguồn | Mức ưu tiên | Ghi chú |
| --- | --- | --- |
| Cảnh đèn nền cũ đang mờ ra | `0 ..< n` | Cũ nhất thấp nhất; dọn khi cảnh nền mới đủ sáng |
| Cảnh đèn nền hiện tại | `n` (số cảnh nền cũ) | Luôn cao hơn mọi cảnh nền cũ nên độ sáng mờ chéo thẳng; kế thừa mọi khoá cảnh trước đã đặt |
| Cảnh đèn chồng | 1000 | Tối đa 8; độ sáng HTP trong nhóm, mỗi nguồn góp `mức × f` từ 0 nên cảnh chồng mới không làm đèn nhảy |
| Xem thử trên đèn | 9000 | Một cảnh, mờ 0,3 giây |
| Tắt đèn | 10000 | Độ sáng 0 cho mọi đèn trừ `keepsOnBlackout`, mờ 1 giây; `snapshot.blackout` luôn `false` |

Quy tắc an toàn: `LightingController` **không giao ảnh chụp nào cho vòng gửi khi chưa từng có nguồn** (mở app không làm đèn tắt), và việc dọn (`settle`) không được đổi một byte nào của khung.

**Phiên đèn (TL.5, `plans/den/TL.5-noi-den-vao-ung-dung.md`).** `LightingSession` (`LightingIO`) gom `LightingController`, `LightingRunner`, `DMXCableMonitor` và `MachineRouteSink`; ứng dụng chỉ giữ một phiên khi công tắc "Dùng điều khiển đèn" (`LightingSettings.isEnabled`, theo máy, mặc định tắt) bật.

- **Tắt công tắc là không có phiên:** không luồng `trinhchieu.lighting.runner`, không mở cổng, không đọc ghi `lighting/` hay `Journal/lighting*.json`. Tắt khi đang chạy: nhả Xem thử, ghi sổ, dừng giữ khung (không bao giờ gửi khung 0); bật lại sau đó chỉ mời chạy lại (`LightingRecovery.Policy.offerOnly`).
- **Đường xuất của bản gọn do máy quyết, không đọc `rig.routes`:** `MachineRouteSink` thay `rig.routes` của mọi ảnh chụp bằng một đường xuất cố định (Đường DMX 1, `.enttecPro` theo tên dây đang chọn). Dây là của máy, lưu trong `LightingSettings`, không ghi vào thư viện.
- **Dò dây ở nền:** `DMXCableMonitor` dò `/dev/cu.usbserial-*` mỗi giây và hỏi số máy (nhãn 10, hạn 300 ms) cổng mới thấy; `DMXCableResolver` chỉ tự chọn khi có đúng một dây đã xác nhận; không ghi DMX vào cổng lạ. Đường gửi chỉ đọc `CableBox` (khoá nhẹ).
- **Nhịp:** ứng dụng gọi `session.tick()` mỗi 250 ms trên luồng chính (dọn cảnh, chọn dây, tính `LightingLinkStatus`), dưới 1 ms, không đụng đĩa. `load` đọc sổ ở nền.
