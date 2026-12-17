# Điều khiển Hệ thống bằng Stream Deck qua Bitfocus Companion

Bitfocus Companion là phần mềm miễn phí, mã mở, lo mọi đời Stream Deck (và nhiều bàn nút khác). Hệ thống không cần mã riêng cho Stream Deck: Companion gọi API `/api/v1/do` (HTTP, có mã) hoặc gửi OSC tới Hệ thống. Kế hoạch: `plans/giai-doan-5/N11-midi-osc-stream-deck.md` mục 2.4. Bảng 12 nút dựng sẵn: [`docs/companion/trang-nut-12.json`](companion/trang-nut-12.json).

Không có Stream Deck vẫn thử được: Companion có bàn nút giả lập trên trình duyệt (trang Emulator).

## 1. Chọn đường nối

| Đường | Ưu | Khuyết |
| --- | --- | --- |
| **HTTP với mã bộ điều khiển (khuyến nghị)** | Có mã riêng, gỡ được từng cái; Khoá, quyền, chống bấm đúp 150 ms như remote; Hệ thống trả lời nên Companion biết lệnh có chạy | Phải dán mã vào tiêu đề của mỗi nút (làm một lần nhờ nhân bản nút) |
| OSC | Không cần mã, nút gọn | Ai trong mạng cũng gửi được; phải bật OSC ở Cài đặt › Thiết bị; không biết lệnh có chạy |

## 2. Chuẩn bị trên Hệ thống

1. Cài đặt › Từ xa: bật Điều khiển từ xa, ghi địa chỉ (ví dụ `http://192.168.1.20:8717`).
2. Cài đặt › Thiết bị › Bộ điều khiển › **Tạo mã cho bộ điều khiển**, đặt tên "Stream Deck". Bấm **Chép mã**: mã chỉ hiện một lần. Mất mã thì gỡ bộ điều khiển đó và tạo mã mới.
3. (Chỉ khi dùng OSC) Cài đặt › Thiết bị › OSC: bật, giữ cổng 9300, nên điền máy được phép là địa chỉ máy chạy Companion.

Máy chạy Companion và máy chạy Hệ thống phải cùng mạng nội bộ (nên dùng Wi-Fi riêng của ban kỹ thuật). Chạy Companion ngay trên máy trình chiếu cũng được: dùng địa chỉ `127.0.0.1`.

## 3. Thiết lập Companion (đường HTTP)

1. Tải Companion bản 3 trở lên ở bitfocus.io, cài, mở trang quản trị (mặc định `http://127.0.0.1:8000`).
2. Connections › Add connection › **Generic: HTTP Requests**. Base URL: địa chỉ ở bước 2.1, không có `/` cuối.
3. Buttons › chọn một ô › Create button. Chữ trên phím: cột `chu` trong bảng nút.
4. Press actions › thêm **HTTP: POST**:
   - URL: `/api/v1/do`
   - Header input (JSON): `{"Authorization": "Bearer <mã>"}`
   - Body: thân `http` của nút trong bảng, ví dụ `{"action":{"type":"next"}}`
   - Content-Type: `application/json`
5. Làm xong nút đầu, nhân bản (Copy rồi Paste sang ô khác) cho 11 nút còn lại, chỉ sửa chữ và Body.

## 4. Thiết lập Companion (đường OSC)

Connections › Add connection › **Generic: OSC**. Target IP là máy chạy Hệ thống, cổng 9300. Mỗi nút một action **Send message without arguments** (hoặc **Send integer** cho Cảnh, Bấm nhanh) với địa chỉ cột `osc` của bảng. Bảng địa chỉ đầy đủ: `docs/giao-thuc-osc.md`.

## 5. Bảng 12 nút

| Phím | Body HTTP | OSC |
| --- | --- | --- |
| Trang kế | `{"action":{"type":"next"}}` | `/trinhchieu/next` |
| Trang trước | `{"action":{"type":"previous"}}` | `/trinhchieu/previous` |
| Xoá hết | `{"action":{"type":"clearAll"}}` | `/trinhchieu/clear/all` |
| Xoá chữ | `{"action":{"type":"clearLayer","layer":"slide"}}` | `/trinhchieu/clear/slide` |
| Đóng băng | `{"action":{"type":"toggleFreeze"}}` | `/trinhchieu/freeze` |
| Cảnh 1 đến 4 | `{"action":{"type":"look","index":0}}` (đếm từ 0: Cảnh 4 là `3`) | `/trinhchieu/look` số nguyên 1 đến 4 |
| Bấm nhanh 1 đến 3 | `{"action":{"type":"quickSlot","index":0}}` (đếm từ 0) | `/trinhchieu/quick` số nguyên 1 đến 3 |

Thêm nút khác: mọi hành động trong danh sách cho phép của remote đều gọi được (`docs/giao-thuc-remote-web.md`, kiểu `ControlAction`), ví dụ Thao tác nhanh theo tên qua OSC `/trinhchieu/macro` chuỗi "Bắt đầu buổi nhóm".

## 6. Thử

1. Mở Companion › Emulator, bấm "Trang kế": trang trên màn Trực tiếp sang trang.
2. Khoá Hệ thống (Khoá): bấm lại, lệnh bị bỏ như phím.
3. Gỡ bộ điều khiển ở Cài đặt › Thiết bị: Companion nhận `401`, Hệ thống không phản ứng.
4. Thử nhanh không cần Companion:

```sh
curl -X POST http://192.168.1.20:8717/api/v1/do -H "Authorization: Bearer <mã>" -d '{"action":{"type":"next"}}'
```

## 7. Lỗi hay gặp

| Triệu chứng | Nguyên nhân, cách sửa |
| --- | --- |
| `401` | Sai mã hoặc thiếu chữ `Bearer ` trước mã; mã đã bị gỡ |
| `403` | Máy Companion không ở mạng nội bộ, hoặc hành động không nằm trong danh sách cho phép |
| `429` | Hơn 30 lệnh mỗi giây (nút lặp khi giữ): tắt lặp ở nút |
| Bấm hai lần chỉ chạy một | Chống bấm đúp 150 ms, đúng thiết kế |
| OSC không phản ứng | OSC chưa bật, sai cổng, hoặc máy Companion không có trong máy được phép |

Phím tự đổi chữ theo trang đang lên (luồng `/api/v1/events`) cần mô đun Companion riêng hoặc plugin Elgato: để sau, khi có Stream Deck thật.
