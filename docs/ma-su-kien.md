# Mã sự kiện

Tệp này sinh từ `Packages/TrinhChieuCore/Sources/CoreModel/Diagnostics/EventCatalog.swift` bằng `scripts/ma-su-kien.sh --sync`; đừng sửa tay. CI đỏ khi tệp lệch bảng mã (test `EventJournalTests`).

Mỗi sự kiện của Sổ sự kiện (TR.9, `plans/do-ben/TR.9-chan-doan-nhat-ky-thiet-bi-chap-chon.md` mục 3) mang một mã `<module>-<số>`. Tiền tố là mã module ở `docs/ban-do-ma.md` mục 3: tra mã ở đây để biết chuyện gì xảy ra và nên làm gì, rồi tra module ở bản đồ mã để biết mở tệp nào.

## `app`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `app-010` | cảnh báo | Mất mạng | Kiểm Wi-Fi hay dây mạng; remote web, phiên dịch tạm dừng. |
| `app-011` | tin | Mạng đã có lại |  |
| `app-012` | cảnh báo | Mạng chập chờn | Dùng dây mạng thay Wi-Fi nếu được. |

## `lib`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `lib-001` | lỗi | Ổ thư viện chưa gắn hoặc đã rút | Gắn lại ổ ngoài hay NAS; Hệ thống tự đọc lại khi ổ có lại. |
| `lib-002` | tin | Ổ thư viện đã có lại |  |
| `lib-003` | lỗi | Ổ thư viện chập chờn | Kiểm dây và nguồn của ổ, hay mạng tới NAS; nên chép thư viện vào ổ trong máy trước buổi. |
| `lib-010` | cảnh báo | Bỏ qua tệp hỏng khi đọc thư viện | Mở Thư viện › Xử lý xung đột hay khôi phục từ bản sao lưu. |

## `media`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `media-001` | cảnh báo | Một tệp media không đọc được | Chạy Kiểm tra trước buổi nhóm để biết tệp nào; nhập lại tệp. |
| `media-002` | cảnh báo | Clip không phát vì thiết bị âm thanh đang vắng | Cắm lại bàn trộn hay chọn thiết bị âm thanh khác. |

## `audio`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `audio-001` | lỗi | Thiết bị âm thanh đã chọn đang vắng | Kiểm dây USB của bàn trộn và cổng bộ chia; cắm lại là chạy tiếp. |
| `audio-002` | tin | Thiết bị âm thanh đã có lại |  |
| `audio-003` | lỗi | Thiết bị âm thanh chập chờn | Cắm thẳng vào máy, không qua bộ chia; tiếng đang tạm im cho tới khi đứng yên. |
| `audio-010` | lỗi | Không mở được thiết bị âm thanh | Mở Cài đặt › Âm thanh chọn lại thiết bị; vẫn lỗi thì rút cắm lại. |
| `audio-020` | cảnh báo | Nguồn tiếng vào đang vắng | Kiểm dây của nguồn tiếng phiên dịch, tiếng gửi Zoom. |
| `audio-021` | tin | Nguồn tiếng vào đã có lại |  |
| `audio-022` | lỗi | Nguồn tiếng vào chập chờn | Thay dây hay cắm thẳng vào máy; Hệ thống chờ nguồn đứng yên mới nối lại. |

## `render`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `render-001` | cảnh báo | Một đầu ra rớt khung hình | Tắt bớt nguồn vào, hiệu ứng không cần; lặp lại thì gửi gói chẩn đoán. |
| `render-002` | lỗi | Một đầu ra đứng khung | Đầu ra giữ khung cuối; bấm lại trang, lặp lại thì gửi gói chẩn đoán. |
| `render-003` | cảnh báo | Ghi hình, gửi Zoom hay Hình chia sẻ đang bỏ khung: bên nhận chậm | Đầu ra màn không ảnh hưởng. Kiểm ổ ghi còn trống và tải máy; lặp lại thì gửi gói chẩn đoán. |
| `render-004` | tin | Ghi hình, gửi Zoom hay Hình chia sẻ giao khung lại |  |

## `output`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `output-001` | lỗi | Màn của một đầu ra bị rút hoặc rớt | Kiểm dây HDMI, bộ chia và nguồn của màn; cắm lại là Hệ thống tự gắn đúng vai. |
| `output-002` | tin | Màn đã có lại, đã gắn lại đúng vai |  |
| `output-003` | lỗi | Màn chập chờn: rớt rồi có lại nhiều lần | Thay dây hay cổng bộ chia; Hệ thống đang chờ màn đứng yên mới gắn lại. |

## `input`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `input-001` | cảnh báo | Mất camera | Kiểm dây, nguồn camera; app khác có đang dùng camera không. |
| `input-002` | tin | Camera đã có lại |  |
| `input-003` | lỗi | Camera chập chờn | Thay dây hay bộ chuyển; nguồn giữ hình cuối cho tới khi đứng yên. |

## `zoom`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `zoom-001` | cảnh báo | Cầu nối Zoom dừng, đã chạy lại |  |
| `zoom-002` | lỗi | Cầu nối Zoom chạy lại nhiều lần | Kiểm mạng; ra khỏi phòng Zoom rồi vào lại. |
| `zoom-003` | lỗi | Cầu nối Zoom dừng, chưa chạy lại được | Hệ thống đang thử chạy lại; quá lâu thì ra khỏi phòng rồi vào lại. |
| `zoom-010` | lỗi | Phòng Zoom không nhận tiếng gửi | Xem micro của Oneway Studio trong Zoom; Cầu nối đang tự gắn lại micro ảo. |

## `diag`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `diag-001` | tin | Người trực đánh dấu lúc này | Sau buổi, xem các sự kiện quanh mốc này. |
| `diag-010` | cảnh báo | Màn điều khiển khựng ngắn | Không cần làm gì nếu chỉ thỉnh thoảng; lặp nhiều thì gửi gói chẩn đoán. |
| `diag-011` | lỗi | Màn điều khiển đứng từ 2 giây | Gửi gói chẩn đoán, kèm giờ xảy ra. |
| `diag-012` | lỗi | Lần chạy trước không thoát sạch | Kiểm lại đầu ra và chương trình, rồi gửi gói chẩn đoán. |
| `diag-020` | cảnh báo | Bộ nhớ đang tăng đều | Sau buổi, thoát và mở lại app; gửi gói chẩn đoán. |
| `diag-021` | lỗi | App dùng gần hết bộ nhớ máy | Đóng app khác không cần; giữa hai mục, thoát và mở lại app. |
| `diag-022` | cảnh báo | Ổ gần đầy | Dọn bớt tệp hay chọn ổ khác cho thư viện, bản ghi hình. |
| `diag-023` | cảnh báo | Máy nóng, macOS đang hạ tốc độ | Cho máy thoáng khí, tắt việc nền không cần. |
| `diag-030` | tin | Gói chẩn đoán đã che dữ liệu nhạy cảm |  |
| `diag-040` | tin | Sổ sự kiện có dòng hỏng, đã bỏ qua |  |
| `diag-041` | cảnh báo | Sổ sự kiện đầy trong lần chạy này, bỏ bớt tin thường | Có thiết bị đang báo liên tục: xem Bảng Tình trạng. |

## `remote`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `remote-001` | cảnh báo | Máy chủ web nội bộ tạm dừng | Remote web và trang phụ đề không vào được; Hệ thống tự mở lại. |
| `remote-002` | tin | Máy chủ web nội bộ đã chạy lại |  |
| `remote-010` | cảnh báo | Mất bàn MIDI | Kiểm dây USB của bàn MIDI. |
| `remote-011` | tin | Bàn MIDI đã có lại |  |
| `remote-012` | cảnh báo | Bàn điều khiển ngoài chập chờn | Thay dây USB hay cắm thẳng vào máy. |

## `audience`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `audience-001` | cảnh báo | Trang hội chúng tạm dừng | Kiểm ổ thư viện và mạng; trang tự chạy lại khi có lại. |

## `light`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `light-001` | cảnh báo | Mất dây USB-DMX | Kiểm dây USB-DMX; cắm lại là đèn chạy tiếp. |
| `light-002` | tin | Dây USB-DMX đã có lại |  |
| `light-003` | lỗi | Dây USB-DMX chập chờn | Thay dây hay cổng USB; đèn giữ cảnh cuối cho tới khi dây đứng yên. |

## `node`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `node-001` | cảnh báo | Mất kết nối máy con | Kiểm mạng nội bộ và máy con. |
| `node-002` | tin | Máy con đã nối lại |  |
| `node-003` | cảnh báo | Kết nối máy con chập chờn | Kiểm dây mạng của máy con và bộ chuyển mạch. |

## `agent`

| Mã | Mức | Chuyện gì | Nên làm gì |
| --- | --- | --- | --- |
| `agent-001` | cảnh báo | Kết nối Claude bị từ chối vì quá số kết nối | Đóng bớt phiên Claude đang nối rồi nối lại. |
