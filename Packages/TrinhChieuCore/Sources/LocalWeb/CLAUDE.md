# LocalWeb: máy chủ web nội bộ, phần không đụng mạng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (thuần, không đụng mạng; tầng mạng ở ứng dụng ghi bằng mã của trang dùng nó).

## Việc

Phần dùng chung của mọi trang web trong mạng nội bộ (giai đoạn 5, X1): trang phụ đề trên điện thoại (TP.7) và remote web (`plans/giai-doan-5/remote-web-va-phim-gan.md`). Bộ đọc HTTP nạp dần (nhận thân có trần khi trang cho phép), hằng số tầng mạng, chọn địa chỉ cho mã QR, luồng SSE chung có nối lại bằng `Last-Event-ID`, bộ đọc luồng SSE phía khách nạp dần cho máy con (`SSEParser`, giai đoạn 2b TM.1; `NodeSync` dùng), đọc tiêu đề `Range` (`HTTPRange`, TM.3). Target lá, chỉ Foundation. `CaptionWeb` xuất lại module này (`@_exported`).

Độ bền: không ném lỗi; mọi bộ đệm có trần; yêu cầu hỏng trả mã HTTP (400, 413, 431, 505) chứ không làm hỏng máy chủ; người nghe chậm chỉ nhận một `resync`, không làm chậm người khác.

## Kiểu chính

`HTTPRequestParser`, `HTTPRequest`, `ConnectionPolicy`, `JoinInfo`, `SSEFanout`, `SSEMessage`, `SSEParser`, `HTTPRange`, `HTTPRangeResult`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuCore/Tests/LocalWebTests/` (thân yêu cầu, luồng SSE, bộ đọc SSE cắt byte ở mọi vị trí, `Range` mọi dạng kể cả số tràn và đầu vào ngẫu nhiên); bộ đọc HTTP còn được test ở `Packages/TrinhChieuCore/Tests/CaptionWebTests/HTTPRequestParserTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ConnectionPolicy.swift` | `ConnectionPolicy`, `JoinInfo`: hằng số tầng mạng (hết giờ, số kết nối mỗi địa chỉ, dải cổng 8717 đến 8726) và chọn địa chỉ IPv4 nội bộ cho mã QR |
| `HTTPHead.swift` | `HTTPHead`: Dòng trạng thái và tiêu đề của một trả lời HTTP/1.1 (giai đoạn 5, X3), dùng chung cho tầng mạng của mọi trang. |
| `HTTPRange.swift` | `HTTPRangeResult`, `HTTPRange`: đọc tiêu đề `Range` một dải (`bytes=a-b`, `a-`, `-n`; chữ hoa, dấu cách, số tràn không sập; nhiều dải hay dạng lạ là cả tệp), dựng `Content-Range` (TM.3: máy con nối tiếp tệp media) |
| `HTTPRequestParser.swift` | `HTTPRequest`, `HTTPRequestParser`: bộ đọc yêu cầu HTTP/1.1 nạp dần, có trần phần đầu; nhận thân theo `Content-Length` khi `maxBody` lớn hơn 0 (quá trần 413, `Transfer-Encoding` 400) |
| `LocalAddresses.swift` | `LocalAddresses`: Địa chỉ của chính máy (giai đoạn 5, X3): để kiểm tiêu đề `Host` (chống DNS rebinding) và chọn địa chỉ cho mã QR. |
| `LocalWebReply.swift` | `LocalWebReply`: Trả lời của một trang gắn vào máy chủ web nội bộ ngoài remote (TP.7 PR 2: trang phụ đề trên điện thoại). |
| `SSEFanout.swift` | `SSEMessage`, `SSEFanout`: luồng SSE tới nhiều người nghe: số thứ tự, nối lại bằng `Last-Event-ID`, người nghe chậm nhận một `resync`, sự kiện cuối (`revoked`), dòng giữ kết nối |
| `SSEParser.swift` | `SSEParser`: bộ đọc luồng `text/event-stream` phía khách, nạp dần (TM.1): máy con đọc `/node/events`; LF, CRLF, CR, chú thích, nhiều dòng `data`, cắt byte bất kỳ đâu cho cùng kết quả, sự kiện quá trần bị bỏ và đếm |

<!-- /ban-do:tep -->
