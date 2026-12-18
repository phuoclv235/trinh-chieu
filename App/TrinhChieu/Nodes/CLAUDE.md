# App/Nodes: Máy chủ của Máy con

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `node`.

## Việc

Phía máy chủ của tính năng Máy con trong ứng dụng (TM.5; giao thức `docs/giao-thuc-may-con.md`, mẫu `design/nodes.html`). `NodeBridge` (`AppEnvironment.nodes`) giữ công tắc "Cho máy con nối vào" (`AppSettings.nodeHost`, mặc định tắt): bật thì dựng `NodeRegistry`, `NodeHub`, `NodeRouter` (lõi `NodeSync`), gắn đường `/node/…` vào máy chủ web chung `AppEnvironment.webHost` (`Web/LocalWebHost.swift`, `setNodes`; cùng cổng với remote và trang phụ đề, nhận host như `CaptionWebBridge`) qua `RemoteConnection.Takeover` (thân tới 64 KB, luồng SSE, tệp media `206`) và quảng bá Bonjour `_trinhchieu-node._tcp` (`LocalWebServer.Advertisement`, chỉ khi bật); tắt thì gỡ đường, thôi quảng bá, máy con nhận `bye` và giữ hình cuối.

Luồng: `AppSceneSink.onOutputs` (`Environment/CoreBridges.swift`) đẩy cảnh đầu ra vào hộp thư giữ bản mới nhất, hub mã hoá và phát ở actor của nó. Nhịp 1 giây: đọc tình trạng, yêu cầu ghép, dựng `NodeRow`, cảnh báo qua `NodeWarningGate` (ân hạn 15 giây) vào `WarningCenter.setNodeProblems`, nhịp giữ kết nối 5 giây, lưu Keychain theo `NodeRegistryArchive.needsSave`, lập lại Danh sách cần có khi chương trình, Bảng bấm nhanh, cảnh hay "Chép cả thư viện" đổi (hoặc mỗi 30 giây). Tệp media đọc theo khúc ở hàng đợi riêng (`NodeConnection` của lõi); khi LIVE bật (`AppSettings.mainOutputAttached`) chỉ một lượt tải, 8 MB/giây.

Danh sách máy con đã ghép và mã thiết bị nằm trong Keychain (mục `TrinhChieu.node`), không vào `AppSettings`, không ra `.tccfg`, không ghi nhật ký. Kiểm tra trước giờ đọc `NodeBridge.preflightNodes`.

Đổi tên máy con (TM.6): bút chì cạnh tên ở Cài đặt › Máy con, `NodeBridge.rename`, lưu Keychain ngay. Dòng "Chế độ của máy này" (TM.6) mở lại ứng dụng ở Chế độ máy con; phía máy con nằm ở `App/TrinhChieu/NodeMode/`. Yêu cầu ghép kèm địa chỉ và số màn của máy con (trường `displays` tuỳ chọn).

TM.7: "Khi máy chủ thoát" và "Tiếng trên máy con" (`AppSettings.nodeHost.blackOnExit`, `nodeAudio`, gửi bằng `NodeHub.setOptions`), nút "Ảnh thử" từng màn (`NodeTestPatternSchedule`, tự tắt 30 giây), mỗi giây gửi mốc vị trí video thật đọc từ `RenderEngine.videoPlaybackStates` (`NodeVideoClock.anchors`, `NodeHub.publishVideoClock`); dòng Media báo "Tệp hỏng" khi máy con có tệp giải mã hỏng.

TM.10: phụ đề lớp hiệu ứng trên máy con. `InterpretationController.refreshOverlay` (và mọi lần bỏ lớp phủ, `clearOverlay`) gọi `NodeBridge.publishCaptions` / `clearCaptions` với đúng đầu vào của `CaptionOverlay.update`; bridge bỏ gói trùng liên tiếp, đẩy vào hộp thư giữ bản mới nhất, `NodeHub.setCaptions` phát `captions` cho máy con có màn vai Đầu ra chính. Máy con tắt thì không làm gì.

TM.9: chuyển tiếp Nguồn vào (ô Zoom, Sân khấu Zoom, camera, chụp cửa sổ) sang máy con. Nhịp 1 giây của `NodeBridge` (`updateRelay`) lập `NodeInputPlanner.plan` từ cảnh đã phát cho các đích có máy con đang nối (`NodeHub.connectedTargets`, `publishedScenes`), tối đa 4 nguồn theo diện tích; tự hạ 15 khung/giây khi `frameHealth.droppedPerSecond` báo rớt khung (`NodeInputRateGovernor`); gửi `inputs` bằng `NodeHub.setInputs`. `NodeInputRelay` chạy trên hàng đợi riêng: đọc khung mới nhất của `InputFrameHub` máy chủ, nén bằng `NodeInputEncoder` (VideoToolbox, chỉ phần cứng, 1280×720, không khung B, khoá mỗi 2 giây) chỉ khi có máy con nhận, đẩy vào `NodeInputFanout` (lõi) mà `NodeConnection.serve` phục vụ ở `GET /node/input/<id>`. Nguồn nén lỗi thì chỉ nguồn đó ngừng 30 giây rồi thử lại. Tắt hẳn bằng công tắc "Zoom và camera trên máy con" ở Cài đặt › Máy con (`NodeHostSettings.relayInputs`, mặc định bật; cài đặt cũ lấy khoá `UserDefaults` `TCNodeRelayInputs` làm giá trị đầu). Cảnh báo chữ qua `WarningCenter` (khoá `node-input-budget`, `node-input-encoder`); trên Cài đặt: dòng cảnh báo quá 4 nguồn có tên nguồn (`heldInputNames`) và dòng "Nguồn vào" của từng máy con (`relayParts`, `NodeRow.attachInputs`).

TM.8 PR 2: Cảnh đầu ra riêng từng màn (mẫu `settings-look`, `settings-look-menu`, `settings-look-missing`). `NodeBridge.renderLooks` (luồng chính, gọi khi cảnh vai gốc tới qua `publish`, khi `privateChannels` của hub đổi, khi thư viện đổi) dựng cảnh kênh riêng bằng `NodeLookScenes` với `show.state` và `content`, đẩy vào hộp thư giữ bản mới nhất tới `NodeHub.publish(lookScenes:)`; vùng phụ đề theo Cảnh (`captionPlacements`) đi kèm gói phụ đề (`CaptionsPush`, `setCaptions(_:lookPlacements:)`). Danh sách cần có gồm media của cảnh kênh riêng. Tên Cảnh (dựng sẵn và thư viện) tính lại khi `contentRevision` đổi, gửi `NodeHub.setLookNames`; tên lần cuối của Cảnh đã xoá giữ trong bộ nhớ để hiện "… (đã xoá)". Ô chọn ở `NodesSettingsTab` gọi `NodeBridge.setLook` (`NodeRouter.setChannel`, trần 4 Cảnh riêng: Cảnh mới khoá trong danh sách khi đủ 4), "Sửa Cảnh…" và "Tạo Cảnh mới…" mở trình soạn Cảnh (`OutputLookEditorWindow`). Ảnh nhỏ của từng màn (xem trước = đầu ra) dựng ngoài luồng chính bằng `RenderEngine.renderOffscreen` 256×144, chỉ khi thẻ mở, chỉ kênh có cảnh đổi. Cảnh riêng không còn: cảnh báo nhẹ khoá `node-look-missing.<máy>.<màn>`.

TM.7b: "Đổi đồng khung" (mẫu `settings-sync`, đặc tả `plans/giai-doan-2b/TM.7b-doi-dong-khung.md`). Công tắc chung `NodeHostSettings.frameSync` (mặc định tắt, `NodeBridge.setFrameSync`). `AppSceneSink.outputDelay` hỏi `NodeBridge.outputApplyAt` (luồng chính, không `await`): bật và có máy con đang nối (`statuses`, đọc mỗi giây) thì `NodeHostFrameSync` cấp mốc +100 ms không lùi; `onOutputs` mang mốc, `publish(_:applyAt:)` đưa mốc vào hộp thư (`OutputPush`, `LookPush`) tới `NodeHub.publish(..., applyAt:)`; `AppSceneSink` hoãn ba lệnh `engine.setScene` và `onScenes` tới mốc bằng tác vụ luồng chính (bộ đếm thế hệ). Bản xem trước, phụ đề kính mờ, mốc vị trí video không hoãn.

TM.12: camera cắm ở máy con gửi về máy chủ. `CaptureSourcesController.updateDemand` không đưa nguồn `.nodeCamera` cho `CameraCaptureSupervisor` mà lập `NodeUplinkDemand` (đang lên hình `.onAir`, "Luôn sẵn sàng" `.keepWarm`, xem trước ở hộp Thêm camera `.preview`) gửi `NodeBridge.setUplinkDemand` (`AppEnvironment`, `onNodeCameraDemand`). Nhịp 1 giây (`updateUplinks`) lập `NodeUplinkPlanner.plan` từ tình trạng máy con (`NodeUplinkNodeState(status:)`, công tắc và danh sách camera trong báo cáo), tối đa 2 camera, gửi `uplinks` riêng từng máy con (`NodeHub.setUplinks`), cho `NodeUplinkReceiver` biết nguồn nào nhận từ máy nào (`setRequested`), gỡ khỏi hub nguồn thôi được cần. `takeover` truyền `uplinks:` và `receive`, `close` của kết nối cho `NodeConnection.serve` (`POST /node/uplink/<id>`, `101` rồi đọc bản ghi). Camera bị giữ (`uplinkHeld`, lý do `NodeUplinkHoldReason`): cảnh báo khoá `node-uplink-budget` (quá 2) và `node-uplink.<mã nguồn>` (máy con mất liên lạc quá 15 giây, chưa cho dùng, chưa có quyền, camera không còn). TM.9 chỉ chuyển tiếp camera máy con khi có máy con **khác** dùng nó (`withoutOriginOnly`); máy con gốc vẽ khung tại chỗ.

## Kiểu chính

`NodeBridge`, `NodeInputRelay`, `NodeInputEncoder`, `NodeInputDecoder`, `NodeUplinkReceiver`, `NodeKeychainStore`, `NodesSettingsTab`, `NodeIndicator`

## Tệp nguy hiểm

Không. Ba lời gọi trong `Environment/AppEnvironment.swift`: `nodes.startIfEnabled` sau `openLibrary`, `sink.onOutputs` khi mở thư viện, `nodes.shutdown()` trước `library?.flush()`.

## Test

Phần thuần ở `Packages/TrinhChieuCore/Tests/NodeSyncTests/NodeHostTests.swift`, `NodeConnectionTests.swift`; đường chung với remote ở `Packages/TrinhChieuCore/Tests/ControlWebTests/RemoteConnectionTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `NodeBridge.swift` | `NodeBridge`: Máy chủ của Máy con (TM.5): bật tắt, gắn `/node/…` vào máy chủ chung và quảng bá Bonjour, chép cảnh đầu ra cho `NodeHub`, nhịp 1 giây (tình trạng, `NodeRow`, cảnh báo qua ân hạn 15 giây, nhịp giữ kết nối, lưu Keychain), lập Danh sách cần có ở hàng đợi riêng, giới hạn chép media khi LIVE; ghép, gán vai, gỡ; dòng cho Kiểm tra trước giờ; TM.10: chép phụ đề lớp hiệu ứng cho máy con (`publishCaptions`, `clearCaptions`); TM.9: lập kế hoạch chuyển tiếp Nguồn vào (`updateRelay`), công tắc `setRelayInputs`, tên nguồn từng máy con nhận và nguồn giữ hình cũ; TM.8: dựng và phát cảnh kênh riêng (`renderLooks`), gán Cảnh riêng (`setLook`), tên Cảnh, ảnh nhỏ từng kênh, cảnh báo Cảnh đã xoá. |
| `NodeIndicator.swift` | `NodeIndicator`, `NodePopover`: cụm máy con trên thanh công cụ (đèn xanh, vàng, đỏ và số máy đang nối; chỉ hiện khi bật và đã ghép) và bảng nhỏ từng máy kèm nút mở Cài đặt › Máy con. |
| `NodeInputDecoder.swift` | `NodeInputFrameSource`, `NodeInputDecoder`: giải nén H.264 phần cứng một nguồn (không lùi về phần mềm) thành texture Metal BGRA qua `CVMetalTextureCache`, nguồn khung giữ khung cuối dưới khoá; dùng chung cho TM.9 ở máy con (`NodeMode/NodeInputLink`) và camera máy con gửi về máy chủ (TM.12). |
| `NodeInputEncoder.swift` | `NodeInputEncoder`, `NodeInputSurfaceCopier`: một phiên nén H.264 phần cứng (VideoToolbox) cho một Nguồn vào chuyển tiếp (TM.9): High AutoLevel, thời gian thực, không khung B, khoá mỗi 2 giây, gửi bản ghi cấu hình (SPS, PPS) trước mỗi khung khoá; lỗi thì báo một lần. Kèm `nodeInputPixelBuffer(of:copier:)`: khung `InputFrame` thành `CVPixelBuffer` (IOSurface hoặc chép GPU sang bể), dùng chung cho TM.9 và camera máy con gửi về (TM.12). |
| `NodeInputRelay.swift` | `NodeInputRelay`, `KeyFrameMailbox`: chuyển tiếp Nguồn vào sang máy con (TM.9): hàng đợi riêng theo nhịp 30 hay 15 khung/giây, lấy khung mới nhất từ `InputFrameHub`, IOSurface hoặc chép GPU sang bể `CVPixelBuffer`, nén khi có người nhận, nhịp giữ kết nối, đẩy vào `NodeInputFanout`; lỗi một nguồn chỉ tắt nguồn đó. |
| `NodeKeychainStore.swift` | `NodeKeychainStore`: danh sách máy con đã ghép kèm mã thiết bị trong Keychain (mục `TrinhChieu.node`), đọc ghi ở nền có thời hạn; hỏng hay quá hạn thì coi như chưa ghép và báo nhẹ. |
| `NodeUplinkReceiver.swift` | `NodeUplinkReceiver`, `DeliverForward`: nhận camera máy con gửi về (TM.12, máy chủ): bọc `NodeUplinkIntake` của lõi (`404`, `409`, `503`), mỗi nguồn một làn giải nén tuần tự bằng `NodeInputDecoder`, khung vào `InputFrameHub` của máy chủ dưới đúng mã nguồn; làn chậm thì bỏ tới khung khoá; kết nối đóng thì giữ khung cuối, chỉ gỡ khi thôi được cần. |
| `NodesSettingsTab.swift` | `NodesSettingsTab`, `NodeBlock`, `NodePairRequestView`: Cài đặt › Máy con theo mẫu `design/nodes.html`: công tắc Máy chủ, yêu cầu ghép kèm ô mã 6 số và lời báo sai mã, máy con đã ghép (vai từng màn, ảnh nhỏ, Cảnh đầu ra riêng và Sửa Cảnh…, độ lệch, bản, media, phông, nguồn vào, gỡ), trạng thái rỗng, chép cả thư viện; `NodeLookContext`. |

<!-- /ban-do:tep -->
