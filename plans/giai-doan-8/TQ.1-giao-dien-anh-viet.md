# TQ.1 Giao diện tiếng Anh (song ngữ giao diện Anh Việt)

Phuoc yêu cầu 2026-12-24 09:28 giờ VN: "Làm song ngữ giao diện, Anh Việt". Phuoc chọn **A. Chọn một ngôn ngữ** (thẻ, 14:06 giờ VN) trên mẫu `design/ui-language.html`. Opus 5.5 viết đặc tả này theo lộ trình đã có trong mẫu (việc cơ học, không đổi kiến trúc).

## 1. Phạm vi

Chữ của chính ứng dụng có bản tiếng Việt và tiếng Anh, người dùng chọn một: menu, nút, nhãn, gợi ý (`.help`), Cài đặt, hộp thoại, cảnh báo, thông báo, Bảng lệnh ⌘K, phép kiểm trước buổi nhóm, cửa sổ Hướng dẫn.

Không đổi: lời bài hát (kể cả song ngữ `//`), Kinh Thánh, phụ đề phiên dịch, mọi chữ lên LED, màn nhắc, hình gửi Zoom, tên do người dùng đặt (chương trình, Cảnh, Mẫu), nhật ký (`Logger`), tệp và định dạng tệp. Trang web điều khiển từ xa và trang hội chúng để sau (Cần xác nhận khi Phuoc cần).

## 2. Hành vi

- Cài đặt có mục mới **Chung** đứng đầu thanh bên, dòng **Ngôn ngữ giao diện**: Tiếng Việt / English / Theo máy Mac. Ghi chú: "Áp dụng khi mở lại app. Không đổi lời bài hát, Kinh Thánh hay chữ trên LED."
- Đổi lựa chọn thì hiện nút **Mở lại ngay**. Đang chiếu (có lớp trên Màn LED hoặc đang ghi hình) thì nút tắt, kèm dòng "Đổi xong buổi nhóm, khi không còn chiếu". Mở lại đi qua đường thoát thường (ghi thư viện, nhật ký buổi nhóm).
- **Mặc định Tiếng Việt**, kể cả khi máy Mac để tiếng Anh: lần mở đầu tiên sau bản cập nhật, nếu ứng dụng chưa có lựa chọn riêng thì ghi `vi`. Lý do: app hiện chỉ có tiếng Việt; thêm `en` vào bản đóng gói mà không ghi lựa chọn thì macOS tự chọn tiếng Anh trên máy để tiếng Anh, giao diện đổi đột ngột trước buổi nhóm.
- Chuỗi chưa dịch hiện tiếng Việt (khoá gốc), không bao giờ hiện khoá rỗng hay mã.
- Số, ngày giờ, đơn vị theo ngôn ngữ đã chọn (theo `Locale.current`). Tìm kiếm, sắp xếp không dấu tiếng Việt giữ nguyên.

## 3. Cách làm

### 3.1 Lựa chọn ngôn ngữ

`InterfaceLanguage` (`vi`, `en`, `system`) lưu thẳng ở khoá `AppleLanguages` của miền ứng dụng (`UserDefaults.standard`), không vào `AppSettings` và không đi theo Xuất cấu hình `.tccfg` (mỗi máy một người vận hành). `system` là xoá khoá. Khoá phụ `ui.language.chosen` đánh dấu đã ghi mặc định một lần. Đọc và ghi lúc mở app trong `AppLaunch`, trước khi dựng cửa sổ.

### 3.2 Bảng chuỗi

- Một bảng `App/Resources/Localizable.xcstrings`, ngôn ngữ gốc `vi`, thêm `en`. `project.yml` thêm `en` vào `knownRegions`, `Info.plist` thêm `en` vào `CFBundleLocalizations`.
- Khoá là câu tiếng Việt như đang viết trong mã (Xcode tự rút từ `Text`, `Button`, `Label`, `Toggle`, `.help`…). 616 khoá tiếng Anh có sẵn (kiểu `"%@ (not connected)"`) giữ nguyên, bản `en` của chúng là chính khoá.
- Chữ đang ở kiểu `String` (khoảng 3.500 dòng ở App, ví dụ `SettingsTab.title`) đổi sang `String(localized:)` hoặc `LocalizedStringResource`. Chữ ghép bằng `+` đổi thành một câu có chỗ điền (nhật ký lỗi CI mục CI-33).
- Lệch đặc tả (PR 4c, 2026-12-24): `xcodebuild -exportLocalizations` không rút được câu có chỗ điền vì phần lớn là kiểu `String`. Câu có chỗ điền ở App đổi sang `UIText.s("mẫu %@", "\(x)")` (668 mẫu, 653 khoá mới); `App/project.yml` thêm `developmentLanguage: vi` để lệnh export chạy được.
- Chữ sinh ở lõi Linux (khoảng 3.200 dòng, nhiều ở `CoreModel/Show`, `NodeSync/Standby`, `CoreModel/Zoom`): thêm `CoreModel/Localization/UIText.swift` với `UIText.t(_:)` và `UIText.f(_:_:)` (mẫu `String(format:)`), mặc định trả nguyên câu tiếng Việt; App gắn bộ tra `Bundle.main.localizedString(forKey:value:table:)` lúc mở (cùng kiểu `BilingualLyrics.setHeightMeasure`). Lõi không phụ thuộc Bundle hay xcstrings nên vẫn build, test trên Linux.

### 3.3 Kịch bản và CI

`scripts/ngon-ngu.py` (Python thuần, chạy được trên Linux):

- `--sync`: quét chữ có dấu tiếng Việt trong `App/TrinhChieu` và `Packages/*/Sources` (bỏ test, bỏ dòng nhật ký `Logger`/`.notice(`…, bỏ chú thích), đổi chỗ điền `\(x)` thành `%@`/`%lld` như Xcode, thêm khoá thiếu vào bảng, đánh dấu khoá không còn dùng.
- `--report`: số chuỗi đã dịch, chưa dịch theo thư mục.
- `--check`: CI `core.yml` báo đỏ khi khoá có bản `en` bị rỗng hay sai số chỗ điền (`%@` lệch). Từ PR 4 trở đi bật thêm "chữ tiếng Việt mới thiếu bản Anh"; trước đó chỉ báo con số.

### 3.4 Thuật ngữ và văn phong tiếng Anh

- `docs/thuat-ngu.md` thêm cột "Tên tiếng Anh trên giao diện" (tệp nguy hiểm: một PR riêng, PR 1). Theo cách gọi quen của phần mềm trình chiếu nhà thờ: Presentation, Slide, Group, Arrangement, Service plan, Item, Theme, Look, Output, Stage display, Input, Layer, Overlay, LED wall, Broadcast window.
- Từ Tin Lành: Church, service, Pastor, hymn, sermon, Scripture; không dùng Mass, Priest, homily.
- Nút là động từ đứng đầu, câu ngắn, viết hoa kiểu câu (sentence case) như macOS. Giao diện xưng "Hệ thống" và "bạn" thì bản Anh dùng "you", bỏ chủ ngữ hệ thống.
- Bản dịch do Claude làm theo từng nhóm tệp, kèm bảng thuật ngữ. Người bản ngữ rà bản Anh: Cần xác nhận ai rà.

## 4. Các PR

| PR | Nội dung | Máy |
| --- | --- | --- |
| 1 | Nền: `InterfaceLanguage`, mặc định `vi`, mục Chung + Mở lại ngay, `en` trong bảng và gói, `scripts/ngon-ngu.py` + `--check` vào CI, `UIText` ở lõi, cột tiếng Anh trong thuật ngữ, dịch 616 khoá sẵn có và thanh bên Cài đặt | Linux + Mac |
| 2 | Màn chính: menu, màn Trực tiếp, Bảng lệnh ⌘K, cảnh báo khi chiếu (khoảng 2.500 chuỗi) | Mac |
| 3 | Trình soạn, Thư viện, Cài đặt 16 mục, Zoom, Đèn, Máy con (khoảng 4.000 chuỗi) | Mac |
| 4 | Chữ ở lõi qua `UIText`, phép kiểm trước buổi nhóm, 13 bài Hướng dẫn (`App/Resources/Help/<mã>.en.md`: Xcode chép tài nguyên phẳng nên không dùng thư mục `en/`, trùng tên), bật kiểm "thiếu bản Anh" | Linux + Mac |

Mỗi PR: `scripts/ngon-ngu.py --report` trong mô tả PR, bản đồ mã cập nhật, danh sách thử tay. Đổi chữ ở nhiều tệp dễ đụng thread khác: mỗi PR chia theo thư mục, giữ ngắn, merge sớm.

## 5. Kiểm

- Test lõi: `UIText` mặc định trả nguyên câu, có bộ tra thì dùng bộ tra, `f` điền đúng chỗ; kịch bản: đổi `\(x)` đúng, bắt lệch chỗ điền.
- Test App: lần đầu ghi `vi` khi chưa có lựa chọn, không ghi đè lựa chọn đã có, `system` xoá khoá.
- Thử tay (Mac): đổi English, Mở lại ngay, màn chính tiếng Anh; đang Live thì nút tắt; đổi về Tiếng Việt; máy để tiếng Anh vẫn mở ra tiếng Việt sau cập nhật; LED, lời bài hát không đổi; ô hẹp ở 1280 không cắt chữ tiếng Anh.

## 6. Cần xác nhận

- Ai dùng giao diện tiếng Anh, và có cần làm hết PR 4 ngay không (đang giả định có).
- Ai rà bản tiếng Anh.
- Trang web điều khiển từ xa, trang hội chúng có cần tiếng Anh không.
