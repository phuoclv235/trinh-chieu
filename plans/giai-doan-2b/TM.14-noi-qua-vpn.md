# TM.14 Máy con nối qua VPN (đường xa)

Trạng thái: đặc tả code (Fable 5.2, 2026-12-22). Thuộc phương án B của `plans/giai-doan-2b/phong-nhom-phu-tu-xa.md` (Phuoc chọn 2026-12-22 07:03). Giao diện theo mẫu TM.14m (`design/nodes.html` trạng thái `settings-remote`, `settings-remote-weak`, `node-window-audio`), chờ Phuoc duyệt; phần lõi không phụ thuộc mẫu.

Đọc trước: `Packages/TrinhChieuCore/Sources/NodeSync/CLAUDE.md`, `docs/giao-thuc-may-con.md`, kế hoạch mục 5.5, 6, 7.

## 1. Việc cần giải

Máy con ở thành phố khác nối về máy chủ qua VPN site-to-site hoặc VPN trên từng máy. Hôm nay:

| Chỗ | Hiện trạng (đã kiểm trong mã) | Hệ quả |
| --- | --- | --- |
| `LocalWebServer.accept` (`App/TrinhChieu/Web/LocalWebServer.swift`) | Đóng ngay kết nối có địa chỉ không qua `PeerPolicy.isLocal` | VPN dùng dải RFC1918 (10/8, 172.16/12, 192.168/16) vào được; dải 100.64.0.0/10 (Tailscale, CGNAT) và IPv6 toàn cục bị đóng |
| `NodeBridge.takeover` | `NodePeer.isLocal = PeerPolicy.isLocal(địa chỉ)` | Như trên |
| Tìm máy chủ | Bonjour, không đi qua VPN; đã có ô nhập địa chỉ tay | Phòng phụ phải nhập địa chỉ. Đủ dùng |
| Máy chủ | Không biết máy con nào ở xa | Không có gì để đặt riêng nhịp, trễ, tốc độ cho đường xa |
| Chép media | `NodeMediaThrottle`: không chiếu thì không giới hạn; LIVE 8 MB/giây | Nuốt cả đường lên của hội trường, làm nghẽn tiếng và hình đang gửi |
| Đo đường | Chỉ có khứ hồi nhanh nhất của `ClockEstimator` | Không biết dao động, mất gói, tốc độ thật để tự hạ chất lượng (TM.17) và tự chỉnh độ trễ (TM.16) |

TM.14 làm bốn việc: (1) khai báo dải VPN được nối vào và chỉ mở cho đường `/node/…`; (2) đánh dấu máy con "Đường xa"; (3) đo đường và báo về máy chủ; (4) ngân sách băng thông cho chép media trên đường xa.

Không làm ở đây: tiếng chương trình (TM.15), độ trễ phát (TM.16), hình 1080p và bậc tốc độ bit (TM.17), cảnh báo tổng hợp và nhật ký buổi nhóm (TM.18), mã hoá riêng của giao thức (đường VPN đã mã hoá; xem mục 7).

## 2. Hành vi nhìn từ người dùng

1. Cài đặt › Máy con › Máy chủ có dòng "Cho nối từ xa qua VPN": công tắc (mặc định tắt) và ô "Dải địa chỉ VPN" nhận tối đa 4 dải dạng `10.8.0.0/24`, cách nhau dấu phẩy. Gõ sai thì ô báo đỏ "Dải không hợp lệ. Ví dụ 10.8.0.0/24" và giữ giá trị cũ. Dải rộng hơn /16 (IPv4) bị từ chối: "Dải quá rộng. Hãy nhập đúng dải của VPN".
2. Công tắc bật: máy có địa chỉ trong dải được nối tới các đường máy con. Remote web, trang tương tác, OSC vẫn chỉ nhận mạng nội bộ đúng như cũ; dải VPN không mở chúng.
3. Máy con có địa chỉ trong dải VPN mang nhãn "Đường xa" ở thẻ máy con, bảng nhỏ trên thanh công cụ và thẻ yêu cầu ghép ("Yêu cầu ghép từ đường xa 10.8.0.12"). Mã 6 số, duyệt ghép, thu hồi không đổi.
4. Thẻ máy con đường xa có dòng "Mạng": "Khứ hồi 38 ms · dao động 6 ms · mất gói 0,0% · đang gửi 7,2 Mb/s". Đèn xanh lá, vàng chanh ("Đường yếu"), đỏ ("Mất liên lạc") theo mục 5.3.
5. Tắt công tắc khi đang có máy con đường xa nối: hỏi "Ngắt 1 máy con đường xa?" rồi đóng các kết nối đó; máy con giữ hình cuối và tự nối lại khi bật lại (không phải ghép lại).
6. Phía máy con: cửa sổ máy con hiện "Đường xa qua VPN · khứ hồi 38 ms" dưới tên máy chủ. Không có gì phải đặt ở máy con ngoài nhập địa chỉ máy chủ.

## 3. Lõi: dải VPN và lọc máy gọi (`ControlWeb`, tệp mới `RemoteRange.swift`)

```swift
/// Một dải CIDR đã kiểm. IPv4 tiền tố 16...32; IPv6 tiền tố 48...128.
public struct RemoteRange: Sendable, Hashable, Codable {
    public init?(_ text: String)          // "10.8.0.0/24"; nil khi sai dạng hay quá rộng
    public func contains(_ address: String) -> Bool
    public var text: String               // dạng chuẩn hoá, bit ngoài tiền tố về 0
}

public struct RemoteAccess: Sendable, Hashable, Codable {
    public static let maxRanges = 4
    public var enabled: Bool               // mặc định false
    public var ranges: [RemoteRange]       // cắt còn maxRanges, bỏ trùng
    public static let off = RemoteAccess(enabled: false, ranges: [])
    public static func parse(_ field: String) -> Result<[RemoteRange], RemoteRangeError>
}

public enum PeerOrigin: Sendable, Hashable { case local, remote, outside }

extension PeerPolicy {
    /// `local` khi `isLocal` và không nằm trong dải VPN đang bật; `remote` khi nằm trong dải VPN đang bật
    /// (kể cả dải thuộc RFC1918); còn lại `outside`.
    public static func origin(_ address: String, access: RemoteAccess) -> PeerOrigin
}
```

Quy tắc:

- Dải VPN đang bật thắng `isLocal`: địa chỉ 10.8.0.12 trong dải `10.8.0.0/24` là `remote` dù 10/8 vốn là nội bộ. Nhờ vậy VPN dùng RFC1918 cũng được đánh dấu đường xa và remote web không mở cho phòng phụ.
- Công tắc tắt: `origin` chỉ trả `local` hoặc `outside` theo `isLocal` như hôm nay (VPN RFC1918 vẫn vào như máy nội bộ; hành vi cũ không đổi).
- `127/8`, `::1`, `169.254/16`, `fe80::/10` không bao giờ là `remote`; dải chứa chúng bị `parse` từ chối.
- Đọc khoan dung khi giải mã cài đặt: dải hỏng thì bỏ dải đó, không ném lỗi.

## 4. Máy chủ: mở cửa đúng một lối (`App/TrinhChieu/Web`, `App/TrinhChieu/Nodes`)

1. `LocalWebServer.accept`: thay điều kiện bằng `PeerPolicy.origin(address, access:) != .outside`. `RemoteAccess` đọc từ một hộp khoá (`OSAllocatedUnfairLock<RemoteAccess>`) do `NodeHostSettings` cập nhật; không đọc `UserDefaults` trong hàng đợi mạng.
2. Kết nối `remote` mang thêm `origin` trong kiểu máy gọi mà `RemoteConnection` đang truyền cho `Takeover` (chỗ đang có `peer.address`). `RemoteConnection` chỉ cho kết nối `remote` đi vào `Takeover` của máy con (`NodeRouter.handles`); mọi đường khác trả `403` thân rỗng rồi đóng, không ghi địa chỉ vào nhật ký (ghi đếm theo `LogModule.node`: "từ chối đường ngoài máy con từ dải VPN", tối đa một dòng mỗi phút).
3. `NodeBridge.takeover`: `NodePeer(address:isLocal:)` thêm trường `origin: PeerOrigin`; `isLocal` giữ nghĩa "được phép nối" (`origin != .outside`) để `NodeRouter` không đổi. `NodeRegistry` ghi `origin` lúc ghép và mỗi lần máy con nối lại (`PairedNode.link: NodeLink`, `lan` hoặc `far`; đọc khoan dung, thiếu là `lan`).
4. Trần kết nối mỗi địa chỉ (`policy.maxConnectionsPerAddress`) giữ nguyên cho `local`. Với `remote`: trần riêng 12 (SSE, đồng hồ, báo cáo, 4 nguồn vào, tiếng, 2 lượt media, dư 2), vì NAT của VPN có thể dồn nhiều máy con về một địa chỉ thì trần tính theo mã thiết bị sau khi xác thực, trước xác thực vẫn 12 mỗi địa chỉ.
5. Ghép từ đường xa: không thêm luật riêng (sửa 2026-12-22). Mã 6 số hiện ở máy con và người điều khiển gõ ở máy chủ, nên không có việc "dò mã" từ xa; giới hạn `429` sẵn có của yêu cầu ghép áp nguyên cho `remote`. Chỉ thêm trần 3 yêu cầu ghép đang chờ từ `remote` cùng lúc (yêu cầu thứ tư nhận `429`), để một máy trong VPN không làm đầy danh sách chờ duyệt.
6. OSC (`App/TrinhChieu/Control/OSCServer.swift`) và mọi chỗ khác đang gọi `PeerPolicy.isLocal` để nhận lệnh điều khiển đổi sang `PeerPolicy.origin(…) == .local` ở PR 2 (chốt 2026-12-22). Công tắc tắt thì kết quả y như hôm nay; công tắc bật thì máy trong dải VPN không gửi được OSC, không vào được remote web.
7. Tắt công tắc: `NodeBridge` đóng mọi kết nối có `origin == .remote` (SSE, luồng nguồn vào, tiếng, media). Không gửi `revoked`.

## 5. Đo đường (lõi `NodeSync`, tệp mới `NodeLinkStats.swift`)

### 5.1 Máy con đo

`ClockEstimator` đã lấy mẫu mỗi 2 giây. Thêm kiểu thuần:

```swift
public struct NodeLinkStats: Sendable, Hashable, Codable {
    public var roundTrip: Double      // trung vị 16 mẫu gần nhất, giây
    public var jitter: Double         // trung bình |khứ hồi[i] − khứ hồi[i−1]| trên cửa sổ (RFC 3550 dạng đơn giản)
    public var lossPercent: Double    // lượt đo đồng hồ không có trả lời trong 2 giây, trên 60 lượt gần nhất
    public var lostRecent: Int        // số lượt mất trong 60 lượt gần nhất
    public var lostInRow: Int         // số lượt mất liền nhau tính tới lượt mới nhất
    public var stalls: Int            // số lần luồng nguồn vào hoặc tiếng đứng quá 500 ms trong 60 giây qua
}
public struct NodeLinkMeter: Sendable {  // nhận từng lượt đo (đạt / quá hạn), trả NodeLinkStats
    public static let window = 16, lossWindow = 60, timeout: TimeInterval = 2
}
```

Lượt đo quá 2 giây không vào `ClockEstimator` (đã vậy) nhưng tính là mất. `NodeReport` thêm trường tuỳ chọn `link` (máy chủ bản cũ bỏ qua; vắng thì thẻ ghi "Chưa đo"). Số không hữu hạn về 0.

### 5.2 Máy chủ đo tốc độ đang gửi

`NodeConnection` đếm byte đã ghi theo mã thiết bị (mọi luồng của máy con đó) vào `NodeSendMeter` (thuần, cửa sổ trượt 5 giây, đồng hồ truyền vào). `NodeStatus` thêm `sendBitsPerSecond`. Không đo thử băng thông chủ động (không bơm dữ liệu rác lên đường của Hội Thánh).

### 5.3 Xếp hạng đường

```swift
public enum NodeLinkGrade: String, Sendable { case good, weak, down }
public enum NodeLinkGrading {
    /// weak khi: khứ hồi > 250 ms, hoặc dao động > 60 ms, hoặc mất gói (lostRecent ≥ 3 trong 60 lượt, hoặc lostInRow ≥ 2), hoặc stalls ≥ 3.
    /// Một lượt mất đơn lẻ không bao giờ làm đường thành weak (sửa 2026-12-22: cửa sổ 30 lượt, ngưỡng 2% thì một
    /// lượt mất đã vượt ngưỡng và giữ weak khoảng 80 giây).
    /// Về good chỉ sau 20 giây liền không còn điều kiện nào (chống nhấp nháy).
    /// down theo NodeLinkHealth.offline như cũ.
    public static func grade(_ stats: NodeLinkStats, health: NodeLinkHealth, previous: NodeLinkGrade,
                             sinceChange: TimeInterval) -> NodeLinkGrade
}
```

`weak` sinh `NodeWarning.linkWeak` (cảnh báo nhẹ ở thẻ máy con và chấm trên thanh công cụ, không bật hộp thoại). TM.16 và TM.17 đọc `NodeLinkStats` để tự tăng độ trễ và hạ bậc hình.

### 5.4 Ngưỡng thời gian cho đường xa

| Hằng | Nội bộ (giữ) | Đường xa |
| --- | --- | --- |
| `NodeLinkHealth.laggingAfter` | 3 giây | 5 giây |
| `NodeLinkHealth.offlineAfter` | 10 giây | 15 giây |
| Im lặng SSE thì nối lại (`NodeClient`) | 35 giây | giữ 35 |
| `NodeReconnectPolicy.delays` | 0,5 · 1 · 2 · 4, rồi 5 | giữ (đường xa rớt thì càng cần nối lại nhanh) |
| `ClockEstimator.maxRoundTrip` | 2 giây | giữ |
| Hạn yêu cầu HTTP ngắn của máy con | 5 giây | 8 giây |

Máy con biết mình ở đường xa qua sự kiện `config`: `NodeOptions` thêm `link: "lan" | "far"` (đọc khoan dung, thiếu là `lan`). `NodeLinkHealth.health(secondsSinceLastHeard:link:)` nhận thêm tham số.

## 6. Chép media trên đường xa

1. `NodeMediaThrottle.Limits` thêm hai mức cho máy con `far`, tính riêng từng máy con (bộ hãm theo mã thiết bị, không chung với máy nội bộ):
   - Không chiếu: 1 lượt, mặc định 16 Mb/s (2 MB/giây).
   - LIVE: 1 lượt, 2 Mb/s (250 KB/giây), và dừng hẳn (`503 busy`, `Retry-After: 30`) khi đường của máy con đó đang `weak`.
2. Cài đặt nâng cao (ẩn sau "Tuỳ chọn khác" của thẻ máy con, có trong mẫu ở PR giao diện): "Tốc độ chép media tối đa" 4, 8, 16, 32 Mb/s hoặc Không giới hạn.
3. Thứ tự chép giữ `MediaSyncPriority` hiện có (đang lên màn, chương trình hôm nay, phần còn lại). Thẻ máy con đường xa hiện thêm thời gian còn lại ước lượng theo tốc độ 30 giây gần nhất: "Còn 1,8 GB · khoảng 16 phút". Chưa đủ nhóm "chương trình hôm nay" khi bấm LIVE thì cảnh báo nhẹ đã có ("Máy con chưa đủ media") nêu thêm tên tệp lớn nhất còn thiếu.
4. Máy con thiếu media vẫn theo luật cũ của `NodeSceneGate`: giữ lớp cùng khe của cảnh đang vẽ, không đen.

## 7. Bảo mật

- Mặc định tắt. Bật rồi cũng chỉ lối `/node/…` mở cho dải đã khai, và mọi đường trừ ghép vẫn cần mã thiết bị như cũ.
- Giao thức máy con chưa có TLS. Trên đường xa, bí mật nằm ở lớp VPN (WireGuard hay IPsec). Tài liệu `docs/huong-dan-phong-nhom-phu.md` (viết ở PR 2) ghi rõ: không mở cổng 8717 ra Internet, không chuyển tiếp cổng trên bộ định tuyến, chỉ đi trong VPN. Ứng dụng không kiểm được điều này nên dòng nhắc hiện ngay dưới công tắc.
- Không ghi địa chỉ máy bị từ chối. Địa chỉ máy con đã ghép hiện ở giao diện (đã vậy) nhưng không vào nhật ký xuất ra ngoài.
- Repo công khai: test và ảnh chỉ dùng dải ví dụ `10.8.0.0/24`, `100.64.0.0/24`, tên máy giả; không dùng dải, tên miền hay tên máy thật của Hội Thánh.

## 8. Độ bền

- Phân tích dải, lọc máy gọi là hàm thuần, không ném lỗi, không cấp phát theo đầu vào (trần 4 dải, chuỗi địa chỉ dài quá 64 ký tự là `outside`).
- Đổi cài đặt dải khi đang chiếu: kết nối `local` không bị đụng; kết nối `remote` nằm ngoài dải mới bị đóng, máy con giữ hình cuối.
- VPN rớt: máy con theo luật có sẵn (giữ hình cuối, nối lại 0,5 đến 5 giây, không ghép lại). Máy chủ và các máy con nội bộ không bị ảnh hưởng: mọi ghi ra kết nối đường xa đã qua hàng chờ có trần (`NodeStreamBacklog`, `NodeInputOutbox`), không ghi chặn.
- Không `try!`, `fatalError`, ép mở.

## 9. Test (Linux)

`ControlWebTests/RemoteRangeTests.swift`: phân tích đúng, sai dạng, quá rộng, chuẩn hoá, IPv4 ánh xạ trong IPv6, dải chứa loopback bị từ chối, `origin` với công tắc bật, tắt, dải RFC1918, dải 100.64, chuỗi rác 1000 mẫu hạt giống cố định không sập. `NodeSyncTests/NodeLinkStatsTests.swift`: dao động, mất gói, cửa sổ, xếp hạng có trễ 20 giây, ngưỡng theo `link`, `NodeReport.link` và `NodeOptions.link` tương thích ngược so byte, `PairedNode.link` lưu rồi đọc. `NodeSendMeter`. Bộ hãm đường xa: tốc độ đúng trong sai số 10% với đồng hồ giả, `503` khi `weak`. `node-replay`: bước mới `link <máy con> far|lan` và `loss <máy con> <phần trăm>`; kịch bản `kich-ban-duong-xa.jsonl` (khứ hồi 40 ms dao động 10 ms, mất 1% rồi 5%, đứt 20 giây, nối lại) kèm đầu ra mẫu, chạy 20 hạt giống soát bất biến (không cảnh nào lên màn sai thứ tự, không đen).

## 10. Chia PR

| PR | Nội dung | Nơi chạy |
| --- | --- | --- |
| 1 | Lõi: `RemoteRange`, `RemoteAccess`, `PeerOrigin`, `NodeLinkStats`, `NodeLinkMeter`, `NodeLinkGrading`, `NodeSendMeter`, `NodeOptions.link`, `NodeReport.link`, `PairedNode.link`, bộ hãm đường xa, `node-replay`, test, `docs/giao-thuc-may-con.md` | Linux (Opus) |
| 2 | Mac: `LocalWebServer.accept`, `RemoteConnection` chỉ cho `remote` vào máy con, `NodeBridge`, `NodeHostSettings.remoteAccess`, đếm byte, ngưỡng theo `link` ở máy con, `docs/huong-dan-phong-nhom-phu.md` | Mac, CI macOS |
| 3 | Giao diện theo mẫu TM.14m sau khi Phuoc duyệt: dòng "Cho nối từ xa qua VPN", nhãn "Đường xa", dòng "Mạng", cửa sổ máy con | Mac |

Danh sách thử tay (PR 2, 3; cần hai Mac và một VPN thử, có thể là WireGuard giữa hai máy trong cùng phòng):

1. Công tắc tắt, máy con nhập địa chỉ VPN của máy chủ (dải 100.64): không nối được, máy chủ không hiện gì.
2. Bật công tắc, nhập dải. Máy con hiện mã 6 số; thẻ yêu cầu ghép ghi "từ đường xa".
3. Ghép. Thẻ máy con có nhãn "Đường xa" và dòng "Mạng" có số.
4. Từ máy con mở trình duyệt tới `http://<địa chỉ VPN máy chủ>:8717/`: bị từ chối (remote web không mở cho dải VPN).
5. Chiếu trang chiếu, đổi trang 20 lần: máy con theo đủ.
6. Tắt VPN 20 giây rồi bật: máy con giữ hình cuối, tự nối lại, không hỏi mã.
7. Chép một video 1 GB khi không chiếu rồi bấm LIVE giữa chừng: tốc độ ở dòng "Mạng" tụt về khoảng 2 Mb/s.
8. Tắt công tắc: hộp hỏi hiện, máy con rớt và giữ hình cuối; bật lại thì tự nối.

## 10b. Lệch đã chấp nhận khi code PR 1 (2026-12-22)

- Bộ lọc "kết nối `remote` chỉ vào lối máy con" của mục 4.2 nằm ở lõi (`RemoteConnection`) vì test được trên Linux.
- `NodePeer` mang `link` (`lan`, `far`) thay cho `PeerOrigin`, vì `NodeSync` không phụ thuộc `ControlWeb`; tầng ứng dụng đổi `origin` thành `link`.
- `programAudio.delayMs` theo từng máy con do TM.16 PR 1 thêm.

## 11. Cần xác nhận (không chặn PR 1)

- Loại VPN và dải địa chỉ Phuoc sẽ dùng (câu ở kế hoạch mục 11). Nếu là WireGuard site-to-site dải RFC1918 thì hôm nay đã nối được, TM.14 thêm phần đánh dấu, đo và hãm.
- Tốc độ lên của hội trường chính, để đặt mặc định chép media (đang giả định 16 Mb/s khi không chiếu).
