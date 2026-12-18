# App/NodeMode: Chế độ máy con

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `node`.

## Việc

Phía máy con của tính năng Máy con (TM.6; giao thức `docs/giao-thuc-may-con.md`, mẫu `design/nodes.html` các trạng thái `node-*`). Máy ở Chế độ máy con (`AppSettings.appMode == .node`) chỉ nhận cảnh từ Máy chủ và vẽ lên màn của nó.

Tách chế độ lúc khởi động (`TrinhChieuApp.swift`, `AppLaunch`): đọc `AppSettings` một lần. Chưa chọn thì hiện `AppModeChooser` (mẫu `node-welcome`); chế độ đầy đủ thì `RootView` như cũ; Chế độ máy con thì `NodeModeRoot`, và `AppEnvironment.start()` không bao giờ được gọi: không thư viện, remote web, trang phụ đề, Zoom, đèn, ghi hình hay Máy chủ của Máy con. `AppEnvironment` vẫn được tạo (thụ động) vì menu và cảnh Cài đặt dùng chung. Đổi chế độ khi đang chạy thì mở lại ứng dụng (`AppRelaunch`); lần chọn đầu chuyển thẳng.

Luồng: `NodeSession` chạy `NodeClient` (lõi) bằng mạng thật: Bonjour (`NodeMasterBrowser`, hoặc địa chỉ tay nhập ở khối "Nhập địa chỉ máy chủ…" của cửa sổ máy con, lưu ở `NodeModeSettings.masterAddress`, cài đặt cũ đọc khoá `UserDefaults` `TCNodeMasterAddress`; bấm Nối thì `NodeModeController.connectManually` thử ngoài luồng chính bằng `NodeManualAddress.probe`, chỉ `410` là máy chủ, rồi `NodeSession.useManual`), yêu cầu và luồng SSE (`NodeHTTP`, `NodeHTTPExchange`), hẹn giờ. `NodeModeController` nhận hiệu ứng: cảnh vào `RenderEngine` riêng (cả bản xem trước), vai vào `OutputRouter` riêng qua `NodeScreenPlan` (mỗi màn một đầu ra), màn ghép và màn chờ (`NodeScreenCards`), mã thiết bị vào Keychain (`NodeCredentialStore`, mục `TrinhChieu.nodeClient`, không ra `.tccfg`, không ghi nhật ký), Danh sách cần có vào `NodeMediaSyncer` (lõi) chép ở nền vào `~/Library/Application Support/TrinhChieu/NodeCache/media`, tệp đủ thì `NodeMediaLocator` cho lõi dựng hình thấy. Màn chắn (TR.3) nối như ở chế độ đầy đủ. Mất máy chủ, máy chủ thoát, khác phiên bản: đầu ra giữ khung cuối, chỉ cửa sổ máy con báo. TM.7: tiếng theo "Tiếng trên máy con" của máy chủ (`config`, mặc định tắt); `bye` kèm "Về đen" thì mọi đầu ra về đen; khớp vị trí video mỗi 250 ms (`VideoSyncBook` của lõi, hook `RenderEngine.videoPlaybackStates`, `setVideoRate`, `seekVideo`), ghi nhật ký độ lệch mỗi 10 giây; video giải mã hỏng thì cách ly tệp (`NodeMediaSyncer.quarantine`); Ảnh thử (`NodeTestPatternWindows`); luồng SSE có trần 16 MB; "Rời máy chủ này…" gửi `POST /node/leave`. TM.10: phụ đề lớp hiệu ứng (kính mờ) như màn LED: `NodeModeController` giữ một `CaptionOverlay` (`Interpretation/CaptionOverlay.swift`, cùng mã với máy chủ), nhận `captions` thì vẽ lên `RenderEngine.overlayHosts(for: .program)` (cửa sổ đầu ra và ô xem trước), vẽ lại khi màn hay vai đổi; bỏ khi `off`, `bye`, bị thu hồi, rời máy chủ, không còn màn vai Đầu ra chính; mất máy chủ thì bỏ sau 10 giây theo `NodeCaptionExpiry` (nhịp 1 giây). TM.9: Zoom và camera trên máy con: `NodeInputReceiver` (giữ `InputFrameHub` truyền vào `RenderEngine(mediaLocator:inputs:)`) mở một luồng `GET /node/input/<id>` (`NodeInputLink`, nối lại theo `NodeReconnectPolicy`, 404 thử lại sau 5 giây, 503 theo Retry-After) cho mỗi nguồn vừa có trong cảnh đang chiếu (`NodeSceneGate.sceneInputs`) vừa có trong sự kiện `inputs`; đóng trễ 5 giây theo `NodeInputSubscriptions` (lõi). `NodeInputDecoder` giải nén H.264 phần cứng (không lùi về phần mềm) thành texture Metal BGRA qua `CVMetalTextureCache`; `NodeInputFrameSource` mang đúng mã nguồn của máy chủ nên lõi dựng hình vẽ như nguồn tại chỗ. Hỏng 3 khung liền, im 10 giây, bản ghi sai thì nối lại, giữ khung cuối; tập nguồn đang có hình gửi `NodeClientEvent.inputsReceiving` để không báo thiếu nguồn. Mặt nạ tách người (cutout) chưa chạy trên máy con. TM.8 PR 2: máy con gửi `X-Node-Channels` (`NodeClient(acceptsLooks: true)`); mỗi kênh một vai dựng hình theo `NodeChannelRoles` (kênh riêng mượn vai trống của `RenderEngine`, đổi vai thì vẽ lại cảnh đã có ở vai mới), `OutputAssignment` của từng màn theo vai của kênh màn đó (`renderRole`); phụ đề kính mờ theo kênh, một `CaptionOverlay` mỗi vai; cửa sổ máy con hiện "Cảnh: …" dưới tên vai (`lookLine`, tên từ `NodeAssignment.lookNames`) và "Đang nhận N nguồn hình". Địa chỉ máy chủ nhập tay trên giao diện chưa làm (mẫu chưa có ô).

## Kiểu chính

`NodeModeController`, `NodeSession`, `NodeHTTP`, `NodeInputReceiver`, `NodeInputDecoder`, `NodeInputLink`, `NodeHTTPExchange`, `NodeMasterBrowser`, `NodeCredentialStore`, `NodeMediaLocator`, `NodeScreenCards`, `NodeTestPatternWindows`, `NodeTestPatternView`, `NodeModeWindow`, `AppModeChooser`

## Tệp nguy hiểm

Không. Phần chung với chế độ đầy đủ: `TrinhChieuApp.swift` (`AppLaunch`, `AppDelegate.nodeMode`).

## Test

Phần thuần ở `Packages/TrinhChieuCore/Tests/NodeSyncTests/NodeModeTests.swift` (chia màn, chữ, địa chỉ, luật tải media, đồng bộ nối tiếp) và `NodeClientTests.swift`; chuyển cài đặt ở `App/TrinhChieuTests/AppSettingsTests.swift` (`appModeMigration`).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `NodeCredentialStore.swift` | `NodeCredentialStore`: mã thiết bị của máy con trong Keychain (mục `TrinhChieu.nodeClient`, khác mục của máy chủ), đọc ghi ở nền có thời hạn; hỏng hay quá hạn thì coi như chưa ghép. |
| `NodeHTTP.swift` | `NodeHTTP`, `NodeHTTPExchange`, `NodeHTTPMediaTransport`: `URLSession` riêng có thời hạn (yêu cầu 10 giây, luồng SSE 45 giây, media 20 giây); lượt nhận theo khúc bằng bộ uỷ quyền riêng của từng tác vụ; đường tải media cho `NodeMediaSyncer`; trần byte chưa xử lý của luồng SSE (`NodeStreamOverflow`, TM.7). |
| `NodeInputReceiver.swift` | `NodeInputReceiver`, `NodeInputFrameSource`, `NodeInputDecoder`, `NodeInputLink`: nhận Nguồn vào máy chủ chuyển tiếp (TM.9): mở, đóng luồng theo cảnh đang chiếu, giải nén H.264 phần cứng thành texture Metal, đăng ký vào `InputFrameHub` của lõi dựng hình máy con; nối lại, giữ khung cuối khi đứt. |
| `NodeMasterBrowser.swift` | `NodeMasterBrowser`: Bonjour `_trinhchieu-node._tcp` bằng `NWBrowser` kèm TXT, hỏi địa chỉ thật (ưu tiên IPv4, hạn 5 giây), tự mở lại sau 5 giây khi hỏng. |
| `NodeMediaLocator.swift` | `NodeMediaLocator`: `MediaLocator` của lõi dựng hình máy con, tra tệp đã chép đủ (bảng thay nguyên khối dưới khoá). |
| `NodeModeController.swift` | `NodeModeController`, `AppRelaunch`: điều phối Chế độ máy con: lõi dựng hình và `OutputRouter` riêng, vai theo `NodeScreenPlan`, Màn chắn, Keychain, chép media ở nền, sức khoẻ khung hình, rời máy chủ, về chế độ đầy đủ, tự mở khi đăng nhập (`SMAppService`); TM.7: khớp vị trí video, tiếng, Khi máy chủ thoát, Ảnh thử, cách ly video hỏng; TM.10: phụ đề lớp hiệu ứng (`CaptionOverlay`), tự mờ khi mất máy chủ; TM.9: nối `NodeInputReceiver` (nguồn cảnh dùng, máy chủ và mã thiết bị, sự kiện `inputs`); TM.8: vai dựng hình theo kênh, phụ đề theo kênh. |
| `NodeModeWindow.swift` | `NodeModeRoot`, `NodeModeWindow`, `AppModeChooser`, `NodeModeSettingsView`: cửa sổ tình trạng máy con (mẫu `node-window*`, kể cả `node-window-look`), màn chọn chế độ lần đầu (mẫu `node-welcome`), trang Cài đặt nhỏ ở Chế độ máy con. |
| `NodeScreenCards.swift` | `NodeScreenCards`, `NodeScreenCardView`, `NodeTestPatternWindows`, `NodeTestPatternView`: màn ghép (mã 6 số, đếm 5 phút) và màn chờ gán vai trên từng màn, cửa sổ đen mức `.screenSaver`, chừa 1/6 dưới (mẫu `node-pairing*`, `node-paired-waiting`); Ảnh thử trên từng màn (TM.7). |
| `NodeSession.swift` | `NodeSession`: chạy `NodeClient` bằng mạng thật: hàng sự kiện không gọi lồng, yêu cầu, luồng SSE, hẹn giờ, Bonjour và địa chỉ tay (`manualEndpoint`, `useManual`); bỏ kết quả của yêu cầu đã huỷ; hẹn giờ `.apply` ("Đổi đồng khung", TM.7b) ngủ với dung sai 1 ms. |

<!-- /ban-do:tep -->
