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

## Kiểu chính

`NodeBridge`, `NodeKeychainStore`, `NodesSettingsTab`, `NodeIndicator`

## Tệp nguy hiểm

Không. Ba lời gọi trong `Environment/AppEnvironment.swift`: `nodes.startIfEnabled` sau `openLibrary`, `sink.onOutputs` khi mở thư viện, `nodes.shutdown()` trước `library?.flush()`.

## Test

Phần thuần ở `Packages/TrinhChieuCore/Tests/NodeSyncTests/NodeHostTests.swift`, `NodeConnectionTests.swift`; đường chung với remote ở `Packages/TrinhChieuCore/Tests/ControlWebTests/RemoteConnectionTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `NodeBridge.swift` | `NodeBridge`: Máy chủ của Máy con (TM.5): bật tắt, gắn `/node/…` vào máy chủ chung và quảng bá Bonjour, chép cảnh đầu ra cho `NodeHub`, nhịp 1 giây (tình trạng, `NodeRow`, cảnh báo qua ân hạn 15 giây, nhịp giữ kết nối, lưu Keychain), lập Danh sách cần có ở hàng đợi riêng, giới hạn chép media khi LIVE; ghép, gán vai, gỡ; dòng cho Kiểm tra trước giờ; TM.10: chép phụ đề lớp hiệu ứng cho máy con (`publishCaptions`, `clearCaptions`). |
| `NodeIndicator.swift` | `NodeIndicator`, `NodePopover`: cụm máy con trên thanh công cụ (đèn xanh, vàng, đỏ và số máy đang nối; chỉ hiện khi bật và đã ghép) và bảng nhỏ từng máy kèm nút mở Cài đặt › Máy con. |
| `NodeKeychainStore.swift` | `NodeKeychainStore`: danh sách máy con đã ghép kèm mã thiết bị trong Keychain (mục `TrinhChieu.node`), đọc ghi ở nền có thời hạn; hỏng hay quá hạn thì coi như chưa ghép và báo nhẹ. |
| `NodesSettingsTab.swift` | `NodesSettingsTab`, `NodeBlock`, `NodePairRequestView`: Cài đặt › Máy con theo mẫu `design/nodes.html`: công tắc Máy chủ, yêu cầu ghép kèm ô mã 6 số và lời báo sai mã, máy con đã ghép (vai từng màn, độ lệch, bản, media, phông, nguồn vào, gỡ), trạng thái rỗng, chép cả thư viện. |

<!-- /ban-do:tep -->
