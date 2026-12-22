# TM.18 Độ bền và giám sát phòng nhóm phụ

Trạng thái: đặc tả code (Fable 5.2, 2026-12-22). Mẫu TM.18m Phuoc duyệt 2026-12-22 18:21 giờ VN kèm lựa chọn Trang chờ mặc định bật. Thuộc phương án B của `plans/giai-doan-2b/phong-nhom-phu-tu-xa.md` mục 6. Dựa trên TM.14 (đo đường, `NodeWarning.linkWeak`), TM.15 (`NodeProgramAudioReport`), TM.16 (độ trễ phát), TM.17 (bậc hình). Phần lõi và Kiểm tra trước buổi nhóm không cần giao diện mới; bảng tình trạng và Trang chờ cần bổ sung mẫu TM.14m.

## 1. Việc cần giải

Phòng phụ ở thành phố khác: khi có sự cố, người điều khiển ở hội trường chính không nhìn thấy, không nghe thấy phòng đó. Người phụ trách phòng phụ có thể không rành kỹ thuật. Bốn câu phải trả lời được mà không cần gọi điện:

1. Trước buổi nhóm: phòng phụ đã sẵn sàng chưa (nối, đồng hồ, media, tiếng, hình)?
2. Trong buổi nhóm: phòng phụ đang thấy và nghe gì, có ổn không?
3. Khi đứt đường: phòng phụ thấy gì, bao lâu thì tự hồi, có cần ai bấm gì không?
4. Sau buổi nhóm: đã có sự cố nào, lúc mấy giờ, kéo dài bao lâu?

## 2. Hành vi nhìn từ người dùng

### 2.1 Kiểm tra trước buổi nhóm (máy chủ)

Mục mới "Phòng phụ" trong Kiểm tra trước buổi nhóm, chỉ hiện khi có máy con đường xa đã ghép. Mỗi dòng một kết quả Đạt, Lưu ý, Lỗi kèm cách sửa:

| Kiểm | Lỗi khi | Lưu ý khi |
| --- | --- | --- |
| Đang nối | Máy con đường xa đã ghép mà không nối | |
| Bản ứng dụng | Khác `NodeProtocolVersion` | Khác bản nhưng cùng giao thức |
| Đồng hồ | Dưới 4 mẫu sau 20 giây | Sai số (nửa khứ hồi) trên 60 ms |
| Đường truyền (thử 30 giây) | Mất liên lạc trong lúc thử | Khứ hồi trên 250 ms, dao động trên 60 ms, hay có lượt mất |
| Media của chương trình hôm nay | Thiếu tệp đang nằm trong chương trình | Còn đang chép (kèm thời gian còn lại) |
| Phông chữ | Máy con báo thiếu phông đang dùng | |
| Tiếng chương trình | Công tắc bật, máy con đặt "Tiếng chương trình" mà không nhận được luồng, hoặc máy chủ không thấy thiết bị tiếng | Công tắc đang tắt; mức tiếng nguồn im suốt 30 giây thử; máy con báo thiếu mẫu |
| Hình | Máy con báo không giải nén được nguồn đang lên màn | Bậc hình dưới 720p |
| Độ trễ phát | | Chế độ tay và thấp hơn mức đề nghị từ 300 ms |
| Màn của máy con | Số màn ít hơn số màn đã gán | Màn dưới 50 Hz |
| Chống ngủ | Máy con báo không giữ được máy thức | |

Nút "Thử phòng phụ" chạy lại riêng mục này (30 giây), kèm Ảnh thử có tiếng bíp 1 kHz 2 giây qua đường tiếng chương trình để người phụ trách phòng phụ xác nhận "thấy và nghe".

### 2.2 Bảng tình trạng trong buổi nhóm

- Máy chủ: thẻ máy con đường xa (đã có dòng Mạng, Độ trễ phát) thêm dòng "Đang phát": "Hình 1080p · Tiếng đang phát · Chữ khớp" và 5 sự kiện gần nhất có giờ ("10:42:07 Đường yếu 18 giây", "10:42:09 Hạ hình 720p"). Chấm trên thanh công cụ: xanh lá, vàng chanh, đỏ theo máy con xấu nhất.
- Cảnh báo nhẹ ở màn điều khiển (thanh cảnh báo sẵn có, không hộp thoại): "Phòng phụ mất liên lạc 12 giây, đang tự nối lại"; tự tắt khi hồi. Mất quá 60 giây: thêm gợi ý "Nhắn người phụ trách chuyển sang Zoom dự phòng".
- Máy con: cửa sổ máy con có khối tình trạng lớn, đọc được từ xa 3 mét: "Đang nhận từ hội trường chính" (xanh lá), "Đường yếu, Hệ thống đang tự chỉnh" (vàng chanh), "Mất liên lạc 00:12, đang tự nối lại. Không cần bấm gì" (đỏ). Sau 60 giây mất: thêm dòng "Nếu cần, mở Zoom theo hướng dẫn dự phòng".

### 2.3 Khi đứt đường (phòng phụ thấy gì)

| Thời gian đứt | Màn phòng phụ | Tiếng |
| --- | --- | --- |
| 0 đến D | Chạy nốt phần đã nhận (TM.16) | Chạy nốt |
| D đến 30 giây | Giữ khung cuối | Tắt dần 20 ms rồi im (TM.15) |
| Sau 30 giây (cài đặt được 10 đến 120, hoặc Không bao giờ) | **Trang chờ của phòng phụ** (mặc định bật, ảnh Hệ thống cấp sẵn) | Im |
| Nối lại | Bỏ hàng chờ cũ, lấy cảnh hiện tại, hiện ngay; hình nguồn vào có lại ở khung khoá đầu | Lên dần 200 ms khi đủ đệm |

Trang chờ của phòng phụ: một ảnh hoặc video lặp không tiếng do máy chủ chọn (Cài đặt › Máy con › thẻ máy con đường xa › "Trang chờ khi mất liên lạc"), nằm trong Danh sách cần có ở nhóm ưu tiên cao nhất để luôn có sẵn trên đĩa máy con. **Mặc định bật (Phuoc chọn 2026-12-22 18:21 giờ VN: "Duyệt, Trang chờ mặc định bật"):** chưa chọn ảnh thì dùng ảnh Hệ thống cấp sẵn (nền tối, dòng "Đang nối lại với hội trường chính", vẽ tại máy con bằng bộ dựng chữ sẵn có nên không cần chép tệp), hiện sau 30 giây. Chọn "Không bao giờ, giữ hình cuối" thì về hành vi giữ khung cuối. Ảnh cấp sẵn không dùng hình, biểu tượng tôn giáo hay tên Hội Thánh; người dùng muốn thì chọn ảnh riêng. Trang chờ không bao giờ hiện khi máy chủ chủ động gửi `bye` (khi đó theo "Khi máy chủ thoát" sẵn có).

Không tự chuyển sang Zoom: Zoom dự phòng do người phụ trách phòng phụ mở theo `docs/huong-dan-phong-nhom-phu.md`; ứng dụng chỉ nhắc.

### 2.4 Sau buổi nhóm

Cài đặt › Máy con › "Nhật ký phòng phụ": danh sách sự kiện của 10 buổi gần nhất, nút "Chép" (chép văn bản vào bộ nhớ tạm). Không có địa chỉ mạng trong nhật ký.

## 3. Lõi (`NodeSync`)

### 3.1 Sẵn sàng (`NodeRemoteReadiness`, thuần)

```swift
public struct NodeRemoteReadinessInput: Sendable {     // gom từ NodeStatus, NodeReport, cài đặt
    var connected: Bool; var protocolMatches: Bool; var appVersionMatches: Bool
    var clock: NodeClockReport?; var link: NodeLinkStats?; var probeLostContact: Bool
    var media: NodeMediaReport?; var missingProgramMedia: Int; var missingFonts: [String]
    var programAudioOn: Bool; var audioSource: NodeAudioSource; var programAudio: NodeProgramAudioReport?
    var hostAudioDevicePresent: Bool; var hostLevelSilent: Bool
    var undecodableInputs: [InputSourceID]; var lowestVideoHeight: Int?
    var playout: NodePlayout; var playoutManual: Bool; var advisedDelayMs: Int
    var displays: Int; var assignedDisplays: Int; var minRefreshHz: Double?; var keepsAwake: Bool?
}
public enum NodeRemoteReadiness {
    public static func findings(_ input: NodeRemoteReadinessInput) -> [NodeReadinessFinding]  // thứ tự cố định theo bảng 2.1
}
public struct NodeReadinessFinding: Sendable, Hashable { var check: Check; var level: Level; var detailKey: String; var values: [String] }
```

Chữ hiển thị ở `NodeHostText` (tiếng Việt, xưng "Hệ thống"). `PreflightChecks` (CoreModel) nhận kết quả qua một kiểu trung gian thuần (`PreflightExternalFinding`) để CoreModel không phụ thuộc `NodeSync`; tầng ứng dụng nối hai bên. Tên trường thật theo mã TM.14 đến TM.17 đã merge; lệch tên thì theo mã, không đổi mã.

### 3.2 Máy con báo thêm (`NodeReport`, trường tuỳ chọn, tương thích ngược)

- `awake: Bool` (đang giữ được máy thức).
- `standby: Bool` (đang hiện Trang chờ).
- **Tên trong mã (2026-12-22):** TM.11 dự phòng nóng đã dùng `standby`, nên phần Trang chờ trong mã và giao thức tên là `holding` (`NodeOptions.holding`, báo cáo `holding`, cảnh báo `holdingShown`). Chỗ nào trong đặc tả này ghi `standby` thì đọc là `holding`; chữ trên giao diện vẫn là "Trang chờ".
- `presenting: { video: Int? (chiều cao nguồn chính), lateFrames: Int, audio: "playing" | "waiting" | "off" }` gom từ số đã có của TM.15, TM.16, TM.17 để máy chủ không phải suy ra.

### 3.3 Trang chờ (`NodeStandby`, thuần)

- `NodeOptions` thêm `standby: { mediaID: MediaID?, afterSeconds: Int }` (đọc khoan dung; `afterSeconds` kẹp 10 đến 120, 0 là không bao giờ; **thiếu trường là 30 giây với ảnh cấp sẵn** cho máy con `far`, máy con `lan` thiếu trường là không bao giờ). `mediaID == nil` và `afterSeconds > 0`: dùng ảnh cấp sẵn.
- `NodeStandbyPolicy.decide(lostFor:, playoutDrained:, options:, mediaAvailable:, masterSaidBye:) -> .keepLast | .standby`.
- `MediaManifestBuilder`: tệp Trang chờ vào nhóm ưu tiên cao nhất của máy con đó.
- Nối lại: `NodeClient` ra việc `.leaveStandby` trước cảnh đầu tiên; cảnh đầu tiên sau nối lại áp ngay (không chờ D) để thoát Trang chờ nhanh, các cảnh sau theo D.

### 3.4 Nhật ký buổi nhóm (`NodeServiceJournal`, thuần, tầng ứng dụng lưu)

```swift
public struct NodeJournalEntry: Sendable, Hashable, Codable {
    var at: Date; var node: NodeID; var kind: Kind; var seconds: Int?; var value: String?
    enum Kind: String, Codable { case connected, lost, restored, weak, weakEnded, videoLevel, playoutChanged,
                                  audioLost, audioRestored, standbyShown, mediaMissing, readinessFailed }
}
public struct NodeServiceJournal: Sendable, Codable {   // một buổi: từ lúc bật LIVE (hoặc máy con nối khi đang LIVE) tới khi tắt LIVE 10 phút
    public static let maxEntries = 500                   // đầy thì gộp các mục videoLevel liền nhau, rồi bỏ cũ nhất
    public mutating func observe(previous: NodeStatusSnapshot, current: NodeStatusSnapshot, now: Date)
    public func text(names: [NodeID: String]) -> String  // văn bản tiếng Việt, không địa chỉ mạng
}
```

Sự kiện sinh từ so sánh hai ảnh chụp tình trạng liên tiếp (không rải lệnh ghi khắp nơi). Dao động ngắn gộp lại: `weak` rồi `weakEnded` cách nhau dưới 5 giây chỉ ghi một mục. Lưu tối đa 10 buổi dạng JSON trong thư mục Application Support của ứng dụng (ghi ở nền, tệp tạm rồi đổi tên; tệp hỏng thì bỏ, không báo lỗi lên màn).

### 3.5 Cảnh báo

`NodeWarning` thêm `standbyShown(NodeID)`, `remoteLost(NodeID, seconds: Int)` (thay `offline` cho máy con đường xa để câu chữ nói "phòng phụ" và có số giây). `NodeWarningGate` giữ ân hạn sẵn có.

## 4. Mac

- Máy chủ: `PreflightController` thêm mục "Phòng phụ" và nút "Thử phòng phụ" (dùng `NodeTestPatternSchedule` sẵn có; tiếng bíp phát qua `NodeProgramAudioSender` bằng một bộ tạo sóng chèn vào đường nén, không ra loa hội trường). `NodeBridge` nuôi `NodeServiceJournal` mỗi lần `NodeStatus` đổi (đã có nhịp cập nhật), lưu ở hàng đợi nền.
- Máy con: giữ máy thức khi đang ở chế độ máy con (`ProcessInfo.beginActivity` với `.idleDisplaySleepDisabled`, `.idleSystemSleepDisabled`; hiện chưa có trong mã, kiểm lại trước khi thêm); báo `awake`. Trang chờ vẽ bằng đường dựng hình sẵn có (một cảnh cục bộ chỉ có lớp nền từ `NodeMediaLocator`), không thêm cửa sổ mới. Khối tình trạng lớn trong cửa sổ máy con.
- Máy con tự mở lại: mục Cài đặt của cửa sổ máy con "Mở cùng máy" (`SMAppService.mainApp`), mặc định hỏi một lần khi ghép qua đường xa. Tra tài liệu ServiceManagement hiện hành trước khi viết.

## 5. Độ bền

- Kiểm tra, nhật ký, cảnh báo đều là hàm thuần trên ảnh chụp tình trạng; không gọi mạng, không chặn luồng chính.
- Trang chờ thiếu tệp hoặc tệp hỏng: dùng ảnh cấp sẵn; ảnh cấp sẵn cũng không vẽ được thì giữ khung cuối.
- Nhật ký đầy, đĩa đầy, tệp hỏng: bỏ qua lặng lẽ, ghi một dòng nhật ký hệ thống mã `node`.
- Tiếng bíp thử không bao giờ phát khi đang LIVE (nút bị khoá, kèm lý do).
- Không `try!`, `fatalError`, ép mở.

## 6. Test (Linux)

`NodeRemoteReadinessTests`: từng dòng bảng 2.1 ở ba mức, thứ tự cố định, máy con bản cũ thiếu trường (ra "Chưa có số liệu", mức Lưu ý, không Lỗi). `NodeStandbyTests`: bảng 2.3, `bye`, tệp thiếu, nối lại thoát ngay, `NodeOptions.standby` tương thích ngược so byte, tệp Trang chờ đứng đầu Danh sách cần có. `NodeServiceJournalTests`: gộp dao động, trần 500, văn bản không chứa địa chỉ (soát bằng biểu thức tìm IPv4, IPv6 trên đầu ra của 20 kịch bản hạt giống), mã hoá vòng kín, tệp hỏng. `node-replay`: kịch bản `kich-ban-buoi-nhom-phong-phu.jsonl` dài 2 giờ giả lập (đường yếu 6 lần, đứt 3 lần: 5 giây, 40 giây, 4 phút; máy chủ mở lại một lần) in nhật ký buổi nhóm và các lúc Trang chờ; bất biến: không lúc nào đen, mọi `lost` có `restored` hoặc kết thúc buổi, số mục không quá trần.

## 7. Chia PR

| PR | Nội dung | Nơi chạy |
| --- | --- | --- |
| 1 | Lõi: `NodeRemoteReadiness`, báo cáo thêm, `NodeStandby`, `NodeServiceJournal`, cảnh báo, chữ, `node-replay`, test, tài liệu giao thức | Linux (Opus) |
| 2 | Mac không cần mẫu mới: mục "Phòng phụ" trong Kiểm tra trước buổi nhóm (dùng khuôn dòng sẵn có), chống ngủ, nuôi và lưu nhật ký, cảnh báo ở thanh cảnh báo sẵn có, Trang chờ qua khoá thử `TCNodeStandbyMedia`, bổ sung `docs/huong-dan-phong-nhom-phu.md` (bảng "thấy gì thì làm gì" cho người phụ trách phòng phụ) | Mac, CI macOS |
| 3 | Giao diện cần mẫu: dòng "Đang phát" và sự kiện gần nhất trên thẻ máy con, ô chọn Trang chờ, khối tình trạng lớn ở cửa sổ máy con, "Nhật ký phòng phụ", "Mở cùng máy". Mình bổ sung các trạng thái này vào mẫu TM.14m sau khi Phuoc duyệt bản hiện tại | Mac, sau khi Phuoc duyệt |

Danh sách thử tay (PR 2; hai Mac qua VPN thử):

1. Mở Kiểm tra trước buổi nhóm khi máy con đường xa tắt: mục "Phòng phụ" báo Lỗi "chưa nối".
2. Bật máy con, bấm "Thử phòng phụ": 30 giây sau mọi dòng Đạt; máy con hiện Ảnh thử và kêu bíp.
3. Tắt công tắc "Gửi tiếng chương trình" rồi thử lại: dòng Tiếng ra Lưu ý.
4. Xoá một video của chương trình khỏi bộ đệm máy con: dòng Media báo đang chép kèm thời gian.
5. Bật LIVE, rút mạng máy con 40 giây: máy con chạy nốt, giữ khung cuối, tới giây 30 hiện Trang chờ (đã đặt bằng khoá thử); máy chủ có cảnh báo nhẹ kèm số giây.
6. Cắm lại: máy con về cảnh hiện tại trong 3 giây, tiếng lên dần, cảnh báo tự tắt.
7. Để máy con 30 phút không chạm: màn không tắt, máy không ngủ.
8. Tắt LIVE, mở tệp nhật ký buổi: có đủ mục mất, hồi, Trang chờ với giờ đúng; không có địa chỉ mạng.

## 8. Đề xuất chưa làm (ghi `docs/de-xuat.md`)

- Nhắn chữ ngắn từ máy chủ tới cửa sổ máy con ("Chuẩn bị chuyển sang Zoom") và nút "Phòng phụ báo ổn" chiều ngược lại. Tham khảo: tin nhắn màn nhắc (stage message) của ProPresenter.
- Hình thu nhỏ màn phòng phụ gửi về máy chủ mỗi 5 giây (nhìn tận mắt phòng phụ đang chiếu gì), dùng lại đường camera máy con của TM.12.
- "Chế độ hỏi đáp" hạ D tạm thời (đã nêu ở TM.16 mục 9).

## 9. Cần xác nhận

- Người phụ trách phòng phụ là ai, mức quen máy (quyết định độ chi tiết của tài liệu hướng dẫn và có cần "Mở cùng máy" mặc định bật).
- Thời gian chờ trước khi hiện Trang chờ: đang đặt 30 giây.
