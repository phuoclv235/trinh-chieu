# Mảng Điều khiển đèn (TL)

**Lập kế hoạch:** Fable 5.2 · **Code:** Opus 5.5 · **Ngày:** 2026-12-11 · **Trạng thái:** Phuoc đã trả lời mục 12 (2026-12-11): làm **bản gọn ở mục 0**, xếp sau Zoom, phiên dịch, bố cục LED. Chờ Phuoc chọn đường xuất USB.

Lời Phuoc (2026-12-11): "Tôi muốn build phần mềm control lighting trên MAC thay thế cho grandMA2 đang dùng trên PC, có khả thi không vì không biết có driver tương thích không". Rồi: "Tôi muốn module đủ mạnh để custom scene và riêng lẻ đèn, tích hợp với phần mềm này luôn." Rồi gửi bàn đang dùng: MA2 Command Wing của Mitek & HBK (trang bán của Hoàng Bảo Khoa).

Kế hoạch này **đảo một quyết định cũ**: `docs/doi-chieu-tinh-nang.md` từng ghi đèn DMX là "cố ý bỏ, chỉ gửi lệnh đổi cảnh đèn (ĐC14)". Từ hôm nay điều khiển đèn là một mảng của Hệ thống.

## 0. Bản gọn theo trả lời của Phuoc (2026-12-11, thay phạm vi các mục dưới)

Lời Phuoc: "Có 6 đèn rgb và 12 đèn 2 màu. Có bộ chia tín hiệu dmx ra 6 dây đèn. Không muốn mua bộ chuyển. Đèn ko chỉnh gì nhiều nên gom lại tự động theo scene cũng đc. Xếp sau".

Hệ quả:

- **Quy mô:** 18 đèn, dưới 100 kênh, **một Đường DMX** đi vào bộ chia sẵn có. Không cần nhiều đường, không cần đường mạng.
- **Đường xuất:** không mua bộ chuyển mạng. Mac không có cổng DMX nên vẫn cần một thiết bị đổi tín hiệu, hoặc giữ PC. Ba cách đã đưa Phuoc chọn trên thẻ: (1) dây USB-DMX có chip (ENTTEC DMX USB Pro hoặc tương thích, 1 đến 1,5 triệu): **khuyến nghị**, cắm thẳng vào đầu vào của bộ chia; (2) dây USB-DMX rẻ không chip (Open DMX, 0,3 đến 0,5 triệu): Hệ thống tự giữ nhịp tín hiệu trên luồng riêng, app thoát đột ngột thì đèn có thể tắt hoặc nháy; (3) không mua gì: Hệ thống ra lệnh cho grandMA2 trên PC (TL.13), PC và bàn phải luôn bật. **Đang làm theo (1)**, chờ Phuoc chọn. Art-Net, sACN vẫn giữ trong lõi (rẻ, đã đặc tả) để về sau đổi sang mạng không phải viết lại, nhưng không thử tay.
- **Cách dùng:** đèn gom theo Cảnh đèn và tự đổi theo trang, mục chương trình. Không cần Bàn chỉnh đèn đầy đủ, đầu quay, hiệu ứng, bàn gạt MIDI, nhập Open Fixture Library hay GDTF.
- **Thứ tự:** xếp sau các việc Zoom, phiên dịch, bố cục LED.

**Phạm vi gọn ("TL gọn"):**

| Mã | Việc | Chạy | Công |
| --- | --- | --- | --- |
| TL.0 | Bản thử đường xuất, như đặc tả, thêm ENTTEC Open DMX nếu Phuoc chọn (2) | Linux, thử tay Mac | 1,5 |
| TL.1 | Lõi mô hình như đặc tả, bỏ `ProfileBuilder` đoán tên kênh và đèn nhiều đầu chưa cần (giữ trường `head` trong định dạng) | Linux | 2 |
| TL.2 | Máy đèn như đặc tả (một đường DMX là đủ nhưng không cấm nhiều đường) | Linux | 3,5 |
| [TL.3](TL.3-loi-canh-den-theo-nhom.md) | Lõi Cảnh đèn: mỗi cảnh đặt **độ sáng và màu cho từng Nhóm đèn** (sửa riêng một đèn khi cần), thời gian mờ; chạy, nhả, Tắt đèn, cần tổng; sổ trạng thái đèn. Bỏ Chuỗi đèn, Mẫu đèn | Linux | 2,5 |
| TL.4m | Mẫu giao diện gọn: Cài đặt › Đèn (dây USB, Giàn đèn dạng bảng, hai nhóm "RGB" và "Hai màu"), trình soạn Cảnh đèn (một hàng mỗi nhóm: thanh độ sáng, chọn màu), ô Đèn ở Trực tiếp. Phuoc duyệt | Linux | 1,5 |
| TL.5 | Nối vào ứng dụng: dây USB, tự nhận lại khi cắm, quyền, Giàn đèn và Cảnh đèn trong Cài đặt | Mac | 3 |
| [TL.8](TL.8-gan-canh-den-vao-trang-va-muc.md) | Tích hợp: Cảnh đèn khi vào mục, hành động theo trang, Thao tác nhanh, ô Đèn ở Trực tiếp, Kiểm tra trước buổi nhóm | lõi Linux 1,5, Mac 2 | 3,5 |

**Tổng khoảng 17,5 ngày công** (trước đây 32 tới mốc dùng được). TL.6, TL.7, TL.9 đến TL.11, TL.14 đến TL.16 hoãn vô thời hạn; mở lại khi Phuoc thêm đèn hoặc muốn chỉnh sâu. TL.12 (tiến trình Giữ đèn) chỉ mở nếu Phuoc chọn dây rẻ (2). Kiến trúc mục 4 và quy tắc an toàn mục 7 giữ nguyên.

**Nhãn bàn (Phuoc gửi ảnh 2026-12-16):** "Made in China", "Model: MA2 CommandWing", số sê-ri MTMW2510008Y (tiền tố MT khớp hãng Mitek & HBK), có tem chống giả. Xác nhận đây là bàn sản xuất ở Trung Quốc, không phải MA Lighting chính hãng. Bàn bản sao loại này thường được grandMA2 onPC nhận như bàn thật, nghĩa là nó bắt chước đúng giao thức USB riêng của MA. Vì vậy nhãn chưa đổi kết luận ở mục 1: Mac chưa dùng được bàn. Muốn biết chắc phải xem bàn hiện ra thế nào khi cắm vào Mac (Thông tin hệ thống › USB: tên, Vendor ID, Product ID). Nếu là chip USB phổ thông (FTDI, HID) thì mở bước dò TL.17 (3 đến 5 ngày công, cần Phuoc ghi dữ liệu USB trên PC) để dùng bàn làm cần gạt và cổng DMX cho Hệ thống; nếu bàn nhận mình là thiết bị của MA thì bỏ đường này.

**Kết quả phép thử USB (Phuoc gửi ảnh 2026-12-16):** bàn hiện trên Mac là "onPC Wing", Manufacturer "MA Lighting Technology GmbH", Vendor ID 0x03eb (vi điều khiển Atmel), Product ID 0x160b. Bàn tự nhận là thiết bị của MA, không phải chip USB phổ thông (FTDI, HID): bản sao chép nguyên định danh và giao thức riêng của MA để grandMA2 nhận. **Kết luận: bỏ đường dò bàn (không mở TL.17).** Đường xuất cho Mac là dây USB-DMX có chip (mục 0); bàn và PC giữ làm dự phòng.

Câu hỏi còn lại (không chặn đợt 1): "đèn 2 màu" là loại hai kênh trắng ấm / trắng lạnh, hay màu khác? Cho biết tên model hoặc chế độ kênh của hai loại đèn (xem trên grandMA2, phần Patch) để TL.1 dựng sẵn đúng loại.

## 1. Trả lời ngắn

- **Khả thi, và không cần driver riêng.** Đèn sân khấu nhận tín hiệu DMX512. Máy Mac đưa DMX ra bằng hai đường đều không cần cài driver: qua mạng (Art-Net hoặc sACN, chỉ là gói UDP) tới một bộ chuyển Art-Net sang DMX, hoặc qua USB bằng ENTTEC DMX USB Pro (macOS có sẵn driver cổng nối tiếp FTDI, ENTTEC xác nhận không cần cài thêm).
- **Bàn MA2 Command Wing đang dùng không mang sang Mac được.** Bàn nối máy tính bằng giao thức USB riêng của MA, chỉ phần mềm grandMA2 onPC trên Windows nói chuyện được. Bốn cổng DMX và các cần gạt của bàn vì vậy không dùng được từ Hệ thống. Cần một thiết bị xuất mới (mục 3.1), giá khoảng 2 đến 5 triệu đồng. Đèn, dây DMX, bộ chia tín hiệu giữ nguyên.
- **Bàn MA2 và máy PC vẫn giữ được làm dự phòng** trong lúc chuyển: rút dây DMX khỏi bộ chuyển mới, cắm lại vào bàn là về cách cũ.
- **Quy mô thật:** một module "đủ mạnh để tự soạn cảnh và chỉnh riêng từng đèn" là khoảng 32 ngày công tới mốc dùng được trong buổi nhóm (hết đợt 2), khoảng 44 ngày công cho đủ hiệu ứng, nhập loại đèn và bàn gạt MIDI (hết đợt 3). Con số 2 đến 4 tuần nêu ở project chat là thấp; với hai chuỗi song song, lịch thực tế là 3 tuần tới mốc dùng được và 5 tuần cho đủ.

## 2. Hiện trạng

| Thứ | Đang có | Hệ quả |
| --- | --- | --- |
| Bàn điều khiển | MA2 Command Wing của Mitek & HBK (không phải hàng của MA Lighting), nối PC chạy grandMA2 onPC. Trang bán ghi 4 cổng DMX512, có MIDI và Ethernet | Không dùng được với Mac. Chưa biết đang dùng mấy trong 4 cổng DMX (mỗi cổng là một đường DMX 512 kênh): quyết định mua bộ chuyển mấy cổng |
| Đèn | Chưa biết số lượng, loại, chế độ kênh | Câu hỏi 1 và 2 ở mục 12. Không chặn đợt 1 |
| Show file grandMA2 | Có (đang dùng) | Không đọc được trực tiếp: định dạng đóng. Patch (đèn nào, địa chỉ nào) nhập lại bằng tay hoặc từ tệp XML do MA2 xuất nếu Phuoc gửi (TL.10); cảnh phải soạn lại |
| Hệ thống | Có sẵn: Hành động theo trang (`SlideAction`), Thao tác nhanh, Bảng bấm nhanh, "Cảnh khi vào mục" (`lookID`), Sổ trạng thái, Kiểm tra trước buổi nhóm, `DeviceWatcher`, `WarningCenter`, mẫu `AudioSink` | Đèn nối vào các điểm này, không dựng cơ chế song song (mục 6) |
| Máy chiếu | MacBook Pro M1 Pro hiện nay, Mac mini M4 về sau; cả hai có cổng mạng hoặc dùng được bộ chuyển USB sang Ethernet | Đủ cho Art-Net, sACN |

## 3. Các quyết định lớn

### 3.1 Đường đưa DMX ra khỏi máy

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Bộ chuyển Art-Net / sACN sang DMX qua dây mạng (khuyến nghị mua)** | Không driver; dây mạng dài tới 100 m nên máy đặt đâu cũng được; 1, 2, 4, 8 cổng tuỳ nhu cầu; đa số bộ chuyển **tự giữ cảnh cuối khi mất tín hiệu**; rút dây mạng cắm lại là chạy tiếp, không có trạng thái kết nối; về sau máy thứ hai (máy dự phòng) gửi vào cùng bộ chuyển được | Thêm một thiết bị và một dây mạng; phải đặt địa chỉ IP một lần; macOS hỏi quyền "Mạng cục bộ" lần đầu |
| B. ENTTEC DMX USB Pro (hoặc Pro Mk2) qua USB | Gọn, một dây USB; bản Pro tự phát DMX đều từ bộ đệm của nó nên vẫn giữ cảnh cuối khi Hệ thống đứng | Mỗi cái một đường DMX (Mk2 hai đường); dây USB ngắn; rút USB là mất tín hiệu, đèn làm gì tuỳ từng đèn; phần mềm khác đang giữ cổng thì Hệ thống không mở được |
| C. Dùng lại cổng DMX của bàn MA2 | Không mua gì | Phải dò ngược giao thức USB riêng của MA: rủi ro kỹ thuật và pháp lý, hỏng bất cứ lúc nào. **Không làm** |
| D. ENTTEC Open DMX USB và các dây USB-DMX rẻ không có vi điều khiển | Rẻ nhất | Máy tính phải tự giữ nhịp tín hiệu từng mili giây: Hệ thống khựng là đèn nháy. **Không hỗ trợ** |

**Khuyến nghị:** phần mềm hỗ trợ cả A và B ngay từ đầu (chung một lớp trừu tượng, công thêm cho B khoảng nửa ngày). Phuoc mua theo A: bộ chuyển **4 cổng** nếu đang dùng từ 2 cổng DMX của bàn trở lên, 2 cổng nếu chỉ dùng 1 (dư một cổng để mở rộng). Tiêu chí chọn: nhận cả Art-Net lẫn sACN, có thiết lập "giữ cảnh cuối khi mất tín hiệu", cổng DMX cách ly quang. Ví dụ đúng tiêu chí: ENTTEC ODE Mk3, DMXking eDMX4 MAX; bộ chuyển Art-Net phổ thông ở Việt Nam cũng dùng được nếu qua bước thử TL.0.

Trong hai giao thức mạng, **sACN là mặc định** (có mức ưu tiên nên máy dự phòng tiếp quản sạch sẽ, gửi multicast không cần biết IP bộ chuyển), **Art-Net là lựa chọn thứ hai** (bộ chuyển rẻ thường chỉ có Art-Net; có dò thiết bị bằng ArtPoll). Cả hai đều miễn phí bản quyền.

### 3.2 Chỗ đứng trong kiến trúc

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Lõi riêng `Lighting` trong `TrinhChieuCore`, có bộ điều phối, lệnh và trạng thái riêng; `ShowController` chỉ gọi qua một giao thức hẹp `LightingSink` (như `AudioSink`)** | Soạn đèn sinh hàng trăm thay đổi mỗi giây khi xoay núm, không đi qua `ShowController` và Sổ trạng thái của hình; tệp nguy hiểm `ShowCommand.swift`, `ShowState.swift` gần như không đổi (chỉ thêm vài `SlideAction`); lõi đèn thuần Swift, test trọn trên Linux; lỗi của đèn không chạm đường hình | Hai bộ điều phối: cần quy ước rõ ai gọi ai (mục 4.1) |
| B. Nhét hết vào `ShowCommand`, `ShowState` | Một nguồn sự thật duy nhất | `ShowState` phình to và đổi 40 lần mỗi giây khi đang mờ đèn; mọi task khác sửa `ShowCommand` phải xếp hàng sau đèn; lỗi tràn sang đường hình |
| C. Ứng dụng riêng, nói chuyện với Hệ thống qua OSC | Tách bạch tuyệt đối | Trái lời Phuoc "tích hợp với phần mềm này luôn"; hai ứng dụng phải ký, cập nhật, học |

**Chọn A.**

### 3.3 Mô hình soạn và phát

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Cảnh đèn độc lập, cộng Chuỗi đèn có thứ tự; không "tracking"** (mỗi Cảnh đèn ghi đủ giá trị của những đèn nó chứa; đèn không có trong cảnh thì giữ nguyên) | Người trực tình nguyện hiểu ngay: bấm cảnh nào thấy đúng cảnh đó, bấm theo thứ tự nào cũng ra cùng kết quả; khớp cách Hệ thống đã làm với Cảnh đầu ra | Sửa một màu dùng ở 20 cảnh phải sửa 20 chỗ: giải bằng **Mẫu đèn** (màu, vị trí, chùm có tên; cảnh tham chiếu mẫu, sửa mẫu là mọi cảnh đổi theo) |
| B. Tracking như grandMA2 (cue chỉ ghi thay đổi, giá trị trôi theo chuỗi) | Quen tay người dùng MA; chuỗi dài gọn | Nguồn nhầm lẫn số một của bàn MA: nhảy cóc cue ra kết quả khác; cần thêm khái niệm block, release, assert; gấp đôi công lõi |

**Chọn A.** Vẫn có: thời gian mờ vào theo cảnh, trễ, kênh "nhảy" không mờ (gobo, bánh màu), nhiều cảnh chồng nhau theo mức ưu tiên (mục 4.4).

### 3.4 Thư viện loại đèn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Định dạng riêng (JSON, trong thư viện), kèm trình tạo loại đèn trong ứng dụng, nhập từ Open Fixture Library và GDTF** | Đèn phổ thông ở Việt Nam thường không có trong thư viện nào: trình tạo từ bảng kênh trong sách hướng dẫn là thứ bắt buộc; định dạng riêng thì chủ động, kiểm chặt, có migration | Phải viết hai bộ nhập |
| B. Dùng thẳng GDTF làm định dạng gốc | Chuẩn mở (DIN SPEC 15800), hãng lớn phát hành tệp chính thức | Rất rộng (hình học 3D, bánh xe, vật lý), 90% không dùng tới; đèn rẻ không có tệp |
| C. Đóng gói cả Open Fixture Library vào ứng dụng | Có ngay vài nghìn loại | Tăng dung lượng, dữ liệu cũ dần; phần lớn không bao giờ dùng |

**Chọn A.** Đóng sẵn khoảng 20 loại chung (dimmer 1 kênh, RGB, RGBW, RGBA, RGBWA+UV, có và không có kênh độ sáng, đầu quay cơ bản 8 và 16 bit). Open Fixture Library giấy phép MIT, định dạng JSON: nhập từng tệp theo yêu cầu, không đóng gói cả kho. GDTF là tệp nén chứa `description.xml`: đọc bằng ZIPFoundation (đã duyệt) và bộ đọc XML của Foundation. **Không thêm thư viện ngoài nào.**

### 3.5 Giữ đèn khi Hệ thống lỗi

Yêu cầu: Hệ thống đứng hay thoát đột ngột thì hội trường không được tối.

| Lớp bảo vệ | Che được | Công |
| --- | --- | --- |
| **1. Vòng gửi DMX chạy trên luồng riêng, không dính luồng chính** | Giao diện đứng (như lần đứng 39,6 giây ngày 11/12): đèn vẫn giữ cảnh, đang mờ thì mờ tiếp cho xong | Nằm trong TL.2 |
| **2. Bộ chuyển đặt "giữ cảnh cuối khi mất tín hiệu"; Kiểm tra trước buổi nhóm nhắc việc này** | Hệ thống thoát đột ngột, máy treo, rút dây mạng | Nằm trong TL.5, TL.8 |
| **3. Sổ trạng thái đèn: mở lại là gửi ngay đúng cảnh cuối, không nháy về 0** | Khoảng trống giữa lúc thoát và lúc mở lại | Nằm trong TL.3 |
| 4. Tiến trình phụ "Giữ đèn" rất nhỏ, là thứ thật sự gửi DMX; Hệ thống chết thì nó gửi tiếp khung cuối | Bộ chuyển không có thiết lập giữ cảnh; đèn tự tắt khi mất tín hiệu | TL.12, 3 ngày |

**Khuyến nghị:** lớp 1, 2, 3 ngay từ đầu; lớp 4 làm ở đợt 3, và chỉ cần nếu bước thử TL.0 cho thấy bộ chuyển Phuoc mua không giữ cảnh cuối. Thiết kế đường gửi (mục 4.5) để lớp 4 lắp vào mà không sửa lõi.

### 3.6 Cần gạt và nút cứng

Bàn MA2 không dùng được nên điều khiển chính là chuột, bàn phím và màn hình. Người quen cần gạt vật lý dùng **bàn MIDI phổ thông** (Akai APC mini mk2, Korg nanoKONTROL2, Behringer X-Touch Compact: 1,5 đến 8 triệu đồng) nối qua CoreMIDI của macOS, không driver. Đây là TL.11, cũng là nền của "MIDI, OSC" ở giai đoạn 5 và ĐC13, ĐC14: làm một lần, dùng cho cả đèn lẫn trình chiếu.

### 3.7 Đường chuyển tiếp (tuỳ chọn)

Trong lúc module chưa đủ, Hệ thống có thể **ra lệnh cho grandMA2 đang chạy trên PC** qua mạng (dòng lệnh Telnet hoặc MIDI Show Control của MA2): bấm trang là MA2 chạy cue tương ứng, đèn vẫn do MA2 điều khiển. Ưu: có "đèn đổi theo trang" trong khoảng 2 ngày công, không mua gì. Khuyết: vẫn cần PC và bàn MA2 bật; phải thử trên máy thật vì tôi chưa kiểm được bản onPC đang dùng có mở Telnet hay không. Đây là TL.13; chỉ làm nếu Phuoc muốn có kết quả sớm trước khi module xong. Mặc định: không làm.

## 4. Kiến trúc

### 4.1 Sơ đồ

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

Quy tắc bắt buộc (thêm vào `docs/kien-truc.md` trong PR của TL.1):

1. Giao diện không gọi thẳng `LightingEngine` hay `DMXTransport`. Mọi thao tác là một `LightingCommand` gửi tới `LightingController.send(_:)`; giao diện chỉ đọc `LightingState`.
2. `ShowController` không biết gì về đèn ngoài giao thức `LightingSink` đặt ở `CoreModel` (bốn việc: chạy Cảnh đèn, chạy bước kế của Chuỗi đèn, nhả một cảnh, đặt cần tổng). Không có `LightingSink` thì các hành động đèn là việc rỗng.
3. `Lighting` và `LightingIO` không import AppKit, SwiftUI, Metal, AVFoundation, Network. Chúng build và test được trên Linux. `Lighting` không phụ thuộc `CoreModel` (hai bên chỉ trao nhau `UUID` và số).
4. `LightingEngine` không đọc đĩa, không chờ khoá, không cấp phát bộ nhớ trong vòng 40 Hz; mỗi nhịp dưới 1 ms cho 4 đường DMX.
5. Lệnh và trạng thái `Codable`, `Sendable`, tên ổn định (dùng cho MIDI, OSC, remote về sau).

### 4.2 Module mới

| Đường dẫn | Target | Chạy trên | Nội dung |
| --- | --- | --- | --- |
| `Packages/TrinhChieuCore` | `Lighting` | Linux, Mac | Mô hình (loại đèn, Giàn đèn, nhóm, Cảnh đèn, Mẫu đèn, Chuỗi đèn, hiệu ứng), kiểm tra Giàn đèn, `LightingController`, `LightingEngine` (trộn, mờ, cần tổng), không gian màu (RGB sang RGBW, RGBA, CMY), mã hoá tệp |
| | `LightingIO` | Linux, Mac | Mã hoá gói Art-Net 4 (ArtDmx, ArtPoll, ArtPollReply), sACN E1.31, khung ENTTEC Pro; đường gửi UDP và cổng nối tiếp bằng POSIX; bộ nhận để test vòng lặp |
| | `LightingImport` | Linux, Mac | Nhập loại đèn từ Open Fixture Library và GDTF (TL.10) |
| | `DMXProbe` (công cụ `dmx-probe`) | Linux, Mac | Thử tay đường xuất từ dòng lệnh (TL.0) |
| `App/TrinhChieu` | `Lighting/` | Mac | Chế độ Đèn, ô Đèn ở màn Trực tiếp, Cài đặt › Đèn, CoreMIDI (TL.11) |

Phụ thuộc: `Lighting ← LightingIO`, `Lighting ← LightingImport`, `Lighting, LightingIO ← DMXProbe`, mọi target `← App`. `CoreModel` và `Lighting` không dùng nhau.

### 4.3 Mô hình dữ liệu (tóm tắt; đầy đủ ở TL.1)

- **Loại đèn** (`FixtureProfile`): hãng, tên, một hay nhiều **chế độ kênh** (`FixtureMode`). Mỗi chế độ là danh sách kênh; mỗi kênh có thuộc tính (`LightAttribute`: độ sáng, đỏ, lục, lam, trắng, hổ phách, UV, pan, tilt, zoom, gobo, bánh màu, chớp, tốc độ, điều khiển…), kênh mịn 16 bit nếu có, giá trị mặc định, giá trị khi "làm nổi", cờ nhảy (không mờ), và các khoảng có tên ("Mở", "Chớp chậm đến nhanh"). Có **đầu** (`heads`) cho đèn nhiều điểm (thanh LED 8 đoạn): đặt trong mô hình từ đầu vì thêm sau rất đắt.
- **Giàn đèn** (`LightRig`, một tệp): danh sách **Đèn** (`Fixture`: mã, tên, số thứ tự người dùng, loại và chế độ, đường DMX, địa chỉ, đảo pan, đảo tilt, vị trí trên Sơ đồ sân khấu, cờ "không tắt theo Tắt đèn" cho đèn hội trường), **Nhóm đèn** (`FixtureGroup`, có thứ tự để hiệu ứng chạy theo), và bảng đường xuất (đường DMX nào ra bộ chuyển nào).
- **Mẫu đèn** (`LightPreset`): bộ giá trị có tên của một họ thuộc tính (Màu, Vị trí, Chùm) cho một tập đèn.
- **Cảnh đèn** (`LightScene`): với từng đèn, từng thuộc tính: giá trị trực tiếp hoặc tham chiếu Mẫu đèn; thời gian mờ vào, trễ; mức ưu tiên; hiệu ứng kèm theo (TL.9).
- **Chuỗi đèn** (`LightCueList`): các **bước** có thứ tự, mỗi bước trỏ tới một Cảnh đèn kèm thời gian riêng; lệnh Kế tiếp, Lùi, Về đầu.
- Giá trị thuộc tính lưu dạng số thực 0 đến 1 (độ phân giải 16 bit), màu lưu dạng trừu tượng (RGB kèm trắng tuỳ chọn) để đổi loại đèn mà cảnh vẫn đúng màu.

Tệp trong thư viện (cộng thêm, không đụng tệp cũ; ghi vào `docs/dinh-dang-tep.md` ở TL.1): `lighting/rig.json`, `lighting/profiles/<uuid>.json`, `lighting/presets.json`, `lighting/scenes/<uuid>.json`, `lighting/cuelists/<uuid>.json`. Giàn đèn gắn với một địa điểm; nhiều Giàn đèn trong một thư viện (chiếu lưu động) để sau, định dạng đã chừa `rigID` trong Cảnh đèn.

### 4.4 Máy đèn: thứ tự trộn

Mỗi nhịp (40 lần mỗi giây, đồng hồ tiêm vào được để test), từ thấp lên cao:

1. Giá trị mặc định của loại đèn (pan, tilt giữa; màn chắn mở; độ sáng 0).
2. Các Cảnh đèn và Chuỗi đèn đang chạy, theo mức ưu tiên rồi theo thời điểm bật (cái sau thắng: LTP). Riêng **độ sáng** giữa các cảnh cùng mức lấy giá trị cao nhất (HTP) để hai cảnh không tắt đèn của nhau. Đang mờ thì nội suy 16 bit; kênh nhảy đổi ngay ở đầu quãng mờ.
3. Hiệu ứng (TL.9): cộng tương đối lên giá trị nền.
4. **Bàn chỉnh đèn** (bộ lập trình): giá trị người soạn đang đặt, luôn thắng mọi cảnh cho tới khi Lưu hoặc Bỏ.
5. Cần của từng cảnh, cần tổng (nhân vào độ sáng), rồi **Tắt đèn** (đưa độ sáng về 0, trừ đèn có cờ "không tắt theo Tắt đèn").
6. Đổi sang byte theo Giàn đèn (đảo pan, tilt; màu trừu tượng sang các kênh thật; độ sáng ảo cho đèn RGB không có kênh độ sáng) và ghi vào khung 512 byte của từng đường DMX.

Mọi đường DMX được gửi trọn khung, đều 40 lần mỗi giây, kể cả khi không đổi: bộ chuyển coi im lặng quá 2,5 giây (sACN) là mất nguồn.

### 4.5 Đường gửi

`DMXTransport` là giao thức một hàm `send(universe:frame:)` cộng trạng thái sức khoẻ. Ba bản: sACN (multicast `239.255.x.y` cổng 5568, hoặc unicast), Art-Net (unicast tới bộ chuyển đã dò, cổng 6454), ENTTEC Pro (khung `0x7E … 0xE7` qua `/dev/cu.usbserial-*`, nhận thiết bị theo số sê-ri). Dùng ổ cắm POSIX thay vì Network.framework để cùng một mã chạy trong test vòng lặp trên Linux. Gửi không bao giờ chặn: ổ cắm không chờ, lỗi thì đếm và báo qua sức khoẻ, nhịp sau gửi lại.

Lớp 4 của mục 3.5 về sau chỉ là một bản `DMXTransport` thứ tư: ghi khung vào vùng nhớ chung, tiến trình phụ đọc và gửi.

macOS 15 chặn gói UDP ra mạng cục bộ cho tới khi người dùng cho phép: thêm `NSLocalNetworkUsageDescription` vào `Info.plist`, và khi gửi lỗi vì chưa có quyền thì `WarningCenter` chỉ đúng chỗ bật trong Cài đặt hệ thống (TL.5).

### 4.6 Lệnh và trạng thái (tóm tắt; đầy đủ ở TL.3)

`LightingCommand`: chọn đèn, nhóm; đặt giá trị thuộc tính cho vùng chọn; làm nổi; bỏ Bàn chỉnh; lưu thành Cảnh đèn, Mẫu đèn, Nhóm đèn; chạy, nhả Cảnh đèn (kèm thời gian mờ); Kế tiếp, Lùi, Về đầu của Chuỗi đèn; đặt cần cảnh, cần tổng; Tắt đèn; Soạn không ra đèn; sửa Giàn đèn. `LightingState`: vùng chọn, nội dung Bàn chỉnh, cảnh và chuỗi đang chạy kèm tiến độ mờ, cần tổng, Tắt đèn, sức khoẻ từng đường xuất. Giá trị đang ra từng đèn (cho Sơ đồ sân khấu) đọc từ máy đèn qua hộp thư, 15 lần mỗi giây, không nằm trong `LightingState`.

## 5. Giao diện

Phong cách Bàn trộn, chỉ giao diện tối, theo `docs/ui-rules.md`. **Mọi màn dưới đây cần mẫu HTML ở `design/lighting.html` được Phuoc duyệt trước khi code (TL.4m).**

- **Chế độ thứ ba "Đèn"** cạnh Trực tiếp và Soạn thảo, ba khu:
  - **Giàn đèn:** bảng đèn (số, tên, loại, chế độ, đường DMX, địa chỉ), lưới 512 ô của từng đường DMX thấy ngay chỗ trống và chỗ trùng, "Thêm đèn" (chọn loại, số lượng, tự xếp địa chỉ), Trình tạo loại đèn.
  - **Bàn chỉnh đèn:** bên trái là **Sơ đồ sân khấu** 2D (mỗi đèn một chấm kéo đặt được, tô đúng màu và độ sáng đang ra; bấm, quét chuột để chọn) và hàng Nhóm đèn; bên phải là thuộc tính của vùng chọn theo thẻ Độ sáng, Màu (bánh màu, thanh trượt, mẫu màu), Vị trí (ô pan/tilt kéo hai chiều), Chùm; dưới cùng là lưới Mẫu đèn và nút Lưu thành Cảnh đèn. Chọn nhiều đèn khác loại vẫn chỉnh chung được màu và độ sáng.
  - **Cảnh và Chuỗi:** lưới Cảnh đèn (bấm là chạy), danh sách Chuỗi đèn với bước, thời gian, nút Kế tiếp lớn.
- **Ô "Đèn" ở màn Trực tiếp** (cột phải, gập được như ô Phiên dịch): cảnh đang chạy, 8 nút cảnh đã tick chọn, cần tổng, nút Tắt đèn, đèn báo đường xuất. Người trực không cần rời màn Trực tiếp trong buổi nhóm.
- **Cài đặt › Đèn:** đường xuất (sACN, Art-Net, USB), cổng mạng, dò bộ chuyển, bảng "Thử kênh" (kéo một kênh bất kỳ lên để dò đèn lạ), hành vi khi thoát.
- **Xem trước không cần phần cứng:** Sơ đồ sân khấu luôn hiện đúng thứ sẽ ra đèn, kể cả khi chưa cắm bộ chuyển (cùng tinh thần "xem trước = LED").

## 6. Tích hợp với trình chiếu

Đây là phần không phần mềm đèn rời nào có, và là lý do đáng làm trong cùng ứng dụng.

| Điểm nối | Cách làm | Task |
| --- | --- | --- |
| Cảnh đèn khi vào mục | ~~`ServicePlanItem.lightSceneID`~~ Đổi ở đặc tả TL.8 (2026-12-17): dòng "Cảnh đèn" ở bảng Hành động của mục, ghi vào `entryActions` (một cơ chế với TD.9), rời mục thì đèn trả lại | TL.8 |
| Hành động theo trang | Thêm `SlideAction.runLightScene(UUID, fade: Double?)`, `.lightCueListGo(UUID)`, `.releaseLightScene(UUID)`: điệp khúc sáng lên, câu lắng xuống | TL.8 |
| Thao tác nhanh, Bảng bấm nhanh, ⌘K | Các hành động trên dùng lại được trong Thao tác nhanh; Cảnh đèn ghim được vào Bảng bấm nhanh; Bảng lệnh tìm được Cảnh đèn theo tên | TL.8 |
| Tập dượt | Lệnh đèn do trang phát ra bị giữ lại như lệnh hình. Soạn đèn có công tắc riêng "Soạn không ra đèn" | TL.3, TL.8 |
| Đóng băng | Không ảnh hưởng đèn (Đóng băng là của hình) | |
| Sổ trạng thái | Trạng thái phát của đèn có sổ riêng `Journal/lighting.json`; mở lại sau khi thoát đột ngột là đúng cảnh | TL.3 |
| Kiểm tra trước buổi nhóm | Điểm cần xem mới: bộ chuyển không trả lời, chưa có quyền Mạng cục bộ, mục trỏ tới Cảnh đèn đã xoá, hai đèn trùng địa chỉ, có nguồn khác đang gửi vào cùng đường DMX | TL.8 |
| Xuất, nhập cấu hình (`.tccfg`) | Thêm nhóm "Đèn": đường xuất, cổng mạng. Giàn đèn và cảnh nằm trong thư viện nên đã đi theo thư viện | TL.5 |

## 7. Quy tắc an toàn và độ bền (bắt buộc cho mọi PR của mảng TL)

Cộng thêm vào `plans/do-ben/README.md` mục 5, không thay điều nào.

1. **F1 (Xoá tất cả) không bao giờ tắt đèn.** Hội trường tối đột ngột là rủi ro an toàn. Tắt đèn là lệnh riêng, phải giữ nút 0,5 giây hoặc kèm `⇧`; bấm lần nữa là đèn về đúng như trước.
2. **Không bao giờ nháy về 0.** Mở ứng dụng, mở lại sau crash, đổi đường xuất, sửa Giàn đèn: khung đầu tiên gửi đi là trạng thái đã biết cuối cùng. Chưa có trạng thái thì không gửi gì cho tới khi người dùng chạy một cảnh.
3. **Thoát bình thường:** mặc định ngừng gửi và để bộ chuyển giữ cảnh cuối; tuỳ chọn "mờ về Cảnh nghỉ" (một Cảnh đèn do bạn chọn) rồi mới thoát.
4. Lỗi của một đường xuất chỉ làm hỏng đường đó: các đường khác, hình, tiếng không đổi; một cảnh báo nhẹ ở màn điều khiển. Rút dây mạng hay USB rồi cắm lại là chạy tiếp trong 2 giây, đúng thiết bị cũ theo địa chỉ hoặc số sê-ri, không phải bấm gì.
5. Vòng 40 Hz không chạy trên luồng chính và không chờ luồng chính. Giao diện đứng thì đèn giữ cảnh, quãng mờ đang chạy vẫn chạy hết.
6. Hành động đèn của trang trỏ tới thứ không còn (cảnh đã xoá) thì bỏ qua, có cảnh báo; các hành động khác vẫn chạy.
7. Lệnh nguy hiểm với đèn (Reset đầu quay, tắt bóng) nằm ở kênh điều khiển: chỉ gửi được qua nút có xác nhận, không lưu vào Cảnh đèn.
8. Hiệu ứng chớp nhanh hơn 3 lần mỗi giây trên diện rộng hiện cảnh báo khi lưu (người nhạy cảm ánh sáng).
9. Phát hiện nguồn khác (PC chạy grandMA2 còn cắm) đang gửi vào cùng đường DMX: cảnh báo, không tự giành.
10. Không `try!`, `fatalError`, ép mở; tệp loại đèn, Giàn đèn, cảnh hỏng hay cụt chỉ làm mất đúng tệp đó; có test với tệp hỏng, cụt, 0 byte, khoá lạ.

Ngân sách: với 4 đường DMX, 100 đèn, 3 cảnh chồng và 2 hiệu ứng: CPU của mảng đèn dưới 1% một nhân, không cấp phát trong vòng gửi, độ lệch nhịp gửi dưới 5 ms ở phân vị 99 khi Zoom đang họp.

## 8. Thuật ngữ đề xuất

Thêm vào `docs/thuat-ngu.md` (tệp nguy hiểm) trong PR của TL.1 sau khi Phuoc duyệt kế hoạch. "Cảnh" đứng riêng vẫn là Cảnh đầu ra; mọi thứ của đèn luôn có chữ "đèn".

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Một thiết bị đèn đã gán địa chỉ | Đèn | `Fixture` | Fixture, thiết bị |
| Mô tả một mẫu đèn của hãng: có những kênh nào | Loại đèn | `FixtureProfile` | Fixture type, thư viện đèn |
| Một cách bố trí kênh của loại đèn (7 kênh, 14 kênh) | Chế độ kênh | `FixtureMode` | Mode, personality |
| Một đường tín hiệu DMX 512 kênh | Đường DMX | `DMXUniverse` | Universe, vũ trụ |
| Toàn bộ đèn của một địa điểm kèm địa chỉ và đường xuất | Giàn đèn | `LightRig` | Patch, sơ đồ đấu nối |
| Tập đèn có tên và thứ tự | Nhóm đèn | `FixtureGroup` | Group |
| Thứ chỉnh được của đèn (độ sáng, màu, pan…) | Thuộc tính | `LightAttribute` | Parameter, kênh (kênh là của DMX) |
| Nơi đặt giá trị cho đèn đang chọn trước khi lưu | Bàn chỉnh đèn | `LightProgrammer` | Programmer, bộ lập trình |
| Bộ giá trị có tên của Màu, Vị trí hoặc Chùm, cảnh tham chiếu tới | Mẫu đèn | `LightPreset` | Preset, palette |
| Trạng thái đèn đã lưu, bấm là chạy | Cảnh đèn | `LightScene` | Scene, look, cue |
| Dãy Cảnh đèn có thứ tự, bấm Kế tiếp để đi | Chuỗi đèn | `LightCueList` | Cue list, sequence |
| Một dòng của Chuỗi đèn | Bước | `LightCue` | Cue |
| Chuyển động lặp của thuộc tính (đuổi, sóng, xoay tròn) | Hiệu ứng đèn | `LightEffect` | Effect, chase, FX |
| Mức nhân độ sáng của mọi đèn | Cần tổng | `grandMaster` | Grand master |
| Đưa mọi đèn sân khấu về tối, bấm lại là về như cũ | Tắt đèn | `blackout` | Blackout, B.O. |
| Soạn và lưu mà không đổi đèn thật | Soạn không ra đèn | `isBlind` | Blind |
| Bộ chuyển tín hiệu mạng sang DMX | Bộ chuyển DMX | `DMXNode` | Node, gateway |
| Hình vẽ 2D vị trí đèn, tô màu đang ra | Sơ đồ sân khấu | `StagePlot` | Visualizer, layout (không nhầm Sân khấu của Zoom) |

## 9. Phạm vi so với grandMA2

| Có (hết đợt 3) | Để sau (đợt 4) | Không dự kiến |
| --- | --- | --- |
| Gán địa chỉ nhiều đường DMX; loại đèn tự tạo và nhập; chọn đèn, nhóm; chỉnh từng thuộc tính 8 và 16 bit; Mẫu đèn; Cảnh đèn chồng theo ưu tiên; Chuỗi đèn có thời gian mờ, trễ; hiệu ứng đuổi, sóng, màu, xoay; cần tổng, Tắt đèn, làm nổi; cần gạt MIDI; OSC; đèn đổi theo trang và mục | Phủ hình lên dải LED điểm ảnh; đèn theo màu hình đang chiếu; trợ lý soạn cảnh đèn bằng AI; RDM (đặt địa chỉ đèn từ xa); nhiều Giàn đèn; đồng bộ theo nhịp nhạc | Tracking, dòng lệnh kiểu MA, MA-Net và phiên nhiều bàn, timecode, mô phỏng 3D, hiệu ứng bitmap, đọc show file MA2, dùng bàn MA2 làm phần cứng |

Điều này nghĩa là: thay được grandMA2 cho buổi nhóm, hội thảo, chương trình mục vụ; chưa thay được cho concert lớn do người lập trình đèn chuyên nghiệp chạy theo timecode.

## 10. Các task

Đặc tả chi tiết của TL.0, TL.1, TL.2 đã có trong thư mục này. Các task sau có đặc tả riêng trước khi code (viết khi task trước nó đang chạy, sau khi có câu trả lời ở mục 12).

| Mã | Việc | Chạy | Công | Phụ thuộc |
| --- | --- | --- | --- | --- |
| **Đợt 1: lõi** | | | | |
| [TL.0](TL.0-ban-thu-duong-xuat.md) | Bản thử đường xuất: công cụ `dmx-probe` gửi sACN, Art-Net, ENTTEC Pro; **cổng:** một đèn thật sáng đúng theo lệnh từ Mac, biết bộ chuyển có giữ cảnh cuối không | Linux, thử tay trên Mac | 1,5 | Bộ chuyển DMX (mục 12 câu 3) cho phần thử tay; mã không chờ |
| [TL.1](TL.1-loi-mo-hinh-den.md) | Lõi mô hình: loại đèn, Giàn đèn, nhóm, kiểm tra, định dạng tệp, 20 loại chung, thuật ngữ, quy tắc kiến trúc | Linux | 3 | Duyệt kế hoạch này |
| [TL.2](TL.2-may-den-va-ma-hoa.md) | Máy đèn: trộn, mờ, cần tổng, khung DMX; mã hoá ba giao thức; đường gửi; test vòng lặp | Linux | 4 | TL.1 |
| TL.3 | Lõi soạn và phát: Bàn chỉnh đèn, Mẫu đèn, Cảnh đèn, Chuỗi đèn, `LightingController`, sổ trạng thái đèn, bộ thử lệnh ngẫu nhiên | Linux | 4 | TL.2 |
| TL.4m | Mẫu giao diện `design/lighting.html`: chế độ Đèn (ba khu), ô Đèn ở Trực tiếp, Cài đặt › Đèn; 1280, 1512, 1920. **Phuoc duyệt** | Linux | 2,5 | Chạy song song TL.1 đến TL.3 |
| **Đợt 2: dùng được trong buổi nhóm** | | | | |
| TL.5 | Nối vào ứng dụng: `AppEnvironment`, Cài đặt › Đèn, dò bộ chuyển, quyền Mạng cục bộ, cắm lại là chạy tiếp, bảng Thử kênh | Mac | 3 | TL.2, TL.4m duyệt |
| TL.6 | Giao diện Giàn đèn, thư viện loại đèn, Trình tạo loại đèn | Mac | 4 | TL.5 |
| TL.7 | Giao diện Bàn chỉnh đèn, Sơ đồ sân khấu, Mẫu đèn, lưu Cảnh đèn | Mac | 5 | TL.3, TL.6 |
| TL.8 | Phát và tích hợp: khu Cảnh và Chuỗi, ô Đèn ở Trực tiếp, Cảnh đèn khi vào mục, Hành động theo trang, Thao tác nhanh, Bảng bấm nhanh, ⌘K, Kiểm tra trước buổi nhóm. Sửa `SlideAction`, `ServicePlan` (tệp nguy hiểm, cộng thêm) | lõi Linux 2, Mac 3 | 5 | TL.3, TL.7; xếp hàng với các task sửa `CoreModel/Document/*` |
| **Đợt 3: đủ mạnh** | | | | |
| TL.9 | Hiệu ứng đèn: đuổi độ sáng, sóng, cầu vồng, xoay tròn pan/tilt; tốc độ, biên độ, lệch pha theo thứ tự nhóm | lõi 3, Mac 2 | 5 | TL.8 |
| TL.10 | Nhập loại đèn: Open Fixture Library, GDTF; nhập Giàn đèn từ XML của grandMA2 nếu Phuoc gửi tệp mẫu | Linux | 3 | TL.1 |
| TL.11 | Bàn gạt MIDI (CoreMIDI) và OSC vào, ra; bảng gán chung cho đèn và `ShowCommand` (gộp ĐC13, ĐC14 phần lõi) | lõi 2, Mac 2 | 4 | TL.8 |
| TL.12 | Tiến trình phụ "Giữ đèn" (lớp 4 mục 3.5) | Mac | 3 | TL.5; chỉ làm nếu TL.0 cho thấy cần |
| TL.13 | Cầu sang grandMA2 (mục 3.7), tuỳ chọn | Mac + PC | 2 | Phuoc yêu cầu |
| **Đợt 4: độc nhất** | | | | |
| TL.14 | Đèn theo màu hình: lấy màu chủ đạo của đầu ra LED đưa vào một nhóm đèn nhuộm, mượt và có giới hạn | Mac | 3 | TL.9 |
| TL.15 | Phủ hình lên dải LED điểm ảnh | Mac | 5 | TL.9 |
| TL.16 | Trợ lý soạn cảnh đèn: gõ "ấm, dịu, tập trung bục giảng" ra bản nháp Cảnh đèn (Claude Sonnet 5.5, bấm tay, luôn là bản nháp) | Linux + Mac | 4 | TL.8 |

Tổng: đợt 1 là 15 ngày công, đợt 2 là 17, đợt 3 là 12 (không tính TL.12, TL.13). Mốc "dùng được trong buổi nhóm" là hết TL.8.

**Xếp chuỗi:** TL.0 đến TL.3 và TL.10 là chuỗi Linux riêng "Chuỗi Đèn", không đụng tệp nào của các chuỗi khác (target mới). TL.4m chạy song song. Đợt 2 dùng chuỗi Mac: xếp **sau** các việc Mac đang chờ của Zoom và phiên dịch theo thứ tự ưu tiên Phuoc đã chốt (Zoom, AI, bố cục LED), trừ khi Phuoc đổi (mục 12 câu 5). TL.8 sửa `CoreModel/Document/*` nên chạy nối tiếp với TD.4 PR 2, TD.6, TD.7.

**Mỗi PR:** theo `CLAUDE.md` (tệp `.changes/`, cập nhật `plans/CHECKLIST.md`, danh sách thử tay cho phần Mac có ít nhất một bước rút dây), và mục 7 ở trên.

## 11. Rủi ro

| Rủi ro | Mức | Cách giảm |
| --- | --- | --- |
| Bộ chuyển mua về không giữ cảnh cuối, hoặc Art-Net lệch chuẩn | Vừa | TL.0 thử ngay khi có thiết bị; TL.12 là phương án dự phòng |
| Quyền Mạng cục bộ của macOS 15 chặn gói mà không báo rõ | Vừa | Phát hiện bằng mã lỗi gửi, hướng dẫn tại chỗ; chỉ dùng macOS 15.1 trở lên (bản 15.0 có lỗi đã được Apple sửa) |
| Đèn không có trong thư viện nào, sách hướng dẫn sai | Cao | Trình tạo loại đèn và bảng Thử kênh là hạng nhất, không phải phụ |
| Phạm vi phình theo thói quen grandMA2 | Cao | Bảng mục 9 là ranh giới; thêm gì ngoài bảng phải qua Phuoc |
| Thêm tải cho máy đang chạy Zoom và hình 4K | Thấp | Ngân sách mục 7; đo 30 phút ở TL.5 |
| Tôi chưa kiểm được trên máy thật: Telnet của bản onPC đang dùng (TL.13), định dạng XML patch của MA2 (TL.10) | Vừa | Cả hai là việc tuỳ chọn, có bước thử trước khi code |

## 12. Câu hỏi cho Phuoc và giả định đang dùng

Không câu nào chặn đợt 1.

| # | Câu hỏi | Đang giả định | Chặn gì |
| --- | --- | --- | --- |
| 1 | Hội trường có khoảng bao nhiêu đèn, những loại nào (par LED, đầu quay, thanh LED, đèn hội trường qua dimmer)? Gửi ảnh nhãn đèn hoặc tên model là đủ | Dưới 100 đèn, có đầu quay, trong 4 đường DMX | Bộ loại đèn nhập sẵn (TL.6); ưu tiên thuộc tính ở TL.7 |
| 2 | Bàn MA2 đang cắm mấy sợi DMX ra đèn (1, 2, 3 hay 4 cổng)? | 2 cổng | Mua bộ chuyển 2 hay 4 cổng |
| 3 | Đồng ý mua bộ chuyển Art-Net / sACN (mục 3.1 phương án A)? Hay muốn dùng ENTTEC USB | A, 4 cổng | Phần thử tay của TL.0 và mọi task Mac |
| 4 | Người chạy đèn trong buổi nhóm là chính người trực máy chiếu, hay một người riêng? | Cùng một người; vì vậy có ô Đèn ở màn Trực tiếp và đèn đổi theo mục | Bố trí mẫu TL.4m; có cần cửa sổ Đèn tách ra màn thứ hai không |
| 5 | Thứ tự ưu tiên của đợt 2 (cần Mac) so với Zoom, phiên dịch, bố cục LED đang chờ | Xếp sau các việc đó | Lịch |
| 6 | Có cần cần gạt vật lý (bàn MIDI) không | Có, ở đợt 3 | TL.11 |
| 7 | Có muốn đường chuyển tiếp "Hệ thống ra lệnh cho grandMA2" (mục 3.7) để có đèn theo trang sớm không | Không | TL.13 |

Những chỗ tôi tự chọn, đổi được về sau: không tracking; sACN mặc định; 40 khung mỗi giây; F1 không tắt đèn; thoát thì bộ chuyển giữ cảnh cuối; độ sáng trộn kiểu cao nhất thắng, thuộc tính khác kiểu sau thắng; một Giàn đèn mỗi thư viện.

## 13. Nguồn đã tra (2026-12-11)

- ENTTEC, "macOS software not recognizing DMX USB Pro": driver cổng nối tiếp có sẵn của Apple là đủ cho DMX USB Pro và Pro Mk2; nhiều driver FTDI cùng lúc gây xung đột. https://support.enttec.com/dmx/usbdmx-dmx-usb-pro-70304/macos-software-not-recognizing-dmx-usb-pro
- Apple, TN3179 "Understanding local network privacy": áp dụng từ macOS 15 cho mọi API mạng kể cả ổ cắm BSD; gửi UDP unicast, multicast, broadcast đều cần quyền; macOS không cần entitlement multicast; tiến trình phụ do ứng dụng sinh ra dùng chung quyền của ứng dụng. https://developer.apple.com/documentation/technotes/tn3179-understanding-local-network-privacy
- Art-Net (Artistic Licence): UDP cổng 6454, miễn phí bản quyền, gói ArtDmx. https://art-net.org.uk/ và https://en.wikipedia.org/wiki/Art-Net
- Open Fixture Library: giấy phép MIT, định dạng JSON. https://github.com/OpenLightingProject/open-fixture-library
- GDTF (DIN SPEC 15800). https://github.com/mvrdevelopment/spec/blob/main/gdtf-spec.md
- Trang bán bàn đang dùng (Mitek & HBK MA2 Command Wing: 4 cổng DMX512, MIDI, Ethernet). https://hoangbaokhoa.com/ma2-command-wing-b56704.php

Chi tiết từng byte của ArtDmx, sACN E1.31 và khung ENTTEC Pro ở TL.2 lấy theo hiểu biết của tôi về các chuẩn công khai; người code phải đối chiếu lại với tài liệu gốc (Art-Net 4 của Artistic Licence, ANSI E1.31-2018, "DMX USB Pro Widget API" của ENTTEC) và với công cụ nhận độc lập ở TL.0 trước khi coi là đúng.
