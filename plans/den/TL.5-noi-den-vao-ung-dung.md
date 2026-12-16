# TL.5 Nối đèn vào ứng dụng: công tắc mảng Đèn, dây USB-DMX, Cài đặt › Đèn, ô Đèn ở Trực tiếp, cửa sổ Cảnh đèn

**Đặc tả:** Fable 5.2 (2026-12-17 giờ VN) · **Code:** Opus 5.5 · **Phụ thuộc:** TL.1, TL.2, TL.3 đã merge (#293 và PR gộp 16/12); mẫu TL.4m `design/lighting.html` Phuoc duyệt 2026-12-17 ("Duyệt như mẫu") · **Ước lượng:** 5,5 ngày, năm PR (mục 9) · **Chạy:** PR 1 Linux, PR 2 đến 5 Mac · **Phạm vi:** bản gọn ở [README mục 0](README.md).

Lời Phuoc: "Ẩn toggle module đèn" (2026-12-16); "Chưa mua dây" (2026-12-16); "chạy mượt, chống treo, crash"; "rớt thiết bị ngoại vi thì gắn vào chạy tiếp liền" (2026-12-01).

Sau task này: bật công tắc "Dùng điều khiển đèn" thì Hệ thống tự nhận dây USB-DMX, gán địa chỉ 18 đèn trong Cài đặt, soạn Cảnh đèn trong cửa sổ riêng, bấm cảnh ở màn Trực tiếp. Tắt công tắc (mặc định) thì Hệ thống như chưa từng có mảng Đèn. Đèn tự đổi theo trang và mục là TL.8.

## 1. Mục tiêu và ranh giới

Có:

- Công tắc mảng Đèn, **mặc định tắt**. Tắt: không ô Đèn, không cửa sổ và mục menu Cảnh đèn, không mở dây, không gửi gì, không đọc `lighting/`, không ghi sổ đèn. Tắt khi đang chạy: đèn **giữ khung cuối**, không tối.
- Vòng đời của bộ ba `LightingController` + `LightingRunner` + `LightingStore`/`LightingJournal` trong ứng dụng; nhịp `settle()` 4 lần mỗi giây.
- Tự tìm dây USB-DMX, nhớ dây, rút rồi cắm lại là chạy tiếp trong 2 giây, cảnh báo nhẹ ở màn điều khiển.
- Cài đặt › Đèn (tab giữa Phiên dịch và Từ xa): công tắc, dây, Thử kênh, bảng Giàn đèn, Nhóm đèn, cách thoát.
- Ô Đèn ở màn Trực tiếp; cửa sổ "Cảnh đèn" (soạn, Xem thử trên đèn).
- Nhóm "Đèn" trong tệp cấu hình `.tccfg`.

Không làm:

- `LightingSink` trong `CoreModel`, Cảnh đèn khi vào mục, hành động theo trang, Thao tác nhanh, ⌘K, phím tắt gán được, điểm Kiểm tra trước buổi nhóm: **TL.8** (TL.5 chỉ để sẵn số liệu, mục 4.9).
- Đường mạng sACN, Art-Net trên giao diện (mục 3.5). Trình tạo loại đèn, nhập loại đèn, Chuỗi đèn, Mẫu đèn, hiệu ứng.
- Sửa `CoreModel`, `ShowCommand`, `ShowState`, `LibraryStore`.

Phần ô Đèn ở Trực tiếp vốn ghi ở dòng TL.8 của README mục 0; mẫu đã duyệt nên làm luôn ở đây (PR 4), TL.8 phần Mac giảm tương ứng khoảng 0,75 ngày.

## 2. Hiện trạng (đối chiếu mã trên `main`, 2026-12-17)

| Điểm | Mã hiện có | Hệ quả cho TL.5 |
| --- | --- | --- |
| Bộ điều phối | `LightingController` (`@MainActor @Observable`): `load(now:)`, `send(_:)`, `settle()`, `prepareForExit(_:)`; một thuộc tính `state: LightingState` | Giao diện đọc `state`, gửi `LightingCommand`. `state` chỉ đổi khi có lệnh hoặc dọn, không đổi theo từng nhịp mờ |
| Vòng gửi | `LightingRunner` (luồng riêng 40 Hz, tuân `LightingSnapshotSink`): `start()`, `stop(mode:)`, `meter()`, `healthSummary()`; dựng đường gửi qua `TransportFactory` theo `snapshot.rig.routes` | Ứng dụng truyền hàm dựng đường gửi; đường xuất phải có mặt trong `rig.routes` của ảnh chụp |
| Dây ENTTEC | `EnttecProTransport(serial:locate:)`: `locate` là hàm ứng dụng truyền vào, được gọi **trên luồng gửi** mỗi giây khi đang mất dây; tự `.down` rồi tự mở lại | `locate` phải rẻ, không chặn, an toàn luồng. **Chưa có bộ tìm dây nào** ngoài `SerialPort.candidatePorts()` (lọc `/dev/cu.usbserial*`); `dmx-probe` lấy cổng đầu tiên |
| Mã hoá ENTTEC | `EnttecProPacket.sendDMX` | Chưa có lệnh hỏi số máy của dây (nhãn 10 của "DMX USB Pro Widget API"): thêm ở PR 1 để biết cổng nối tiếp có đúng là dây USB-DMX không |
| Sổ đèn | `LightingJournal` là lớp có khoá (không phải actor như TL.3 ghi); `read()` **đọc đĩa đồng bộ** và `LightingController.load` gọi nó trên luồng chính | Bật công tắc giữa buổi nhóm sẽ đọc đĩa trên luồng chính: sửa ở PR 1 (mục 4.6) |
| Đường xuất trong giàn | `LightRig.routes` nằm trong `lighting/rig.json` (thư viện); `RigValidator` báo `universeWithoutRoute` khi không có đường xuất | Dây là của máy, không phải của thư viện: mục 3.3 |
| Màn Trực tiếp | **Không còn cột phải.** Từ T1.20 phương án B, Phiên dịch là một ô của dải màn hình trên cùng (`LiveMonitorBand`, `App/TrinhChieu/Live/MonitorBand.swift`); cửa sổ hẹp hơn 1700 thì gộp thành ô thẻ (`BandTabs`) | Mẫu TL.4m vẽ ô Đèn "ở cột phải, dưới Phiên dịch": phải ánh xạ sang dải (mục 3.6) |
| Cài đặt | `AppSettings` một khoá `app.settings.v1`, đọc khoan dung từng trường; mẫu công tắc bật tắt một mảng: `RemoteBridge.setEnabled` / `startIfEnabled` | `LightingSettings` là một trường mới của `AppSettings`, vòng đời theo mẫu `RemoteBridge` |
| Quyền | Ứng dụng không chạy trong sandbox; `Info.plist` đã có `NSLocalNetworkUsageDescription` (cho remote web) | Mở `/dev/cu.usbserial-*` không cần entitlement, không hộp hỏi quyền. Bản gọn không dùng mạng nên không phát sinh quyền Mạng cục bộ cho đèn |
| Gói mang đi | Chưa có mã xuất Gói mang đi | Việc "kiểm Gói mang đi có chép `lighting/`" (TL.3 mục 12) chưa làm được: ghi vào `docs/de-xuat.md`, không thuộc TL.5 |

## 3. Các quyết định, kèm phương án

### 3.1 Cờ bật tắt mảng Đèn nằm ở đâu

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. `AppSettings.lighting.isEnabled`, theo máy (khuyến nghị)** | Máy soạn bài ở nhà mở cùng thư viện không tự gửi đèn; cùng chỗ với mọi công tắc khác; đi được trong `.tccfg` | Đổi máy chiếu phải bật lại một lần (hoặc nhập `.tccfg`) |
| B. Trong thư viện (`lighting/settings.json`) | Đi theo thư viện | Máy nào mở thư viện cũng mở dây và gửi đèn: nguy hiểm khi máy thứ hai cắm chung dây |
| C. `@AppStorage` rời | Ít mã nhất | Không vào `.tccfg`, không qua `SettingsStore`, khó test |

**Chọn A.** Mọi thiết lập theo máy của đèn gom vào một kiểu `LightingSettings` (mục 4.1).

### 3.2 Vòng đời khi bật, tắt công tắc

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Bật thì dựng phiên đèn (`LightingSession`), tắt thì huỷ hẳn (khuyến nghị)** | Tắt là sạch thật: không luồng 40 Hz, không mở cổng, không đọc ghi tệp nào; đúng lời "ẩn"; dây được nhả cho phần mềm khác | Bật lần đầu mất vài chục mili giây đọc `lighting/` ở nền |
| B. Luôn dựng lúc mở app, tắt chỉ ẩn giao diện và không `start()` vòng gửi | Bật tức thì | Vẫn đọc tệp, vẫn có đối tượng sống và sổ; một lỗi của mảng đèn chạm được máy không dùng đèn |

**Chọn A.** Chi tiết:

- **Bật:** dựng phiên ở nền, `load`, chạy vòng gửi. Vòng gửi vẫn không gửi gì cho tới khi có nguồn (quy tắc an toàn 2): bật công tắc không làm đèn đổi.
- **Tắt khi đang chạy:** nhả Xem thử nếu đang bật (chờ 0,3 giây), ghi sổ, `runner.stop(.hold)`, đóng cổng, huỷ phiên. Dây có chip tự phát tiếp khung cuối nên đèn giữ nguyên. Không bao giờ gửi khung 0.
- **Bật lại sau khi bạn tự tắt:** không tự gửi gì; chỉ hiện lời mời "Cảnh đèn lần trước: …" (cần chính sách khôi phục mới, mục 4.6). Lý do: tắt công tắc là bạn trao đèn cho bàn cũ, bật lại không được giật đèn về cảnh cũ.
- **Mở lại sau khi thoát đột ngột lúc đang bật:** theo TL.3 mục 7.3 (dưới 12 giờ tự về đúng cảnh).
- **Đổi thư viện khi đang bật:** dừng phiên kiểu giữ khung, dựng phiên mới với thư viện mới, chính sách "chỉ mời".
- **Thoát bình thường:** theo `LightingSettings.exitMode` (mục 4.5).

### 3.3 Tìm và nhớ dây USB-DMX

Trên macOS dây có chip FTDI hiện thành `/dev/cu.usbserial-<đuôi>`; đuôi là số máy của chip nếu có, không thì là vị trí cổng USB. "Tên dây" trong đặc tả này là phần đuôi đó.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. IOKit: liệt kê thiết bị USB, lọc theo hãng FTDI, lấy số sê-ri | Tên đẹp, có thông báo cắm rút tức thì | Chỉ Mac, không test được trên Linux; thêm một lớp nghe thiết bị thứ hai cạnh `DeviceWatcher`; dây tương thích không chắc cùng mã hãng |
| **B. Dò `/dev` mỗi giây ở nền, hỏi số máy bằng lệnh của chính dây, tự chọn khi chỉ có một dây, nhớ theo tên (khuyến nghị)** | Thuần POSIX, test trọn trên Linux bằng `openpty`; không phụ thuộc mã hãng USB; phép hỏi số máy phân biệt được dây USB-DMX với cổng nối tiếp khác | Chậm tối đa 1 giây khi cắm; dây tương thích rẻ có thể không trả lời phép hỏi (xử lý bên dưới) |
| C. Bắt bạn chọn cổng bằng tay | Rõ ràng | Trái mẫu "Cắm vào là tự nhận"; người trực không biết `/dev` là gì |

**Chọn B.** Quy tắc chọn (hàm thuần `DMXCableResolver`):

1. Bạn đã chọn cố định một dây (`cable = .fixed(tên)`): dùng đúng dây đó; vắng thì chờ, không lấy dây khác.
2. `cable = .automatic` (mặc định): trong các cổng ứng viên, dây **đã xác nhận** là dây trả lời phép hỏi số máy, hoặc có tên nằm trong `confirmedCables` (bạn từng bấm "Dùng dây này"). Đúng một dây đã xác nhận: dùng. Nhiều hơn một: không tự chọn, Cài đặt hiện danh sách để bạn chọn. Không có dây đã xác nhận nhưng có cổng nối tiếp lạ: **không ghi gì vào cổng đó**, Cài đặt hiện "Thấy cổng … nhưng chưa chắc là dây USB-DMX" kèm nút "Dùng dây này".
3. Dây đang dùng bị rút: giữ lựa chọn, báo rớt; thấy lại đúng tên thì dùng tiếp. Ở chế độ tự động, cắm sang cổng USB khác (tên đổi theo vị trí) vẫn nhận lại nếu đó là dây đã xác nhận duy nhất.

Lý do không tự ghi vào cổng lạ: 513 byte DMX mỗi 25 ms đổ vào một thiết bị nối tiếp khác (bộ điều khiển âm thanh, mạch tự làm) là rủi ro thật.

**Đường xuất nằm ở đâu.** Dây là của máy nên lựa chọn dây lưu trong `LightingSettings`, không ghi vào `lighting/rig.json`. Phiên đèn bọc nơi nhận ảnh chụp bằng `MachineRouteSink`: trước khi giao cho vòng gửi, thay `rig.routes` bằng **một** đường xuất cố định (mã hằng, Đường DMX 1, `.enttecPro`). `rig.routes` trong tệp được giữ nguyên, không dùng ở bản gọn. Hệ quả: không ghi thư viện vì chuyện dây; vấn đề `universeWithoutRoute` của `RigValidator` không hiện trên giao diện (thay bằng trạng thái dây); đèn đặt ở Đường DMX khác 1 nhận một vấn đề riêng "Bản này chỉ gửi Đường DMX 1".

### 3.4 Luồng và nhịp

- `LightingController` trên luồng chính. `LightingRunner` trên luồng riêng của nó. `DMXCableMonitor` trên một hàng đợi nền riêng (dò `/dev`, hỏi số máy có thời hạn 300 ms). `LightingStore`, `LightingJournal` ghi ở nền như sẵn có.
- Một `Task` trên luồng chính gọi `session.tick()` mỗi 250 ms khi mảng Đèn bật: `controller.settle()` rồi đọc `runner.healthSummary()` và kết quả dò dây, tính `LightingLinkStatus`. Mỗi lần dưới 1 ms, không đụng đĩa. Luồng chính đứng thì chỉ dọn chậm và trạng thái dây cập nhật chậm; đèn không đổi.
- Hàm `locate` giao cho `EnttecProTransport` chỉ đọc một hộp có khoá (`CableBox`) do bộ dò cập nhật: không liệt kê thư mục, không hỏi số máy trên luồng gửi.
- Không dùng `takeFinishedReleases()` của vòng gửi (bộ điều phối tự dọn theo TL.3).

### 3.5 Đường mạng sACN, Art-Net trên giao diện

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Ẩn hẳn ở bản gọn; hàm dựng đường gửi của ứng dụng chỉ dựng dây USB-DMX (khuyến nghị)** | Đúng lời "không muốn mua bộ chuyển"; không hộp hỏi quyền Mạng cục bộ vì đèn; không có đường chưa thử tay nào chạy trong buổi nhóm; giao diện đúng mẫu đã duyệt | Muốn dùng mạng phải thêm một PR nhỏ về sau |
| B. Thêm mục "Nâng cao" chọn sACN, Art-Net | Sẵn cho ngày mua bộ chuyển | Giao diện chưa có mẫu duyệt; đường chưa thử tay; thêm ca lỗi quyền |

**Chọn A.** Mã lõi sACN, Art-Net giữ nguyên, `dmx-probe` vẫn thử được.

### 3.6 Ô Đèn đặt ở đâu trên màn Trực tiếp

Mẫu duyệt vẽ ô Đèn ở cột phải dưới Phiên dịch, nhưng màn thật không còn cột phải (mục 2).

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một ô mới `lighting` của dải màn hình, ngay sau ô Phiên dịch, gập được; cửa sổ hẹp: thêm thẻ "Đèn" vào ô thẻ (khuyến nghị)** | Giữ đúng ý mẫu "cạnh Phiên dịch, gập được, không rời màn Trực tiếp"; dùng lại cơ chế gập, đèn báo trên thanh gập; nội dung ô y như mẫu (bề rộng 232 dùng bản hẹp của mẫu, rộng hơn dùng bản đầy đủ) | Dải thêm một ô: ở 1920 khung LED co lại nếu mọi ô cùng mở (cơ chế co sẵn có, không dưới 240) |
| B. Dựng lại cột phải chỉ cho ô Đèn | Giống ảnh mẫu từng điểm | Đảo quyết định T1.20 Phuoc đã chọn; mất bề ngang của lưới trang |
| C. Bảng nổi mở từ một nút trên dải | Không tốn chỗ | Thêm một lần bấm lúc đang nhóm; cảnh đang chạy không luôn trong tầm mắt |

**Chọn A.** Ô chỉ có mặt khi mảng Đèn bật; mặc định mở. Đây là chỗ lệch mẫu có chủ đích, cần Phuoc nhìn lại trên máy thật (mục 11 câu 1).

### 3.7 Giao diện đọc trạng thái mà không vẽ lại cả dải

`LightingController.state` là một giá trị duy nhất nên mọi view đọc nó đều vẽ lại khi có lệnh. Quy tắc:

- `LiveMonitorBand` chỉ đọc `environment.lighting.isEnabled` (để thêm bớt ô). Đèn báo trên thanh gập là view con riêng đọc `linkStatus`.
- Trong ô: mỗi nút cảnh là view nhận giá trị (`SceneSummary`, đang chạy hay không, đang chuyển hay không) và `Equatable`, để lệnh không liên quan không vẽ lại lưới.
- Thanh tiến độ chuyển cảnh và "1,2 / 2 giây": `TimelineView` chỉ chạy khi đang trong quãng mờ, tính từ `startedAt`, `fadeIn` và `LightingClock`; hết quãng mờ thì dừng. Không có đồng hồ nền nào khi đèn đứng yên.
- Cần tổng: thanh trượt giữ giá trị cục bộ khi kéo, gửi `setGrandMaster` tối đa 30 lần mỗi giây và một lần khi thả.
- Chấm màu trên sơ đồ của cửa sổ Cảnh đèn vẽ từ `ScenePreview.swatches` và cảnh đang soạn (đúng thứ sẽ ra đèn kể cả khi chưa cắm dây, cùng tinh thần "xem trước = LED"); không đọc `runner.meter()` ở TL.5.

### 3.8 Cửa sổ Cảnh đèn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Cảnh `Window(id:)` của SwiftUI, như cửa sổ "Cảnh đầu ra" (khuyến nghị)** | Cùng mẫu với ba cửa sổ phụ sẵn có (`.restorationBehavior(.disabled)`); một bản duy nhất; kéo sang màn khác được | Mục tự sinh trong menu Cửa sổ phải gỡ để thay bằng mục có điều kiện |
| B. `NSPanel` nổi như bảng Phiên dịch | Luôn nổi trên cửa sổ chính | Trình soạn ba cột cần cửa sổ thật (đổi cỡ, phóng to) |
| C. Tờ (sheet) trên cửa sổ chính | Ít mã | Chặn màn Trực tiếp trong lúc soạn: không chấp nhận được khi đang nhóm |

**Chọn A.** Cỡ mặc định 1180 × 720, nhỏ nhất 960 × 600. Mục menu "Cảnh đèn…" (menu Cửa sổ) và nút "Soạn cảnh" của ô Đèn chỉ có khi mảng Đèn bật. Tắt công tắc khi cửa sổ đang mở: cửa sổ tự đóng. Người code kiểm trên macOS 15 cách gỡ mục menu tự sinh của cảnh `Window` (dự kiến `commandsRemoved()`); không được thì cửa sổ mở ra lúc mảng Đèn tắt chỉ hiện một dòng "Mảng Đèn đang tắt" và nút "Mở Cài đặt › Đèn".

### 3.9 An toàn của Xem thử trên đèn và Thử kênh

- Xem thử trên đèn mặc định **tắt** mỗi lần mở cửa sổ. Tự nhả (`preview(nil)`) khi: đóng cửa sổ, chuyển sang cảnh khác trong danh sách, tắt công tắc mảng Đèn, thoát ứng dụng. Đang bật thì ô Đèn ở Trực tiếp hiện dải "Đang xem thử trên đèn" kèm nút "Thôi xem thử", để người trực không tưởng cảnh đang chạy bị sai.
- Thử kênh (Cài đặt) dùng chính `preview` với một cảnh tạm chỉ có một dòng sửa riêng cho đèn đang thử (đèn màu: lần lượt đỏ, lục, lam; đèn hai màu: Sắc trắng 0 rồi 1; đèn chỉ có độ sáng: độ sáng 1). Không thêm lệnh lõi. Đóng bảng thử, rời tab, đóng cửa sổ Cài đặt: nhả. Lưu ý ghi trên bảng: lần thử đầu tiên là lúc Hệ thống bắt đầu gửi ra dây.
- Tắt đèn trên ô Đèn: giữ nút 0,5 giây hoặc `⇧` bấm (quy tắc an toàn 1 của README mục 7); "Bật lại đèn" bấm một lần.

### 3.10 Phím tắt

Không thêm phím tắt nào ở TL.5. Phím gán được đi qua `ControlAction` trong `CoreModel`, thuộc TL.8. F1 (Xoá tất cả) không đụng đèn.

## 4. Thiết kế

### 4.1 `LightingSettings` (target `Lighting`, thư mục `Settings/`)

```swift
public struct LightingSettings: Sendable, Hashable, Codable {
    public enum Cable: Sendable, Hashable, Codable { case automatic, fixed(String) }
    public enum ExitMode: Sendable, Hashable, Codable { case hold, restScene(UUID) }

    public var isEnabled: Bool            // mặc định false
    public var cable: Cable               // mặc định .automatic
    public var confirmedCables: [String]  // tên dây bạn đã bấm "Dùng dây này"; tối đa 8, mới nhất trước
    public var exitMode: ExitMode         // mặc định .hold
    public var handedOff: Bool            // bạn tự tắt công tắc khi đang có cảnh; lần bật sau chỉ mời chạy lại
}
```

Giải mã khoan dung từng trường (trường hỏng về mặc định), ghi phẳng không dùng dạng enum tự sinh. Trường mới của `AppSettings`: `lighting: LightingSettings`, thiếu thì mặc định. Không đổi khoá `app.settings.v1`, không cần migration (cộng thêm). Trạng thái gập của ô Đèn dùng cơ chế `live.bandFolded` sẵn có.

### 4.2 Dây: target `LightingIO`, thư mục `Cable/`

- `EnttecProPacket.serialRequest()` và `parseSerialReply(_:) -> String?` (nhãn 10; byte viết tay trong test, đối chiếu tài liệu gốc của ENTTEC).
- `DMXCableCandidate { name, path, serial: String? }`.
- `DMXCableResolver.resolve(candidates:cable:confirmed:) -> CableResolution`, hàm thuần: `.none`, `.use(candidate)`, `.missing(name)`, `.needsConfirmation([candidate])`, `.ambiguous([candidate])`.
- `DMXCableMonitor`: hàng đợi nền, mỗi giây gọi hàm liệt kê (mặc định `SerialPort.candidatePorts`) và, với cổng mới thấy, hàm hỏi số máy (mở cổng, ghi yêu cầu, đọc trả lời trong 300 ms, đóng; **không hỏi cổng đang được đường gửi giữ**). Hai hàm tiêm vào được để test. Kết quả ghi vào `CableBox` (khoá nhẹ) và báo thay đổi qua một hàm gọi lại.
- `CableBox`: `path(for:) -> String?` cho `EnttecProTransport.Locator`; `resolution` cho giao diện.

### 4.3 Phiên đèn: target `LightingIO`, thư mục `Session/`

```swift
@MainActor @Observable public final class LightingSession {
    public init(libraryRoot: URL, journalDirectory: URL, settings: LightingSettings,
                clock: any LightingClock = MonotonicLightingClock(),
                makeTransport: LightingRunner.TransportFactory? = nil,   // test tiêm đường gửi giả
                cableMonitor: DMXCableMonitor? = nil)
    public let controller: LightingController
    public private(set) var phase: Phase            // .loading, .running, .stopped
    public private(set) var link: LightingLinkStatus
    public private(set) var sessionIssues: [String] // ví dụ đèn ở Đường DMX khác 1
    public func start(recovery: LightingRecovery.Policy) async
    public func tick()                              // settle + sức khoẻ + dây
    public func apply(_ settings: LightingSettings) // đổi dây, exitMode khi đang chạy
    public func stop(_ mode: LightingExitMode) async  // nhả xem thử, prepareForExit, chờ, runner.stop(.hold)
}
```

- `MachineRouteSink` (mục 3.3) nằm giữa bộ điều phối và vòng gửi.
- `LightingLinkStatus`, hàm thuần từ (`CableResolution`, `TransportHealth?`, đã có nguồn chưa): `.noCable`, `.unconfirmed(name)`, `.choose([name])`, `.ready(name)` (đã mở, chưa gửi vì chưa chạy cảnh), `.sending(name)`, `.dropped(name, since)`, `.busy(name)` (cổng đang bị phần mềm khác giữ), kèm `message` tiếng Việt và `isProblem`.
- `LightingBootstrap` (hàm thuần): giàn có đèn mà chưa có nhóm thì trả nhóm của `GroupSuggestions`; đúng lúc nhóm được gom lần đầu mà chưa có cảnh nào thì trả năm cảnh của `SceneTemplates.starter`. Phiên gửi `replaceRig`, `saveScene` tương ứng và báo để Cài đặt hiện dòng "Đã gom 2 nhóm … Hoàn tác". Xoá hết cảnh về sau không tự sinh lại.
- `stop`: chờ theo `prepareForExit` nhưng không quá 10 giây; quá thì dừng giữ khung.

### 4.4 Tầng ứng dụng: `App/TrinhChieu/Lighting/`

`LightingModule` (`@MainActor @Observable`, `AppEnvironment.lighting`), theo mẫu `RemoteBridge`:

- `isEnabled` (đọc từ cài đặt), `session: LightingSession?` (`nil` khi tắt), `setEnabled(_:environment:)`, `startIfEnabled(_:)`, `libraryDidChange(root:)`, `shutdown() async`.
- Giữ `Task` nhịp 250 ms; đẩy `link.isProblem` và `LightingNote` mới vào `WarningCenter`; ghi nhật ký mã `light` (bật, tắt, dây nhận, dây rớt, dây về, lỗi tệp).
- Thư mục sổ: cùng thư mục `Journal` của `ShowJournal` trong Application Support (`AppEnvironment.makeJournal` tách phần tính đường dẫn ra dùng chung).

`AppEnvironment`: gọi `lighting.startIfEnabled` sau `openLibrary` trong `start()`; `lighting.libraryDidChange` trong `openLibrary`/`closeLibrary`; `await lighting.shutdown()` trong `shutdown()` **trước** `library?.flush()`. `AppEnvironment.swift` là tệp nguy hiểm (thứ tự khởi tạo): chỉ thêm ba lời gọi này.

`WarningCenter`: thêm `lightingProblem: String?`, nguồn `.lighting`, cách xử lý `.openLightingSettings`. Chỉ báo khi mảng Đèn bật **và** đã có cảnh chạy (dây chưa cắm lúc chưa dùng đèn không phải cảnh báo). Lời: "Rớt dây USB-DMX lúc 9:14. Đèn giữ cảnh cuối. Cắm lại là Hệ thống tự gửi tiếp." Dây về thì cảnh báo tự mất.

### 4.5 Thoát

`exitMode = .hold` (mặc định): ghi sổ, dừng giữ khung. `.restScene(id)`: chạy cảnh đó, chờ hết `fadeIn` (tối đa 10 giây) rồi dừng giữ khung; cảnh không còn thì coi như `.hold`. Hộp "đang chiếu, có thoát không" sẵn có không đổi.

### 4.6 Sửa nhỏ trong lõi (PR 1)

- `LightingRecovery.Policy { automatic, offerOnly }`; `LightingController.load(now:recovery:)` (mặc định `.automatic`, lời gọi cũ không đổi). `.offerOnly`: sổ có cảnh thì luôn `.offer`.
- `load` đọc sổ ở nền (`await` một tác vụ tách rời gọi `journal.read()`), không đọc đĩa trên luồng chính.
- Không sửa `LightingEngine`, `LightingReducer`, `LightingRunner`. Thấy cần sửa thì dừng và hỏi.

### 4.7 Giao diện (theo `design/lighting.html`, chữ lấy nguyên văn từ mẫu)

| Màn | Tệp mới | Nội dung |
| --- | --- | --- |
| Cài đặt › Đèn | `Settings/LightingSettingsTab.swift` (công tắc, Đường xuất, Khi mở và thoát), `Lighting/RigTableView.swift` (bảng Giàn đèn, Thêm đèn, Thêm nhiều đèn, chồng địa chỉ kèm nút "Dời … sang …"), `Lighting/GroupsEditor.swift` (Nhóm đèn, Gom nhóm tự động, Hoàn tác), `Lighting/ChannelTestPanel.swift` (Thử kênh) | Công tắc tắt: chỉ còn dòng công tắc và lời giải thích của mẫu. Sửa giàn qua `RigEditing` rồi `replaceRig`. Loại đèn chọn từ `BuiltInProfiles` |
| Ô Đèn | `Lighting/LightingLiveBlock.swift`, `Lighting/SceneButton.swift`; sửa `Live/MonitorBand.swift` (ô `lighting`, thẻ "Đèn") | Lưới cảnh, cảnh chồng "Chồng"/"Nhả", cần tổng, Tắt đèn / "Bật lại đèn", "Soạn cảnh", dải rớt dây, dải chưa có đường xuất, lời mời "Cảnh đèn lần trước", bản hẹp 232 |
| Cửa sổ Cảnh đèn | `Lighting/LightSceneEditorWindow.swift`, `SceneListColumn.swift`, `GroupLookRow.swift`, `StagePlotPreview.swift`, `LightSceneDraft.swift`, `LightingCommands.swift` (mục menu) | Bản nháp cục bộ (`LightSceneDraft`), Lưu gửi `saveScene`; vấn đề của `SceneValidator` hiện tại chỗ, mức Chặn khoá nút Lưu; Xoá chuyển thùng rác; "Chạy cảnh này" |

Sơ đồ ở cửa sổ Cảnh đèn xếp chấm theo nhóm rồi theo số đèn (như mẫu); `Fixture` chưa dùng toạ độ, không thêm trường.

### 4.8 Tệp cấu hình `.tccfg`

Thêm `SettingsGroup.lighting` ("Đèn", xếp sau "Zoom và Cửa sổ phát") và một mục `app.lighting` kiểu `.json` chứa `LightingSettings` **trừ** `handedOff`. Nhập: thay cả mục; công tắc `isEnabled` theo tệp nhưng phiên chỉ dựng lại sau khi bạn xác nhận ở bản xem trước nhập như các nhóm khác. `SettingsArchive.swift` (tệp nguy hiểm) không đổi định dạng: nhóm lạ ở bản cũ phải được bỏ qua êm, có test.

### 4.9 Để sẵn cho TL.8

`LightingModule.diagnostics`: trạng thái dây, số vấn đề của giàn, số cảnh có vấn đề. TL.8 đưa vào Kiểm tra trước buổi nhóm; TL.5 không sửa `CoreModel/Preflight`.

## 5. Dữ liệu lưu ở đâu

| Thứ | Nơi | Ghi chú |
| --- | --- | --- |
| Công tắc, dây, cách thoát | `UserDefaults` khoá `app.settings.v1`, trường `lighting` | Theo máy; đi trong `.tccfg` |
| Giàn đèn, nhóm, cảnh | `<thư viện>/lighting/` | Như TL.1, TL.3; không đổi định dạng, không migration |
| Sổ đèn | `Application Support/TrinhChieu/Journal/lighting.json` | Cùng thư mục `show.json`. `docs/dinh-dang-tep.md` mục 21 đang ghi nhầm là trong thư viện: sửa ở PR 2 |

Không định dạng tệp nào đổi nên không có bước chuyển đổi hay `.bak` mới.

## 6. Độ bền (đối chiếu `plans/do-ben/README.md` mục 5)

| Quy tắc | Cách đáp ứng |
| --- | --- |
| 0. Cô lập lỗi | Lỗi dây, tệp `lighting/`, sổ chỉ đổi trạng thái ô Đèn và một cảnh báo; hình, tiếng, phím không đổi. Đọc tệp ở nền; hỏi số máy có thời hạn 300 ms; dựng phiên có thời hạn 5 giây, quá thì ô Đèn báo "Chưa mở được mảng Đèn" kèm nút thử lại |
| 0b. Rớt thì cắm lại là chạy tiếp | `EnttecProTransport` tự mở lại mỗi giây; bộ dò nhận lại dây theo tên đã nhớ; cảnh đang chạy gửi tiếp trong 2 giây, không bấm gì. Bấm cảnh lúc đang rớt vẫn nhận, cắm lại là ra cảnh mới nhất |
| 1. Không chặn luồng chính | `tick` dưới 1 ms, không đĩa; `load` đọc sổ ở nền (mục 4.6); `locate` chỉ đọc hộp có khoá |
| 2. Không `try!`, `fatalError`, ép mở | Lint độ bền sạch; `session == nil` là trạng thái hợp lệ ở mọi view |
| 3. Bộ thử ngẫu nhiên, sổ | Không thêm `ShowCommand` hay trường `ShowState`. Bộ thử ngẫu nhiên của phiên: 500 chuỗi bật, tắt, đổi dây, rút, cắm, lệnh cảnh xen kẽ; sau mỗi bước không sập, không khung 0 nào đi ra, tắt xong không còn gói nào |
| 4. Thread Sanitizer | Test `LightingIOTests` mới chạy dưới TSan theo quy ước CI |
| 5. Thử tay có bước gây lỗi và giết tiến trình | Mục 9, PR 2 và PR 4 |
| 6. Số đo 30 phút | PR 2 ghi bộ nhớ và CPU của mảng đèn sau 30 phút bật (không dây và có dây khi có); ngân sách README mục 7: dưới 1% một nhân |

Quy tắc an toàn của README mục 7 áp nguyên: không nháy về 0 (kể cả khi tắt công tắc, đổi dây, đổi thư viện); F1 không tắt đèn; thoát thì giữ khung cuối.

## 7. Test

Linux (PR 1, đồng hồ giả, đường gửi giả, cổng `openpty`):

1. `LightingSettings`: vòng mã hoá; trường hỏng, thiếu, khoá lạ về mặc định; `confirmedCables` cắt còn 8.
2. `DMXCableResolver`: bảng ca cho mọi nhánh của mục 3.3 (không dây, một dây xác nhận, hai dây, dây lạ, dây cố định vắng, dây đổi cổng).
3. Hỏi số máy: byte yêu cầu viết tay; trả lời đúng, cụt, rác, im lặng (hết 300 ms không treo).
4. `DMXCableMonitor`: thư mục giả thêm, bớt cổng; không hỏi cổng đang bị giữ; hàm liệt kê ném lỗi không làm dừng bộ dò.
5. Phiên, vòng đời: bật không có nguồn thì 1 giây không gói nào ra; chạy cảnh thì ra đúng khung; `stop(.hold)` thì gói cuối không toàn 0 và sau đó không còn gói; bật lại với `.offerOnly` không gửi gì và `state.recoveryOffer` có tên cảnh; `.automatic` với sổ mới thì khung đầu là trạng thái cũ.
6. Rớt và cắm lại: đóng đầu kia của `openpty` khi đang gửi, `link` thành `.dropped` trong 2 giây; mở lại, `.sending` trong 2 giây; cảnh bấm lúc rớt ra đúng sau khi cắm.
7. `MachineRouteSink`: ảnh chụp tới vòng gửi luôn có đúng một đường xuất, mã không đổi qua 100 ảnh chụp (đường gửi không bị dựng lại).
8. `LightingBootstrap`: giàn mẫu 6 + 12 đèn ra hai nhóm và năm cảnh đúng một lần; giàn rỗng không sinh gì.
9. Thoát: `.restScene` chờ đúng `fadeIn`, tối đa 10 giây; cảnh nghỉ không còn thì như `.hold`.
10. Xem thử: `stop` khi đang xem thử thì nhả trước, sổ không chứa bản xem thử.
11. `load` không gọi `journal.read()` trên luồng chính (sổ giả ghi lại luồng gọi).
12. `.tccfg`: nhóm "Đèn" đi và về; tệp có nhóm lạ đọc được ở mã cũ (test của `SettingsTransferTests`).
13. Bộ thử ngẫu nhiên của mục 6 dòng 3.

Mac (`App/TrinhChieuTests`): `AppSettingsTests` thêm trường `lighting`; `LightingModuleTests` (bật, tắt, đổi thư viện, `shutdown` với phiên giả); `LightingLiveBlockTests` và `LightSceneDraftTests` (logic thuần của view: nút nào hiện ở trạng thái nào, bản nháp sang `LightScene`); ảnh nghiệm thu ở 1280, 1512, 1920 giao diện tối so với mẫu.

## 8. Tài liệu trong cùng các PR

- `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ cộng thêm): "Dây USB-DMX" (`DMXCable`; không dùng: dongle, interface), "Thử kênh" (`ChannelTest`; không dùng: channel check). PR 1.
- `docs/kien-truc.md` mục 9: thêm `LightingSession`, `MachineRouteSink`, quy tắc "đường xuất của bản gọn do máy quyết, không đọc `rig.routes`", quy tắc "tắt công tắc là không có phiên". PR 1.
- `docs/dinh-dang-tep.md` mục 21: sửa vị trí sổ đèn; ghi `rig.routes` chưa dùng ở bản gọn. PR 2.
- `docs/ban-do-ma.md` và `CLAUDE.md` của `Lighting`, `LightingIO`, `App/TrinhChieu/Lighting` (mới), `Settings`, `Live`, `Environment` (`scripts/ban-do.py --sync`). Dòng tra mới: "bật Dùng điều khiển đèn mà không thấy ô Đèn", "cắm dây USB-DMX không nhận", "rút dây cắm lại đèn không chạy tiếp", "tắt công tắc đèn bị tối", "Xem thử trên đèn không nhả". Mã nhật ký `light` vào mục 3.
- `docs/huong-dan-lap-dat.md`: một đoạn ngắn cách cắm dây và bật công tắc. PR 2.
- `docs/de-xuat.md`: Gói mang đi chép `lighting/`; đường mạng cho đèn; sơ đồ sân khấu kéo đặt được.
- `plans/CHECKLIST.md` mục 4.6 sau mỗi PR; mỗi PR một tệp `.changes/` (PR 1 `patch`; PR 2 đến 5 `minor`).
- `docs/nhat-ky-loi-ci.md` nếu gặp lỗi CI mới; mô tả PR có dòng "Lỗi CI đã gặp".

## 9. Chia PR

Thứ tự bắt buộc 1 → 2; sau đó 3, 4, 5 nối tiếp (hoặc 4 song song 5 nếu còn chuỗi trống; hai PR không đụng chung tệp). Mọi PR: `scripts/check.sh --quick` trước khi đẩy, CI xanh, bản đồ khớp.

| PR | Nội dung | Chạy | Công |
| --- | --- | --- | --- |
| 1 | Lõi: `LightingSettings`, dây (mục 4.2), `LightingSession`, `MachineRouteSink`, `LightingLinkStatus`, `LightingBootstrap`, sửa lõi mục 4.6; test 1 đến 11, 13 | Linux | 1,5 |
| 2 | Nối ứng dụng: `project.yml` thêm `Lighting`, `LightingIO`; `AppSettings.lighting`; `LightingModule`; ba lời gọi trong `AppEnvironment`; `WarningCenter`; tab Cài đặt › Đèn phần công tắc, Đường xuất, Khi mở và thoát; `.tccfg`; test 12 | Mac | 1 |
| 3 | Cài đặt › Đèn phần Giàn đèn, Nhóm đèn, Thử kênh | Mac | 1 |
| 4 | Ô Đèn ở Trực tiếp (dải màn hình và ô thẻ) | Mac | 0,75 |
| 5 | Cửa sổ Cảnh đèn, mục menu, Xem thử trên đèn | Mac | 1,25 |

**Tiêu chí xong chung:** độ phủ mã mới của `Lighting` từ 90%, `LightingIO` từ 85%; không cảnh báo strict concurrency; công tắc tắt thì (kiểm bằng test và bằng tay) không luồng `trinhchieu.lighting.runner`, không tệp nào trong `lighting/` và `Journal/lighting*.json` bị đọc hay ghi; mọi chữ trên giao diện khớp mẫu; chỗ lệch đặc tả ghi trong mô tả PR.

**Thử tay trên Mac.** Chưa có dây nên các bước đánh dấu **[dây]** gom lại làm một lượt khi dây về (ghi kết quả vào `docs/ket-qua-ban-thu-dmx.md`); các bước còn lại làm ngay.

PR 2:
1. Mở app mới cài: không có ô Đèn, không có mục "Cảnh đèn…"; Cài đặt › Đèn chỉ có công tắc đang tắt.
2. Bật công tắc: các nhóm của tab hiện ra, Đường xuất ghi chưa thấy dây; không cảnh báo nào ở màn Trực tiếp.
3. Xem Console lọc `light`: có dòng bật; tắt công tắc: có dòng tắt, Activity Monitor không còn luồng gửi.
4. Bật, thoát app, mở lại: công tắc còn bật. Giết tiến trình (`kill -9`) rồi mở lại: app lên bình thường.
5. Xuất cấu hình có nhóm "Đèn", nhập lại trên bản thử: công tắc và cách thoát đúng.
6. Đổi thư viện khi công tắc bật: không treo, tab Đèn hiện giàn của thư viện mới.
7. **[dây]** Cắm dây: trong 2 giây Đường xuất hiện tên dây và số máy. Cắm thêm một bộ chuyển USB nối tiếp khác: không bị tự chọn.
8. **[dây]** Để bật 30 phút: ghi bộ nhớ, CPU.

PR 3:
1. Thêm nhiều đèn: 6 "Đèn LED RGB" 3 kênh từ địa chỉ 1, 12 "Đèn LED trắng ấm lạnh" 2 kênh từ 19: bảng đúng 18 dòng, dòng "Đã gom 2 nhóm" hiện, Hoàn tác được.
2. Sửa địa chỉ cho hai đèn chồng nhau: dòng báo chồng và nút "Dời … sang …" chạy đúng.
3. Tick "giữ khi Tắt đèn" cho một đèn, thoát app, mở lại: còn nguyên.
4. Làm hỏng `lighting/rig.json` bằng tay (xoá nửa tệp) rồi mở app: app lên, tab Đèn báo tệp hỏng, tệp cũ còn dưới tên `.bak`, màn Trực tiếp chạy bình thường.
5. Mở Thử kênh không có dây: bảng mở, báo chưa có dây, không treo.
6. **[dây]** Thử kênh từng đèn: đúng đèn sáng đúng màu; "Đèn kế" đi hết 18 đèn; đóng bảng thì đèn về như trước.

PR 4:
1. Bật công tắc: ô Đèn hiện sau ô Phiên dịch ở 1920; ở 1512 và 1280 là thẻ "Đèn"; gập, mở được; tắt công tắc: ô biến mất, dải không xô lệch.
2. Bấm "Giảng luận" rồi "Thờ phượng": ô đích có viền và thanh tiến độ chạy đúng 2 giây rồi thành cảnh đang sáng.
3. Bật một Cảnh đèn chồng, bấm lại để nhả. Kéo cần tổng: mượt, lưới trang không giật.
4. Giữ nút Tắt đèn 0,5 giây: nút thành "Bật lại đèn"; bấm thường (không giữ) thì không tắt. Bấm F1: ô Đèn không đổi.
5. Chạy một cảnh, `kill -9` app, mở lại: ô Đèn hiện đúng cảnh đang chạy, không lời mời. Sửa đồng hồ máy tới 13 giờ sau rồi lặp lại: hiện "Cảnh đèn lần trước", bấm "Chạy lại" được.
6. Đang phát video 4K và Zoom: bấm cảnh liên tục 20 lần, khung hình không rớt (đèn khung không đỏ).
7. **[dây]** Chạy cảnh, rút dây: đèn giữ, dải "Rớt dây USB-DMX" hiện trong 2 giây cùng cảnh báo ở màn điều khiển; bấm cảnh khác; cắm lại: trong 2 giây đèn sang cảnh mới, cảnh báo tự mất.
8. **[dây]** Đang chạy cảnh, tắt công tắc: đèn giữ nguyên. Bật lại: đèn vẫn giữ, có lời mời chạy lại.
9. **[dây]** Chạy cảnh, `kill -9`: đèn giữ; mở lại: không nháy.

PR 5:
1. "Soạn cảnh" mở cửa sổ Cảnh đèn; tắt công tắc: cửa sổ tự đóng, mục menu mất.
2. Tạo cảnh mới, đặt độ sáng và màu nhóm RGB, Sắc trắng nhóm Hai màu: chấm trên sơ đồ đổi đúng màu; Lưu; ô Đèn ở Trực tiếp có cảnh mới.
3. Tắt "Đổi nhóm này" của nhóm RGB: hàng ghi "Giữ nguyên", có dòng gợi ý. Đặt tên trùng: báo, nút Lưu khoá.
4. Bấm một chấm để sửa riêng một đèn, rồi "Bỏ sửa riêng".
5. Nhân đôi, kéo đổi thứ tự, xoá cảnh (tệp vào `lighting/scenes/.trash/`).
6. Sửa và lưu cảnh đang chạy: ô Đèn vẫn ghi cảnh đó đang sáng.
7. **[dây]** Bật Xem thử trên đèn: kéo thanh là đèn đổi theo; ô Đèn hiện "Đang xem thử trên đèn"; đóng cửa sổ: đèn về cảnh đang chạy trong 0,3 giây.
8. **[dây]** Đang xem thử, rút dây rồi cắm lại: đèn về đúng bản xem thử; tắt xem thử: về cảnh đang chạy.

## 10. Rủi ro

| Rủi ro | Mức | Cách giảm |
| --- | --- | --- |
| Dây "tương thích ENTTEC" không trả lời phép hỏi số máy | Vừa | Nút "Dùng dây này" (mục 3.3); không chặn việc gì khác |
| Dây không giữ khung cuối sau khi đóng cổng hoặc khi app thoát | Vừa | Chỉ biết khi có dây (bước [dây] của PR 4). Nếu không giữ: mở TL.12 (tiến trình Giữ đèn) hoặc đổi "tắt công tắc" thành giữ cổng mở; ghi kết quả vào `docs/ket-qua-ban-thu-dmx.md` |
| Toàn bộ phần phát chưa từng chạy với đèn thật | Cao | Công tắc mặc định tắt; bàn cũ giữ nguyên; mọi bước [dây] làm ở một buổi thử riêng, không phải buổi nhóm |
| Dải màn hình chật khi thêm ô Đèn ở 1920 | Thấp | Ô gập được; khung LED có ngưỡng co sẵn; chụp ảnh ba cỡ trong PR 4 |

## 11. Giả định và câu hỏi cho Phuoc (không chặn code)

| # | Câu hỏi | Đang làm theo | Nếu Phuoc chọn khác |
| --- | --- | --- | --- |
| 1 | Màn Trực tiếp không còn cột phải (từ T1.20). Ô Đèn đặt thành một ô của dải màn hình cạnh Phiên dịch, được không? | Có (mục 3.6 phương án A) | Đổi vị trí ô trong `MonitorBand.swift`; nội dung ô không đổi |
| 2 | Tắt công tắc rồi bật lại: tự đưa đèn về cảnh cũ hay chỉ mời? | Chỉ mời | Đổi chính sách thành `.automatic`, một dòng |
| 3 | Ẩn hẳn đường mạng (sACN, Art-Net) ở bản này? | Ẩn | PR nhỏ thêm mục Nâng cao sau khi có mẫu |
| 4 | Khi thoát mặc định giữ nguyên đèn? | Giữ nguyên | Đổi mặc định `exitMode` |
| 5 | Lần đầu có đèn, tự tạo năm Cảnh đèn mẫu (Sáng đều, Giảng luận, Thờ phượng, Cầu nguyện, Nghỉ)? | Có, một lần | Bỏ lời gọi `SceneTemplates.starter` |
| 6 | Tắt đèn phải giữ nút 0,5 giây (hoặc `⇧` bấm)? | Có | Đổi thành bấm thường kèm hỏi lại |
| 7 | Có cần phím tắt cho Cảnh đèn ngay bây giờ? | Chưa, để TL.8 | Kéo phần `ControlAction` của TL.8 lên trước |

Đặc tả thiếu hoặc mâu thuẫn với mã: dừng và hỏi coordinator, không tự suy luận lại kiến trúc.
