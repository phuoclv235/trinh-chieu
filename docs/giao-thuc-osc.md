# Giao thức OSC của Hệ thống

Hợp đồng công khai cho phần mềm khác trong mạng nội bộ (QLab, Bitfocus Companion, TouchOSC, bàn đèn, bàn trộn Wing) điều khiển Hệ thống bằng OSC 1.0 qua UDP. Mã: `Packages/TrinhChieuCore/Sources/ControlLink/OSCAddressMap.swift`. Kế hoạch: `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.3. Địa chỉ chỉ thêm, không đổi tên.

## 1. Bật và an toàn

- Mặc định **tắt**. Bật ở Cài đặt › Thiết bị (N11.4); cổng mặc định **9300** (UDP), đổi được.
- OSC không có xác thực, không mã hoá: ai trong cùng mạng cũng gửi được. Vì vậy Hệ thống chỉ nhận từ địa chỉ mạng nội bộ (10/8, 172.16/12, 192.168/16, 169.254/16, máy này; IPv6 fe80::/10, fc00::/7), tuỳ chọn danh sách máy được phép, và chỉ chạy hành động an toàn cho remote (như remote web). Nên dùng Wi-Fi riêng của ban kỹ thuật.
- Trần 30 thông điệp mỗi giây cho mỗi máy gửi; vượt thì bỏ.
- Khoá, Đóng băng, Tập dượt áp như bấm tay: đang Khoá thì lệnh bị bỏ như phím.
- Gói tối đa 4 KB; gói lồng (bundle) tối đa 4 tầng, nhãn thời gian bị bỏ qua (chạy ngay). Gói hỏng, cụt, kiểu tham số lạ: bỏ, không báo lỗi về máy gửi.
- Kiểu tham số nhận: `i` (số nguyên 32 bit), `f` (số thực 32 bit), `s` (chuỗi UTF-8), `T`, `F`, `N`.
- Địa chỉ không phân biệt hoa thường.

## 2. Bảng địa chỉ

| Địa chỉ | Tham số | Việc |
| --- | --- | --- |
| `/trinhchieu/next` | | Trang kế |
| `/trinhchieu/previous` | | Trang trước |
| `/trinhchieu/first` | | Trang đầu của nguồn đang xem |
| `/trinhchieu/slide` | `i` số trang, đếm từ 1 | Tới trang đó của nguồn đang lên |
| `/trinhchieu/clear/all` | | Xoá tất cả |
| `/trinhchieu/clear/<lớp>` | lớp: `background`, `slide`, `zoom`, `clip`, `overlay` | Xoá một lớp |
| `/trinhchieu/look` | `i` số Cảnh, đếm từ 1 | Đổi Cảnh đầu ra theo dải nút Cảnh |
| `/trinhchieu/quick` | `i` số ô, đếm từ 1 | Bấm ô của trang Bảng bấm nhanh đang mở (1 đến 9 như `⌃1` đến `⌃9`) |
| `/trinhchieu/quick/page` | `i` số trang, 1 đến 4 | Mở trang của Bảng bấm nhanh (như `⌃⇧1` đến `⌃⇧4`) |
| `/trinhchieu/macro` | `s` tên hoặc mã Thao tác nhanh | Chạy Thao tác nhanh (tên không phân biệt hoa thường, dấu; trùng tên thì lấy mục đầu và cảnh báo) |
| `/trinhchieu/timer/<1 đến 4>/toggle` | | Chạy hoặc dừng đồng hồ ở khe đó |
| `/trinhchieu/message` | `s` lời nhắn (tối đa 200 ký tự); rỗng hoặc không tham số là xoá | Thông báo lên màn hình nhắc |
| `/trinhchieu/freeze` | | Đóng băng hoặc thôi đóng băng |
| `/trinhchieu/audio/pause` | | Tạm dừng hoặc phát tiếp âm thanh |
| `/trinhchieu/record` | | Bắt đầu hoặc dừng ghi hình |

**Nút nhấn, nhả:** TouchOSC và nhiều bàn nút gửi `1` khi nhấn, `0` khi nhả. Tham số đầu là số `0` hoặc `F` thì Hệ thống coi là lần nhả và bỏ qua, nên một lần bấm chỉ chạy một việc. Với `/trinhchieu/slide`, `/look`, `/quick` thì số `0` cũng là lần nhả (số đếm từ 1).

## 3. Địa chỉ ngoài bảng

Thiết bị chỉ gửi được địa chỉ cố định của nó (ví dụ nút tự gán của Wing gửi `/wing/user/1`): gán địa chỉ đó cho một hành động ở tab Phím tắt (cột Nút, N11.4). Địa chỉ trong `/trinhchieu/…` không gán được. Địa chỉ không có trong bảng và chưa gán: bỏ và đếm.

## 4. Ví dụ

```sh
# oscsend của liblo (máy trong cùng mạng)
oscsend 192.168.1.20 9300 /trinhchieu/next
oscsend 192.168.1.20 9300 /trinhchieu/slide i 3
oscsend 192.168.1.20 9300 /trinhchieu/macro s "Bắt đầu buổi nhóm"
oscsend 192.168.1.20 9300 /trinhchieu/message s "Mời Mục sư lên bục"
```

## 5. Sự kiện phát ra

Hệ thống gửi tới thiết bị ngoài kiểu OSC có bật "Nhận sự kiện" (Cài đặt › Thiết bị ngoài, N11.5). Không mang chữ của trang; số đếm từ 1.

| Địa chỉ | Tham số | Khi nào |
| --- | --- | --- |
| `/trinhchieu/event/slide` | `i` trang, `i` số trang (0 nếu không biết), `s` tên mục | Trang đang lên đổi |
| `/trinhchieu/event/item` | `s` tên mục | Mục chương trình hay nguồn đang lên đổi |
| `/trinhchieu/event/clear` | `s` lớp | Một lớp bị xoá |
| `/trinhchieu/event/layer` | `s` lớp | Lớp Nền, Zoom, Clip, Lớp phủ đổi nội dung |
| `/trinhchieu/event/look` | `s` đầu ra (`program`, `broadcast`, `stage`), `s` tên Cảnh | Cảnh đầu ra đổi |
| `/trinhchieu/event/freeze`, `/lock`, `/record` | `i` 1 bật, 0 tắt | Đóng băng, Khoá, ghi hình đổi |
| `/trinhchieu/event/timer` | `i` khe 1 đến 4, `i` 1 chạy, 0 dừng | Đồng hồ chạy hay dừng |
| `/trinhchieu/event/mediaended` | `s` lớp | Media của lớp phát hết |

Cùng các sự kiện này có ở luồng SSE `/api/v1/events` (sự kiện tên `show`, thân JSON phẳng như `{"type":"slide","index":2,"count":5,"item":"Thánh ca 1"}`, đếm từ 0) khi N11.2b xong.
