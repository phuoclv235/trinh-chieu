# TM.16 Mốc phát chung (độ trễ phát theo từng máy con)

Trạng thái: đặc tả code (Fable 5.2, 2026-12-22). Thuộc phương án B của `plans/giai-doan-2b/phong-nhom-phu-tu-xa.md` mục 5.2. Cần TM.14 PR 1 (`NodeOptions.link`, `NodeLinkStats`) và TM.15 PR 1 (`delayMs` của `programAudio`). Giao diện theo mẫu TM.14m (dòng "Độ trễ phát", nút "Tự chỉnh"), chờ Phuoc duyệt.

## 1. Việc cần giải

Ở phòng phụ, bốn thứ tới bằng bốn đường có độ trễ khác nhau:

| Thứ | Đường | Trễ hôm nay |
| --- | --- | --- |
| Chữ, nền, trang chiếu (cảnh) | SSE, máy con tự dựng | khứ hồi/2, vài chục ms |
| Hình camera, Zoom | TM.9, nén H.264 | 100 đến 300 ms, dao động theo mạng |
| Tiếng chương trình | TM.15, AAC | `delayMs` (200 ms nội bộ) |
| Video, nhạc nền tự phát | tệp cục bộ, khớp theo đồng hồ máy chủ | gần 0 |

Không xử lý thì ở phòng phụ lời bài hát đổi trước khi nghe hát tới câu đó, miệng người giảng lệch tiếng, và mỗi lần mạng chậm một nhịp là hình giật. Cách các hệ thống hàng đầu làm (Resi, SRT) là phát mọi thứ chậm đi một khoảng cố định D đủ lớn để gói tới muộn và gói gửi lại vẫn kịp. TM.16 đưa cùng nguyên tắc vào máy con:

> Việc gì xảy ra ở máy chủ lúc T (giờ máy chủ) thì lên màn và ra loa của máy con lúc T + D.

D đặt theo từng máy con. Máy con nội bộ: D = 0 cho hình (hành vi hôm nay không đổi một mili giây nào). Máy con đường xa: mặc định 1 000 ms, khoảng 500 đến 3 000 ms.

Người ở phòng phụ không thấy hội trường chính nên D chỉ là "truyền hình chậm 1 giây", không ai nhận ra. Chỗ D gây khó là tương tác hai chiều (hỏi đáp qua Zoom): xem mục 9.

## 2. Hành vi nhìn từ người dùng

1. Thẻ máy con đường xa có dòng "Độ trễ phát": thanh trượt 0,5 đến 3,0 giây bước 0,1, số hiện bên phải ("1,0 giây"), nút "Tự chỉnh" (bật mặc định).
2. "Tự chỉnh" bật: Hệ thống chọn D theo đường truyền đo được (mục 5). Dòng ghi "Tự chỉnh · đang 1,0 giây". Kéo thanh trượt thì "Tự chỉnh" tự tắt.
3. Đường yếu, D tự tăng: dòng ghi "Đã tăng lên 1,6 giây vì đường yếu". Khi đang LIVE, D không tự giảm; giảm lại sau buổi nhóm hoặc khi bấm "Tự chỉnh".
4. Đổi D khi đang phát: tiếng trượt dần (không nghe thấy) nếu đổi tới 300 ms; đổi lớn hơn thì tiếng tắt dần 20 ms, im một khoảng bằng phần chênh, rồi lên lại; hình giữ khung cuối trong lúc đó.
5. Máy con nội bộ không có dòng này. "Đổi đồng khung" (TM.7b) giữ nguyên cho máy nội bộ.
6. Cửa sổ máy con: "Phát chậm 1,0 giây so với hội trường chính".
7. Ảnh thử, lệnh ghép, thu hồi, màn chờ: áp ngay, không chờ D.

## 3. Giao thức (lõi `NodeSync`, tệp mới `NodePlayout.swift`, tệp nguy hiểm)

### 3.1 Sự kiện `playout`

Gửi riêng từng máy con (như `uplinks`), trong lời chào ngay sau `config`, và mỗi khi D đổi. `GET /node/scene` trả kèm (`NodeSceneSnapshot.playout`, tuỳ chọn).

```swift
public struct NodePlayout: Sendable, Hashable, Codable {
    public static let range = 0...3000
    public var delayMs: Int        // kẹp vào range; đọc khoan dung, hỏng là 0
    public var serial: UInt32      // tăng mỗi lần đổi; máy con bỏ bản có serial cũ hơn
    public static let immediate = NodePlayout(delayMs: 0, serial: 0)
}
```

Máy con bản cũ bỏ sự kiện lạ, phát ngay như hôm nay (cảnh sớm hơn tiếng; chấp nhận, thẻ máy con ghi "Bản cũ: chưa hỗ trợ độ trễ phát").

`NodeHub.setPlayout(_:for:)` giữ bản mới nhất theo máy con, bỏ bản trùng. `programAudio.delayMs` (TM.15) của máy con đường xa lấy đúng D này; máy con nội bộ giữ 200 ms.

### 3.2 Không đổi các sự kiện khác

Mọi dữ liệu cần mốc đã mang giờ máy chủ: `NodeSceneEnvelope.sentAt` và `applyAt`, `pts` của bản ghi nguồn vào (mili giây giờ máy chủ), `sampleIndex` cộng mốc neo của tiếng, `NodeVideoAnchor.at`, `NodeAudio` (mốc giờ máy chủ). Máy con chỉ cần cộng D khi đổi sang đồng hồ của mình. Không tăng `NodeProtocolVersion`.

## 4. Máy con: cộng D ở năm chỗ (phần thuần ở lõi)

Kiểu dùng chung:

```swift
public struct NodePlayoutClock: Sendable {
    public init(playout: NodePlayout, clock: ClockEstimator)
    /// Mốc trên đồng hồ đơn điệu của máy con để trình ra thứ xảy ra ở máy chủ lúc `serverTime`.
    /// nil khi đồng hồ chưa tin (dưới NodeFrameSync.minClockSamples mẫu): bên gọi trình ngay.
    public func due(serverTime: Date) -> TimeInterval?
    public var delay: TimeInterval
}
```

| Thứ | Chỗ sửa | Luật |
| --- | --- | --- |
| Cảnh | `NodeApplySchedule.dueTime` | Mốc = (`applyAt` nếu có, không thì `sentAt`) + D. D = 0 và không có `applyAt`: áp ngay như cũ. `NodeFrameSync.maxLead` thành `0,5 + D` (mốc xa hơn thế là đồng hồ sai, áp ngay). Giữ hàng chờ có thứ tự thay cho "một cảnh chờ mỗi kênh": tối đa 64 cảnh mỗi kênh, đầy thì bỏ cảnh cũ nhất chưa tới mốc (cảnh là giá trị đầy đủ nên bỏ cảnh giữa không sai hình cuối). Với D = 0 hàng chờ không bao giờ quá 1, hành vi TM.7b không đổi |
| Phụ đề hiệu ứng (`captions`) | `NodeClient` ra việc `.captions` kèm mốc | Gói mang giờ nhận của máy con trừ nửa khứ hồi làm giờ máy chủ gần đúng (gói `captions` chưa có mốc); mốc = giờ đó + D. Hàng chờ 32 gói, đầy thì gộp về gói mới nhất |
| Nguồn vào (camera, Zoom) | `NodeInputReceiver` (Mac) dùng kiểu thuần mới `NodeInputPlayoutQueue` | Khung còn nén xếp theo `pts`, giải nén sát mốc (xem dưới bảng), trình ở `due(pts)`. Trần 3,5 giây hoặc 120 khung mỗi nguồn; quá trần thì bỏ khung cũ nhất. Khung tới muộn quá mốc: trình ngay nếu muộn dưới 100 ms, bỏ nếu muộn hơn (đếm vào `stalls`). D = 0: không xếp hàng, trình ngay như cũ |
| Tiếng chương trình | TM.15 `NodeProgramAudioPlanner` | Đã phát theo `delayMs`; chỉ đổi nguồn của `delayMs` |
| Video và nhạc nền tự phát | `VideoSyncController`, `NodeAudioSync` | Vị trí đích tính tại giờ máy chủ `bây giờ − D` thay vì `bây giờ`. Bắt đầu phát, tạm dừng, tua cũng lùi D (mốc `at + D`). Khi tiếng của máy con là "Tiếng chương trình", video chạy câm theo luật TM.15 và vẫn lùi D để khớp tiếng |

Vì sao xếp hàng khung còn nén: giữ khung đã giải nén tốn bộ nhớ (1080p BGRA 8 MB mỗi khung, 30 khung mỗi giây, D = 1 giây là 240 MB mỗi nguồn). Vì vậy `NodeInputPlayoutQueue` xếp hàng **khung còn nén** theo `pts` và chỉ đưa cho bộ giải nén sớm hơn mốc 80 ms (thời gian giải nén cộng dư); bộ giải nén trả khung kèm `pts`, bộ dựng trình ở mốc. Bộ nhớ hàng chờ khi đó cỡ 1 MB mỗi nguồn. Khung khoá bị bỏ thì bỏ tới khung khoá kế và xin khung khoá (đã có lối xin ở TM.9).

Đổi D khi đang chạy (`NodePlayoutSlew`, thuần): chênh tới 300 ms thì trượt 5 ms mỗi giây cho cả hình và tiếng (tiếng theo ±0,5% của TM.15; hình tự theo vì mốc đổi dần); chênh lớn hơn thì nhảy: tiếng tắt dần 20 ms rồi neo lại, hình giữ khung cuối tới khi hàng chờ đủ.

## 5. Máy chủ: chọn D (`NodePlayoutAdvisor`, thuần)

Đầu vào: `NodeLinkStats` của máy con (TM.14), D hiện tại, đang LIVE hay không, chế độ tay hay tự chỉnh.

```
đề nghị = làm tròn lên bội 100 ms của
          ( khứ hồi/2  +  4 × dao động  +  250 ms dư cho nén, giải nén, hàng chờ gửi
            +  1 × khứ hồi dư cho một lần TCP gửi lại )
kẹp trong 500...3000; sàn mặc định 1000 cho máy con đường xa
```

Lý do sàn 1 000: hàng chờ gửi của TM.9 và TM.15 bỏ dữ liệu cũ hơn 1 đến 1,5 giây, và một lần TCP gửi lại trên đường 40 ms mất khoảng 200 đến 300 ms; 1 giây che được hai lần gửi lại liên tiếp. Quy tắc 4 lần khứ hồi của SRT cho kết quả nhỏ hơn với đường trong nước nên không dùng làm sàn.

Luật đổi:

1. Tự chỉnh, không LIVE: theo đề nghị, đổi khi chênh từ 200 ms và đã ổn định 30 giây.
2. Tự chỉnh, đang LIVE: chỉ tăng. Tăng ngay khi `stalls ≥ 3` trong 60 giây hoặc đề nghị vượt D hiện tại 300 ms suốt 10 giây; mỗi lần tăng tối đa 500 ms, cách nhau ít nhất 30 giây.
3. Chế độ tay: không tự đổi; đường yếu chỉ cảnh báo "Độ trễ 0,5 giây thấp so với đường truyền. Nên từ 1,2 giây".
4. Máy con `lan`: luôn 0.

Lưu theo máy con (`NodeRegistry`, cùng chỗ `NodeOptions`): `playoutMode: auto | manual`, `playoutMs`. Đọc khoan dung.

Máy chủ không trì hoãn đầu ra của chính nó: hội trường chính luôn tức thời.

## 6. Tương tác với tính năng đã có

- **Đổi đồng khung (TM.7b):** máy chủ vẫn hẹn `applyAt = bây giờ + 100 ms` khi công tắc bật; máy con đường xa áp ở `applyAt + D`. `NodeHub.hasConnectedNodes` dùng để quyết định hoãn đầu ra máy chủ chỉ tính máy con `lan` (máy đường xa không cần máy chủ chờ).
- **`applied` trong báo cáo:** vẫn là cảnh đã vẽ. Cột "Trễ" ở thẻ máy con đường xa hiện `giờ vẽ − sentAt − D` (lệch so với mốc), không hiện cả D, để số có nghĩa "đúng hẹn hay trễ hẹn".
- **Camera máy con gửi về (TM.12):** chiều về không trễ thêm; hình từ phòng phụ tới hội trường chính trình ngay.
- **Ảnh thử:** ngay.
- **Mất máy chủ:** hàng chờ cảnh và khung chạy nốt tới hết rồi giữ khung cuối (người xem thấy thêm D giây chương trình sau khi đứt, rồi đứng hình). Tiếng theo TM.15 (tắt dần khi hết dữ liệu).
- **`resync`, đổi `epoch`, thu hồi:** `flush()` hàng chờ theo luật TM.7b (áp cảnh mới nhất ngay), bỏ khung nguồn vào đang chờ.

## 7. Độ bền

- Mọi hàng chờ có trần theo cả số phần tử lẫn thời gian; đầy thì bỏ cũ, không chặn, không lớn dần.
- Đồng hồ chưa tin hoặc vừa nhảy (`ClockEstimator` đang chờ 3 mẫu xác nhận): giữ ước lượng cũ; chưa có ước lượng nào thì trình ngay.
- Máy con ngủ rồi thức, hay đồng hồ đơn điệu nhảy quá 5 giây giữa hai lần xét: bỏ hết hàng chờ, xin `GET /node/scene`.
- D đổi liên tục (lỗi phía máy chủ): máy con nhận tối đa một lần đổi mỗi 2 giây, lấy bản `serial` lớn nhất.
- Không `try!`, `fatalError`, ép mở; hẹn giờ dùng `NodeTimer` có sẵn của `NodeClient`, không ngủ trong vòng dựng hình.

## 8. Test (Linux)

`NodeSyncTests/NodePlayoutTests.swift`: mã hoá so byte và khoan dung; `NodePlayoutClock.due` với đồng hồ lệch, chưa tin; `NodeApplySchedule` D = 0 cho kết quả trùng từng byte với bộ test TM.7b hiện có; D = 1 000 giữ đúng thứ tự 200 cảnh xáo trộn thời điểm tới, không cảnh nào lên trước mốc quá 1 ms; hàng chờ đầy 64; `flush`; `NodeInputPlayoutQueue` (khung muộn dưới và trên 100 ms, bỏ tới khung khoá, trần 3,5 giây, D = 0 đi thẳng); `VideoSyncController` và `NodeAudioSync` với D (vị trí đích lùi đúng D, tua và tạm dừng lùi D); `NodePlayoutSlew` (trượt 5 ms mỗi giây, nhảy khi quá 300 ms); `NodePlayoutAdvisor` (bảng đường mẫu: 20 ms/2 ms cho 1 000; 80 ms/30 ms cho 1 000; 200 ms/80 ms cho 1 100; chỉ tăng khi LIVE; trần 3 000; chế độ tay). `node-replay`: bước `playout <máy con> <ms>`; kịch bản `kich-ban-moc-phat-chung.jsonl` (hai máy con, một `lan` một `far`, mạng dao động 150 ms, đổi trang 40 lần, D đổi giữa chừng) in "lệch mốc" từng cảnh; 20 hạt giống soát bất biến: lệch mốc của máy `far` dưới 20 ms khi dao động mạng nhỏ hơn D.

## 9. Giới hạn và việc để sau

- **Tương tác hai chiều:** người ở phòng phụ nói qua Zoom sẽ nghe hội trường chậm D. Khi cần hỏi đáp trực tiếp, người phụ trách kéo D về 0,5 giây hoặc dùng tiếng Zoom cho đoạn đó. Nút "Chế độ hỏi đáp" (hạ D tạm thời rồi trả lại) là đề xuất, chưa đặc tả; ghi vào `docs/de-xuat.md`.
- Gói `captions` chưa mang giờ máy chủ nên mốc của phụ đề sai cỡ dao động mạng (vài chục ms). Thêm trường `at` vào `NodeCaptions` là thay đổi tệp nguy hiểm, để TM.18 nếu đo thấy cần.
- Khớp môi chính xác còn tuỳ độ trễ của card thu camera và của Wing; trang "Đo trễ" (TV.3) sẽ cho ô bù riêng từng nguồn. TM.16 cho sẵn chỗ cộng: `NodeInputItem` thêm trường tuỳ chọn `offsetMs` (mặc định 0), máy con cộng vào `pts`.

## 10. Chia PR

| PR | Nội dung | Nơi chạy |
| --- | --- | --- |
| 1 | Lõi: `NodePlayout`, `NodePlayoutClock`, `NodeApplySchedule` có hàng chờ, `NodeInputPlayoutQueue`, `NodePlayoutSlew`, `NodePlayoutAdvisor`, `VideoSync` và `NodeAudioSync` nhận D, hub, router, `NodeClient`, `node-replay`, test, tài liệu giao thức | Linux (Opus), sau TM.14 PR 1 và TM.15 PR 1 |
| 2 | Mac: máy con dùng hàng chờ cho cảnh, phụ đề, nguồn vào (xếp khung nén, giải nén sát mốc), video, nhạc nền; máy chủ chạy `NodePlayoutAdvisor` mỗi 5 giây, lưu theo máy con | Mac, CI macOS |
| 3 | Giao diện theo mẫu TM.14m: dòng "Độ trễ phát", "Tự chỉnh", chữ cửa sổ máy con | Mac, sau khi Phuoc duyệt mẫu |

Danh sách thử tay (PR 2, 3; hai Mac qua VPN thử, hoặc cùng mạng với công cụ Network Link Conditioner đặt trễ 40 ms, dao động, mất 1%):

1. Máy con đường xa, D tự chỉnh: dòng ghi "Tự chỉnh · đang 1,0 giây".
2. Bật tiếng chương trình và một camera quay đồng hồ bấm giây có tiếng tích tắc: ở máy con tiếng và hình khớp (lệch dưới 2 khung khi quay chậm 240 khung/giây).
3. Hát theo lời trên màn: ở máy con lời đổi đúng lúc tiếng hát tới câu mới.
4. Phát video có tiếng ở máy chủ: máy con chạy chậm đúng D, khớp tiếng chương trình.
5. Đặt mất gói 5%: D tự tăng, dòng ghi lý do; hình không giật quá một lần.
6. Kéo thanh trượt về 0,5 giây: "Tự chỉnh" tắt, cảnh báo hiện nếu đường yếu.
7. Máy con nội bộ thứ hai: đổi trang vẫn tức thời như trước, "Đổi đồng khung" vẫn chạy.
8. Rút mạng máy con: chạy nốt khoảng D giây rồi đứng ở khung cuối, không đen; cắm lại thì chạy tiếp.
