# TL.13 Cầu sang grandMA2 và bàn MIDI cho đèn

**Đặc tả:** Opus 5.5 (2026-12-22 giờ VN, đêm làm xuyên theo lời Phuoc; bản ngắn, chưa qua Fable) · **Code:** Opus 5.5 · **Phụ thuộc:** N11 (thiết bị ngoài, `DeviceCommand`, `DeviceCommandDispatcher`, bàn MIDI vào), TL.5 (cần tổng đèn), TL.8 (Cảnh đèn theo trang, mục) · **Ước lượng:** 3 ngày, bốn PR (mục 8) · **Tệp nguy hiểm:** `CoreModel/Control/ExternalDevice.swift` (định dạng lưu `AppSettings.externalDevices`, chỉ cộng thêm), `CoreModel/Control/ControlBinding.swift` (không sửa; cần gạt lưu riêng)

Lời Phuoc:
- "Nếu code thêm 1 app nối với grandMA2 để control thì sao" (2026-12-20).
- "Đề xuất bàn MIDI phù hợp" (2026-12-20).
- "Các chức năng còn lại code xuyên đêm, nhắc hàng giờ để không ngủ quên" (2026-12-22).

Phuoc **chưa chọn** phương án trên thẻ tư vấn ngày 20/12. Vì vậy cả ba phần dưới đây đều **tắt sẵn**, và mọi lựa chọn ở mục 7 là giả định.

## 1. Mục tiêu

Có ba phần:
1. **Đích "grandMA2"** trong "Gửi lệnh ra thiết bị" (phương án A ngày 20/12). Hệ thống trên Mac gửi dòng lệnh qua Telnet (cổng 30000) tới grandMA2 onPC trên PC, ví dụ `Go Executor 1.5`, `Goto Cue 3 Executor 1.1`, `Off Executor 1.5`. Trang, mục, Thao tác nhanh và phím tắt gửi được lệnh này. Đèn vẫn do MA2 và bàn Wing điều khiển như cũ.
2. **Cần gạt MIDI điều khiển mức**:
   - một cần gạt làm cần tổng của mảng Đèn (`LightingCommand.setGrandMaster`);
   - các cần còn lại kéo fader executor của MA2 (`Executor 1.5 At 60`).
3. **Đèn trên nút MIDI báo trạng thái**: nút gán cho Cảnh đèn N sáng khi cảnh đó đang chạy, mờ khi có cảnh mà chưa chạy, tắt khi không có gì. Có bảng màu riêng cho Akai APC mini MK2 (bàn khuyến nghị ngày 20/12) và bảng chung (lực 127 hoặc 0) cho bàn khác.

Không làm:
- Không đọc ngược trạng thái từ MA2 về (cổng 30001 chỉ đọc là việc sau).
- Không nhập show hay patch từ MA2 (TL.10 vẫn hoãn).
- Không làm MIDI Show Control, vì Telnet đủ dùng và không cần thêm dây (phương án B ngày 20/12).
- Không cho cần gạt điều khiển mức từng Nhóm đèn trong mảng Đèn, vì máy đèn chưa có mức nhóm. Ghi thành việc sau.
- Không gửi gì tới thiết bị thật khi chưa có lời Phuoc.

## 2. Dữ kiện về grandMA2 (đã tra 2026-12-22)

- Telnet bật ở Setup › Console › Global Settings › Telnet: chọn "Login Enabled" (mặc định là "Login Disabled"). Cổng 30000 cho lệnh, 30001 chỉ đọc System Monitor. Không dùng cổng 23. Nguồn: [MA help: Remote control via Telnet](https://help2.malighting.com/Page/grandMA2/remote_control_telnet/en/3.3).
- Phải đăng nhập bằng một người dùng có trong show, phân biệt hoa thường. MA khuyên tạo người dùng riêng cho Telnet. Mọi lệnh gõ được ở dòng lệnh của MA2 đều chạy được qua Telnet.
- Cú pháp đăng nhập: `Login "Tên" "mật khẩu"`. Nguồn: [MA help: Login keyword](https://help.malighting.com/grandMA2/en/help/key_keyword_login.html).
- Lúc vừa nối, MA2 hiện như đã đăng nhập bằng khách, nhưng chưa phải vậy.
- **Chưa kiểm trên máy thật:** lời đáp chính xác khi đăng nhập được hoặc sai, kiểu xuống dòng. Bộ đọc lời đáp vì thế đi theo kiểu khoan dung (mục 4.3), và mọi số đo nằm ở bước thử tay.

## 3. Mô hình (CoreModel/Control, chỉ cộng thêm)

- `ExternalDevice.Link.grandMA2(host: String, port: UInt16, user: String)`:
  - khoá `type = "grandMA2"`, cổng mặc định 30000, người dùng mặc định `"administrator"`;
  - mật khẩu lưu ở Keychain theo mã thiết bị, như PJLink, không ghi vào `.tccfg`.
  - Bản cũ mở danh sách có thiết bị loại mới thì `decodeList` bỏ riêng mục đó (đã có sẵn).
- `DeviceCommand.grandMA2(GrandMA2Command)`, khoá `type = "grandMA2"`. `GrandMA2Command` có các dạng:
  - `go(Executor)`, `goBack(Executor)`, `off(Executor)`;
  - `gotoCue(cue: Double, Executor)`;
  - `fader(Executor, percent: Double)`, kẹp 0...100, làm tròn 1 chữ số;
  - `macro(Int)` (Go Macro N, 1...9999);
  - `raw(String)`: tối đa 200 ký tự in được, không xuống dòng, không dấu `"` lẻ. Đây là đường thoát cho lệnh chưa có sẵn.
- `GrandMA2Command.Executor`: trang 1...9999, số 1...999, viết `1.5`.
- `accepts`: `.grandMA2` chỉ nhận `.grandMA2`. `summary` có dạng "grandMA2: Go Executor 1.5".
- Không thêm lỗi mới: dùng lại `DeviceSendFault.password`; `StandbyStepText` đổi lời báo khi đích là grandMA2: "Kiểm tra tên, mật khẩu người dùng Telnet trên MA2".

## 4. Lõi Telnet (ControlLink/GrandMA2Telnet.swift, thuần)

### 4.1 Dòng lệnh
`GrandMA2Codec.line(for:) -> String?` trả lệnh đã dựng, kết thúc bằng `\r\n`; trả `nil` khi lệnh không hợp lệ. Bảng dựng:
- `go` → `Go Executor 1.5`
- `goBack` → `GoBack Executor 1.5`
- `off` → `Off Executor 1.5`
- `gotoCue` → `Goto Cue 3 Executor 1.5` (cue có phần lẻ thì viết `3.5`)
- `fader` → `Executor 1.5 At 60`
- `macro` → `Go Macro 3`
- `raw` → giữ nguyên

`loginLine(user:password:)` dựng `Login "user" "pass"`. Tên hay mật khẩu có `"` hoặc ký tự điều khiển thì trả `nil`, vì MA2 không có cách thoát dấu nháy.

### 4.2 Phiên
`GrandMA2Session` là máy trạng thái thuần, không giữ socket:
- Các trạng thái: `connecting`, `loggingIn`, `ready`, `failed(DeviceSendFault)`.
- `connected()` trả dòng đăng nhập.
- `receive(_ bytes:)`:
  - tách dòng theo `\r` hoặc `\n`;
  - bỏ chuỗi điều khiển Telnet (IAC 0xFF + 2 byte) và mã màu ANSI;
  - dòng dài hơn 512 byte bị cắt;
  - trả về sự kiện.
- `send(_:)` xếp lệnh khi đang chờ đăng nhập và trả ngay khi đã `ready`.
- Hàng chờ tối đa 16 lệnh, giống `DeviceQueue`. Hàng đầy thì bỏ lệnh cũ nhất và đếm số lệnh bị bỏ.

### 4.3 Đọc lời đáp (khoan dung)
- Dòng có `Logged in` hoặc `logged in as` (không phân biệt hoa thường) thì sang `ready`.
- Dòng có `Login failed`, `Invalid password`, `Unknown user` hoặc `not allowed` khi đang `loggingIn` thì sang `failed(.password)`.
- Không thấy dòng nào khớp: sau `loginQuietSeconds` (0,6 s), lớp mạng gọi `quietElapsed()` và phiên coi như `ready`.
- Sau khi `ready`, dòng có `Error`, `Illegal` hoặc `UNKNOWN COMMAND` thì báo sự kiện `rejected(line)`. Lớp mạng đưa sự kiện này thành cảnh báo nhẹ, phiên vẫn `ready`.

### 4.4 Cần gạt
Cần gạt kéo nhanh có thể sinh hàng chục tin mỗi giây. `GrandMA2Session.send` gộp các lệnh `fader` cùng executor còn trong hàng chờ, chỉ giữ giá trị cuối. Lớp mạng gửi tối đa 20 lệnh cần gạt mỗi giây cho mỗi thiết bị.

## 5. Cần gạt MIDI (CoreModel/Control/MIDIFaderBinding.swift + ControlLink/MIDIFaderPickup.swift)

- `MIDIFaderBinding`: `id`, `trigger: MIDITrigger` (luôn `.controlChange`) và `target`. Đích là một trong hai dạng:
  - `.lightingGrandMaster`;
  - `.grandMA2Fader(device: UUID, executor: GrandMA2Command.Executor)`.
- `MIDIFaderBinding.decodeList` đọc khoan dung, giữ tối đa 16 cần.
- Lưu ở `AppSettings.midiFaders` (PR 3). Lưu riêng, không vào `KeyBindingSet`, vì cần gạt mang giá trị chứ không phải một lần nhấn. Nhờ vậy `MIDIPressDetector` giữ nguyên.
- `MIDIFaderPickup` (bắt kịp mềm): cần vật lý chỉ điều khiển khi đã đi qua mức hiện tại (sai lệch không quá 3/127), để mức không nhảy lúc vừa chạm cần. Nếu mức đổi từ nơi khác (thanh trượt trên màn hình, khôi phục sổ) thì phải bắt kịp lại. Hàm:
  - `pickup.receive(value: UInt8, current: Double) -> Double?`
  - `pickup.externalChange()`
- CC đã gán cho cần gạt thì không được gán làm nút nữa. Hai chỗ báo trùng: `MIDIFaderBinding.conflicts(with: [ControlBinding])` và tab Phím tắt.

## 6. Đèn trên nút (ControlLink/MIDIPadFeedback.swift)

- `MIDIPadState`: `off`, `available`, `active`.
- `MIDIPadProfile`:
  - `.generic`: nốt bật cùng kênh của nút, lực 127 khi `active`, 20 khi `available`, 0 khi `off`.
  - `.apcMiniMK2`: kênh 6 cho sáng đủ; lực là số màu (`active` = 21 xanh lá, `available` = 3 trắng, `off` = 0).
  - Số màu và kênh theo tài liệu giao thức của Akai, **chưa kiểm trên bàn thật**.
- `MIDIPadFeedbackPlanner.plan(bindings:states:previous:) -> [MIDIOutMessage]`: chỉ gửi nút đổi trạng thái. Lần đầu, hoặc khi bàn vừa cắm lại, gửi đủ. Chỉ nút gán bằng `.note` có đèn.
- Trạng thái lấy từ hành động của nút:
  - `lightScene(N)`: `active` khi Cảnh đèn thứ N là nền hoặc đang chồng; `available` khi cảnh có mà chưa chạy; `off` khi không có hoặc mảng Đèn tắt.
  - Hành động khác giữ `off`. Đây là chỗ mở rộng về sau, ví dụ cho Thao tác nhanh đang chạy.
- Cài đặt `MIDIPadFeedbackSettings`: `isEnabled` mặc định tắt, `profile`, và `device` (tên bàn nhận đèn, bỏ trống là mọi bàn).

## 7. Giả định tự chọn (chưa hỏi Phuoc, đổi được)

| # | Giả định | Lý do |
| --- | --- | --- |
| 1 | Cả ba phần tắt sẵn, không có thiết bị nào được tạo tự động | Phuoc chưa chọn phương án |
| 2 | Telnet, không dùng MSC | Không cần thêm dây; MSC cần cổng MIDI ở PC |
| 3 | Lệnh dựng sẵn theo Executor (trang.số), có thêm `raw` | Ba câu hỏi về show MA2 (executor hay cue list) chưa có lời đáp, nên để cấu hình được |
| 4 | Người dùng mặc định `administrator`, mật khẩu ở Keychain | Theo cách làm của PJLink |
| 5 | Cần gạt cho cần tổng và fader executor MA2; chưa có mức Nhóm đèn | Máy đèn chưa có mức nhóm |
| 6 | Bắt kịp mềm với sai lệch 3/127 | Không làm đèn nhảy giữa buổi nhóm |
| 7 | Đèn nút chỉ báo Cảnh đèn | Đúng phần đã đề xuất ngày 20/12 |

## 8. Chia PR

1. **PR 1 (Linux, đêm 22/12):** đặc tả này + lõi mục 3 đến 6 + test với máy giả lập. Mẫu giao diện đi cùng PR.
2. **PR M:** mẫu `design/devices-grandma2.html` gồm Cài đặt › Thiết bị (thêm grandMA2, Gửi thử), bảng Lệnh ra thiết bị, Cài đặt › Phím tắt (nhóm Cần gạt MIDI, đèn nút). **Chờ Phuoc duyệt.**
3. **PR 2 (Mac, không giao diện):**
   - `DeviceTransport` nối Telnet bằng `NWConnection` TCP: hạn nối 2 giây, giữ kết nối, tự nối lại 1, 2, 5 giây, không chặn luồng chính.
   - `MIDIInputService` chuyển CC của cần gạt sang `MIDIFaderPickup`.
   - Thêm `MIDIOutput` cho đèn nút.
4. **PR 3 (Mac, sau khi mẫu được duyệt):** giao diện theo mẫu.

## 9. Test (PR 1)

- Khứ hồi JSON của `Link.grandMA2`, `DeviceCommand.grandMA2`, `MIDIFaderBinding`. Loại lạ bị bỏ riêng.
- Bảng dòng lệnh: mọi dạng lệnh, cue có phần lẻ, fader kẹp và làm tròn, `raw` bị từ chối khi xuống dòng, dư dấu nháy hoặc dài quá.
- Phiên với máy giả lập MA2 (chuỗi byte ghi sẵn):
  - lời chào có IAC và ANSI;
  - đăng nhập được, đăng nhập sai, không có lời đáp (`quietElapsed`);
  - lệnh xếp chờ trước khi đăng nhập xong rồi được gửi đúng thứ tự;
  - lệnh bị MA2 từ chối;
  - hàng chờ đầy;
  - gộp lệnh fader;
  - rác ngẫu nhiên 10.000 gói không làm hỏng phiên.
- Bắt kịp mềm: cần nằm dưới mức không đổi gì, kéo qua mức thì bắt, mức đổi từ ngoài thì phải bắt lại.
- Đèn nút: lần đầu gửi đủ, lần sau chỉ gửi phần đổi, mảng Đèn tắt thì mọi nút tắt, bảng màu APC.
- Trùng CC giữa cần gạt và nút.

## 10. Thử tay (khi Phuoc cho, cần PC chạy MA2 cùng mạng)

1. Trên MA2: bật Telnet "Login Enabled", tạo người dùng riêng.
2. Trong Hệ thống: Cài đặt › Thiết bị › thêm grandMA2 (địa chỉ IP của PC), bấm "Gửi thử". Dòng trạng thái phải báo "Đã đăng nhập".
3. Gắn "Go Executor 1.1" vào một mục. Bấm mục đó, MA2 phải chạy executor đó.
4. Gán cần gạt 1 của APC mini cho cần tổng. Kéo cần lên xuống: mức không được nhảy lúc vừa chạm cần.
5. Bật đèn nút. Chạy Cảnh đèn 1, nút gán cho nó phải sáng xanh.
6. Rút dây mạng của PC: Hệ thống chỉ báo cảnh báo nhẹ, không treo. Cắm lại dây: Hệ thống tự nối lại.

## 10b. Ghi chú PR 2 (23/12)

- Lần gửi quá 2 giây mà chưa vào được MA2 thì báo lỗi **và bỏ lệnh đang chờ** (`GrandMA2Session.discardQueue()`), để PC nối lại giữa buổi nhóm không chạy "Go" cũ muộn. Lệch mục 4.2 (ban đầu giữ hàng chờ khi mất kết nối).
- Sai mật khẩu: không tự nối lại; lần gửi sau thử đăng nhập lại từ đầu (`restart()`), vì bạn có thể vừa sửa người dùng trên MA2.
- Tự nối lại chỉ khi có lệnh trong 10 phút gần nhất.
- Mật khẩu MA2 dùng chung kho Keychain của PJLink (`PJLinkPasswordStore`, theo mã thiết bị).
- Chưa biết mức fader trên MA2 thì cần gạt bắt ngay ở lần chạm đầu.
- `.tccfg` chưa mang `midiFaders`, `midiPadFeedback` (theo máy, như bàn MIDI gắn với máy).

## 11. Nhật ký QC mẫu `design/grandma2-midi.html` (tự chấm, 22/12)

Chấm theo oneway-design-qc (UI, UX, A11Y; HS không áp dụng vì là công cụ nội bộ). Cỡ 1280, 1512, 1920, chỉ giao diện tối (CLAUDE.md mục 3; cỡ 375 không áp dụng cho ứng dụng Mac). Không tra được Dribbble (mạng của máy đám mây chặn); đối chiếu sản phẩm thật: dòng lệnh grandMA2, bảng gán MIDI của Ableton, Bitfocus Companion, QLab.

| Vòng | Lỗi | Sửa |
| --- | --- | --- |
| 1 | Cột trạng thái bảng Thiết bị ngoài cắt chữ ở 1280 | Đổi độ rộng cột 26% / 32%, rút lời ("Gửi được", "Đã vào · tên", "Chưa vào được") |
| 1 | Nhãn thước cần gạt xuống dòng | Cột 200 px, nhãn không xuống dòng, "Cần 22% · kéo qua 80%" |
| 2 | Dòng "Cần mới" đang nghe: ô chọn đích tràn khỏi dòng | Ô chọn nhỏ nằm cùng dòng "Đích:", dòng cao tự giãn |
| 3 | Không còn tràn ngang, không lỗi console ở 3 cỡ, 9 trạng thái | |

Tương phản đo trên `--bg-panel`: chữ chính 15,6:1; chữ phụ 7,7:1; chữ cấp ba 5,7:1; màu nhấn 7,0:1; xanh "đang chạy" 9,7:1. Trạng thái luôn kèm chữ (đèn tròn + lời), không chỉ dựa vào màu.

Điểm nhấn: (1) dòng xem trước "Hệ thống sẽ gửi" giống dòng lệnh MA2, bạn thấy đúng chữ sẽ gửi trước khi lưu; (2) thước cần gạt có hai vạch (mức đang có và vị trí cần) để thấy ngay vì sao cần chưa "bắt".

Kết luận: Đạt có điều kiện (UI-11 chưa có bảng Dribbble do mạng chặn; chờ Phuoc duyệt).
