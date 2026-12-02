# TP.4 Giao diện phiên dịch

**Model:** Opus 5.5 (mẫu bổ sung TP.4m: Sonnet 5.5) · **Phụ thuộc:** TP.1m (mẫu đã có), TP.3b PR 1b (nối chốt sớm vào `CaptionSession`), TP.3b PR 2 (`ClaudeTranslator`), TP.2 PR 1; PR 3 cần TP.2 PR 2 và mẫu TP.4m được Phuoc duyệt · **Ước lượng:** PR 1 lõi 1 ngày rưỡi, PR 2 Mac 2 ngày, PR 3 Mac 2 ngày, TP.4m nửa ngày · **Chạy:** PR 1 Linux, PR 2 và PR 3 Mac (đợt 4) · **Chia PR:** ba PR cộng một PR mẫu. Không thêm thư viện. Không thêm lệnh mới vào `ShowCommand` (dùng các lệnh `setCaptions…` đã có từ TP.1).

Đưa phiên dịch tới tay người trực: bảng Phiên dịch ở cột phải của chế độ Trực tiếp, tab Cài đặt "Phiên dịch", ba phím tắt. Người trực là tình nguyện viên, đang bận bấm trang: bảng này phải **nhìn một cái là biết** (đang nghe hay không, tiếng có vào không, chữ có ra không) và **không bao giờ đòi chú ý** khi mọi thứ ổn.

## 1. Phương án ghép

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một bộ điều phối `InterpretationCoordinator` (tầng ứng dụng) nối các mảnh; trạng thái hiển thị do một hàm thuần trong lõi tính ra** | Mọi quy tắc "lúc nào hiện gì" test được trên Linux; giao diện chỉ vẽ; các mảnh (thu tiếng, nhận dạng, dịch, phụ đề, Zoom, điện thoại) hỏng riêng không kéo nhau | Thêm một lớp trung gian |
| B. Giao diện gọi thẳng `CaptionSession`, bộ thu tiếng, bộ dịch | Ít mã | Quy tắc nằm rải trong các khung nhìn, không test được trên Linux, dễ lệch giữa bảng và Cài đặt |

**Chọn A.**

## 2. Những chỗ mẫu TP.1m chưa khớp với quyết định sau này (cần mẫu bổ sung TP.4m)

Mẫu `design/translation.html` và `design/settings-translation.html` làm trước khi có kết quả TP.0. Các điểm sau **chưa có trong mẫu**, theo quy tắc của `CLAUDE.md` phải có mẫu được Phuoc duyệt trước khi code:

| Chỗ | Mẫu hiện tại | Cần đổi | Lý do |
| --- | --- | --- | --- |
| Cài đặt, nhóm Dịch vụ | Một dịch vụ "Google Cloud · nhận dạng và dịch", một khoá, "khoảng 1,40 USD mỗi giờ" | Hai dòng: **Nhận dạng tiếng nói** và **Dịch**, mỗi dòng một khoá, một nút "Kiểm tra kết nối", một dòng ước chi phí lấy từ số đo thật | TP.0: nhận dạng và dịch là hai dịch vụ khác nhau |
| Cài đặt, nhóm mới "Zoom" | Chưa có | Ô dán "Mã API phụ đề của Zoom", đèn trạng thái, dòng giải thích mã chỉ dùng cho cuộc họp này và không được lưu | TP.6 |
| Bảng, dòng đã chốt bị sửa | Chỉ có dòng nháp mờ và dòng chốt | Dòng vừa được sửa nháy nhẹ một lần (dùng lại hiệu ứng sẵn có trong `ui.css`, không thêm màu) | TP.3b: chốt sớm có sửa |
| Bảng, chi phí | Chưa có | Một dòng nhỏ khi mở rộng bảng: "Buổi này: khoảng 0,04 USD" | Phuoc cần biết tiền đang chạy |
| Bảng, đèn "đang gửi tiếng" | Mức âm có, đèn gửi chưa tách | Chấm nhỏ cạnh mức âm sáng khi tiếng đang rời máy | TP.2 mục riêng tư |

**Phuoc duyệt mẫu TP.4m ngày 2026-12-02 ("đồng ý 3", PR #84), kèm ba điểm đã quyết** (chi tiết ở `design/README.md` mục TP.4m):

1. Danh sách dịch vụ **hiện tên nhà cung cấp** (ví dụ Gemini, Claude) để bạn biết tiếng và chữ đi đâu. Hệ quả cho mã: tên hiển thị của nhà cung cấp nằm cùng chỗ với bộ chuyển đổi của nó, thêm nhà cung cấp là thêm một mục, không sửa chữ rải rác.
2. Đèn gửi tiếng là chấm **kèm chữ "Đang gửi"** khi tiếng thật sự rời máy, vòng rỗng "Không gửi" ở mọi trạng thái khác; khi bảng thu gọn chỉ còn chấm; tên nguồn tiếng bị cắt thì có chú giải khi rê chuột.
3. Nhãn **"Đã sửa" tự mất sau 10 giây**, nền chỉ nháy **một lần**; dòng bị sửa lần nữa trong 10 giây thì đếm lại, không nháy thêm quá một lần mỗi giây.

**TP.4m** (Sonnet 5.5, nửa ngày): sửa hai tệp mẫu đúng năm điểm trên, chụp lại ảnh ở 1280, 1512, 1920, không đổi gì khác. PR 2 **không** phụ thuộc TP.4m trừ ba dòng cuối của bảng (làm sau khi duyệt, trong PR 3). PR 3 chờ PR #84 của mẫu merge vào `main`.

## 3. PR 1 (Linux): lõi thuần

Trong `LiveCaption`:

```swift
public enum InterpretationPanelState: String, Sendable, Codable {
    case setup       // chưa đủ thiết lập để chạy
    case off
    case listening
    case holding     // có dòng đang giữ lại chờ lên màn
    case paused
    case resting     // tự nghỉ vì mục đang chiếu là bài hát
    case offline     // mất kết nối nhận dạng hoặc dịch, đang nối lại
    case inputLost   // mất thiết bị thu tiếng (TR.6 mục 3.2)
    case blocked     // khoá sai hoặc hết hạn mức: cần người trực vào Cài đặt
}

public struct InterpretationInputs: Sendable, Hashable {
    public var setup: SetupCheck             // đã chọn nguồn tiếng, có hai khoá, đã chọn ngôn ngữ
    public var running: Bool
    public var paused: Bool
    public var shouldRest: Bool              // từ ShowController.captionsShouldRest
    public var autoRestEnabled: Bool
    public var input: InputHealth            // ok, silent, clipping, lost
    public var speech: ServiceHealth         // ok, reconnecting(attempt:, retryIn:), rejected
    public var translation: ServiceHealth
    public var pendingLines: Int
}

public enum InterpretationStatus {
    public static func resolve(_ inputs: InterpretationInputs) -> InterpretationPanelState
    public static func note(for state: InterpretationPanelState, inputs: InterpretationInputs) -> NoteKey?
}
```

- **Thứ tự ưu tiên khi nhiều điều kiện cùng đúng** (viết thành bảng trong mã, có test cho từng cặp): `setup` > `off` > `blocked` > `inputLost` > `paused` > `resting` > `offline` > `holding` > `listening`. `inputLost`, `offline`, `blocked` là ba trạng thái mẫu TP.1m gộp trong một ô "Mất kết nối": vẽ bằng **cùng thành phần** của ô đó, chỉ khác câu chữ, nên không cần mẫu mới. Câu chữ ở bảng dưới.
- `NoteKey` là mã câu, chuỗi tiếng Việt nằm ở tầng ứng dụng:

| Trạng thái | Nhãn cạnh đèn | Dòng ghi chú |
| --- | --- | --- |
| `inputLost` | Mất tiếng vào | "Không thấy *tên thiết bị*. Cắm lại là Hệ thống tự thu tiếp." |
| `offline` | Mất kết nối | "Thử lại sau N giây, lần thứ M. Phụ đề trên màn giữ dòng cuối rồi tự xoá." (đúng mẫu) |
| `blocked` | Cần xem lại khoá | "Dịch vụ từ chối khoá API. Mở Cài đặt để kiểm tra." kèm nút "Mở Cài đặt" |
| `input == .silent` quá 10 giây khi `listening` | (giữ "Đang nghe") | "Chưa thấy tiếng ở *kênh*. Kiểm tra kênh ở bàn trộn." |
| `input == .clipping` | (giữ "Đang nghe") | "Tiếng vào quá lớn, chữ có thể sai. Giảm mức gửi ở bàn trộn." |

- `SetupCheck`: liệt kê từng thứ còn thiếu để trạng thái `setup` nói đúng việc cần làm ("Chưa có khoá dịch") thay vì một câu chung.
- `InterpretationSettings` (`Codable`, lưu ở thiết lập ứng dụng, **không** trong thư viện): thiết bị và kênh theo `uniqueID`, cặp ngôn ngữ, ngôn ngữ đích từng nơi, chính sách khi trùng ngôn ngữ, tự nghỉ, số giây giữ dòng (0 đến 5), bản dịch Kinh Thánh cho phụ đề, mã model dịch, `DraftStabilizer.Limits`. Giải mã khoan dung (thiếu trường dùng mặc định, giá trị ngoài khoảng bị kẹp). Khoá API và mã Zoom **không** nằm trong kiểu này.
- `func configuration() -> CaptionSessionConfiguration`: một chỗ duy nhất chuyển thiết lập thành cấu hình phiên.
- Test: bảng ưu tiên đủ mọi cặp; mỗi trạng thái có đúng một nhãn; khứ hồi thiết lập, tệp thiết lập hỏng và cụt cho ra mặc định; `SetupCheck` với từng thứ thiếu. Độ phủ phần mới không dưới 90.

## 4. PR 2 (Mac): bảng Phiên dịch

Đúng `design/translation.html` và `design/live.html` ở 1280, 1512, 1920.

- **`InterpretationCoordinator`** (`@MainActor`, tầng ứng dụng): giữ `CaptionSession`, nguồn tiếng, bộ nhận dạng, bộ dịch, `CaptionBroadcastHub` (TP.7), `ZoomCaptionSender` (TP.6, khi có). Mọi việc nặng chạy ở tác nhân và hàng đợi riêng của từng mảnh; bộ điều phối chỉ nhận sự kiện và gọi `ShowController.send` với `updateCaptions`, `setCaptionsRunning`, `setCaptionsPaused`. Cập nhật giao diện gộp tối đa 10 lần mỗi giây (mức âm 15 lần mỗi giây theo TP.2).
- **Bật** (`⌥T`): kiểm `SetupCheck`; thiếu thì mở thẳng tab Cài đặt ở nhóm còn thiếu. Đủ thì mở nguồn tiếng, nối dịch vụ, chuyển `listening` trong 2 giây hoặc báo trạng thái lỗi tương ứng; không bao giờ để nút ở trạng thái quay vô hạn (thời hạn 5 giây).
- **Tắt:** dừng gửi tiếng ngay, xoá phụ đề trên mọi đầu ra, đóng kết nối ở nền. **Tạm dừng** (`⌥P`): không nghe, không gửi tiếng, xoá phụ đề; thiết bị và kết nối giữ nguyên để Tiếp tục là có chữ ngay.
- **Chặn dòng** (`⌥⌫`): gọi `CaptionSession.block(lineID:)` cho dòng đang giữ cũ nhất; không có dòng giữ thì nút mờ, phím không làm gì (không kêu).
- **"Phụ đề lên":** mỗi nút gọi `setCaptionsVisible(target, …)`; nhãn ngôn ngữ lấy từ thiết lập. Nút "Điện thoại" hiện số người đang xem từ `CaptionBroadcastHub`; nút "Zoom" chỉ hiện khi đã dán mã (PR 3), trước đó ẩn.
- **Tự nghỉ:** theo `ShowController.captionsShouldRest`; nút "Vẫn dịch mục này" trong mẫu tắt tự nghỉ cho **riêng mục đang chiếu**, sang mục kế thì quy tắc trở lại.
- **Thu gọn:** nhớ trạng thái thu gọn giữa các lần mở ứng dụng.
- **Phím tắt:** kiểm xung đột với bảng phím hiện có (`docs/ui-rules.md` và `LiveKeyMonitor`); nếu `⌥T`, `⌥P`, `⌥⌫` đụng phím đã dùng thì dừng và hỏi, không tự đổi. Ba lệnh có mặt trong Bảng lệnh `⌘K` và trình đơn.
- **Khoá khi đang nhóm** (TD.2): bật Khoá không chặn ba phím này (chúng là thao tác trong buổi nhóm), nhưng chặn mở Cài đặt như mọi thứ khác.
- **Độ bền:** giết mạng, rút thiết bị, khoá sai đều chỉ đổi trạng thái của bảng; lưới trang, đầu ra và phím sang trang không chậm đi (đo khung rớt trước và sau, ghi vào mô tả PR). Bảng hỏng một phần (ví dụ bộ đếm người xem lỗi) thì phần đó để trống, không kéo cả bảng.
- **Sổ trạng thái** (TR.2): sau crash, phiên dịch mở lại ở trạng thái **Tắt** (không tự gửi tiếng đi khi chưa ai bấm); ghi rõ lý do vào mô tả PR theo quy tắc độ bền 3.

### Danh sách thử tay (PR 2)

1. Chưa thiết lập gì, bấm `⌥T`: mở đúng tab Cài đặt, bảng ghi rõ thứ còn thiếu.
2. Thiết lập xong, `⌥T`: "Đang nghe" trong 2 giây, mức âm nhảy, lời gốc và bản dịch hiện.
3. Bật "Giữ dòng 2 giây", nói một câu, bấm `⌥⌫` khi dòng đang đếm: dòng không lên màn LED.
4. `⌥P` rồi `⌥P`: phụ đề trên màn xoá rồi có lại, không mất câu đầu sau khi tiếp tục.
5. Chiếu một bài hát: bảng chuyển "Đang hát, phiên dịch nghỉ"; bấm "Vẫn dịch mục này": nghe lại; sang mục kế rồi quay lại bài hát: lại nghỉ.
6. Tắt Wi-Fi 20 giây: "Mất kết nối", đếm lùi thử lại; bật lại: tự chạy, lưới trang không khựng lúc nào.
7. Rút cáp USB của bàn trộn: "Mất tiếng vào"; cắm lại: tự thu tiếp.
8. Tắt từng nút "Phụ đề lên": chỉ nơi đó mất phụ đề.
9. Thu gọn bảng: còn một dòng có đèn, mức âm, nút; thoát và mở lại vẫn thu gọn.
10. Buộc thoát khi đang dịch, mở lại: phiên dịch Tắt, không có đèn gửi tiếng.

## 5. PR 3 (Mac): tab Cài đặt "Phiên dịch" (sau khi TP.4m được duyệt)

Đúng `design/settings-translation.html` đã bổ sung.

- **Nguồn tiếng:** danh sách thiết bị vào và "Tiếng của Zoom"; kênh; đồng hồ mức; "Nghe thử 5 giây" (thu 5 giây vào bộ nhớ, phát lại qua thiết bị phát đã chọn của Hệ thống, **không ghi đĩa, không gửi đi**). Phần này là phần giao diện mà TP.2 PR 2 để lại.
- **Ngôn ngữ:** đúng mẫu; đổi ngôn ngữ đích khi đang chạy có hiệu lực từ câu kế.
- **Dịch vụ:** hai khoá lưu Chuỗi khoá qua `SecretProviding`; ô khoá không bao giờ hiện lại khoá đã lưu (chỉ "Đã lưu" và nút "Thay khoá"); "Kiểm tra kết nối" gọi một yêu cầu nhỏ nhất có thể, thời hạn 5 giây, kết quả là một trong: đã kết nối kèm độ trễ, khoá bị từ chối, không có mạng, dịch vụ không trả lời. Dòng ước chi phí tính từ bảng giá trong cấu hình và số đo của buổi gần nhất.
- **Zoom:** ô dán mã theo TP.6 (kiểm địa chỉ ngay khi dán, báo lý do nếu từ chối), đèn trạng thái từ `ZoomCaptionStatus`.
- **An toàn, Kinh Thánh, Bảng thuật ngữ:** đúng mẫu; xoá mục thuật ngữ có Hoàn tác; bảng thuật ngữ lưu trong thư viện bằng đường đã có của TP.1.
- Bảng Phiên dịch nhận ba điểm bổ sung của TP.4m (dòng sửa, chi phí buổi này, đèn gửi tiếng).
- Bài trợ giúp ngắn "Phiên dịch: tiếng và chữ đi đâu" (riêng tư: tiếng chỉ rời máy khi đang Bật và có tiếng nói; không ghi âm; chữ gửi cho dịch vụ dịch; mã Zoom không lưu).

### Danh sách thử tay (PR 3)

1. Chọn bàn trộn và kênh lời nói: đồng hồ mức nhảy; chọn kênh trống: báo chưa thấy tiếng.
2. "Nghe thử 5 giây": nghe lại đúng tiếng vừa nói; tắt mạng vẫn chạy được.
3. Dán khoá sai, "Kiểm tra kết nối": báo khoá bị từ chối trong 5 giây, không treo.
4. Dán khoá đúng, đóng và mở lại Cài đặt: ô ghi "Đã lưu", không hiện khoá.
5. Dán một địa chỉ không phải của Zoom vào ô mã Zoom: bị từ chối kèm lý do.
6. Đổi "Đầu ra chính" sang Tiếng Anh khi đang dịch: câu kế trên LED là tiếng Anh.
7. Thêm, sửa, xoá một mục thuật ngữ rồi Hoàn tác.
8. Kiểm ở ba cỡ cửa sổ 1280, 1512, 1920: không tràn, không cắt chữ.

## 6. Tiêu chí nghiệm thu

1. Test PR 1 xanh ở `core` và `tsan`.
2. Hai danh sách thử tay đạt trên MacBook; ảnh chụp ba cỡ cửa sổ so với mẫu kèm trong mô tả PR.
3. Khung rớt của đầu ra chính khi phiên dịch chạy 10 phút không xấu hơn khi tắt quá ngưỡng đã duyệt (số đo ghi vào mô tả PR 2).
4. Không khoá API, mã Zoom, tên thiết bị riêng hay lời buổi nhóm trong nhật ký.
5. `plans/CHECKLIST.md`; `.changes/tp4-loi-trang-thai-phien-dich.md`, `tp4-bang-phien-dich.md`, `tp4-cai-dat-phien-dich.md` (`minor`).

## 7. Không làm trong task này

Vẽ phụ đề lên đầu ra và đo ngân sách khung (TP.5), tầng mạng và mã QR của trang điện thoại (TP.7 PR 2), nhà cung cấp nhận dạng thứ hai, sửa tay một dòng phụ đề trước khi lên màn, lưu bản chép lời buổi nhóm, phát tiếng dịch.
