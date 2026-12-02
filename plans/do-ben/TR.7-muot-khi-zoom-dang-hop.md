# TR.7 Mượt khi Zoom đang họp

**Model:** Opus 5.5 · **Nguồn:** `plans/do-ben/README.md` mục 1 và 3; số đo TZ.1 ngày 2026-12-01 trên MacBook Pro M1 Pro, đầu ra 4K: Zoom chia sẻ Cửa sổ phát thì màn LED rớt 94 đến 127 khung mỗi phút (ngưỡng dưới 6), WindowServer 54%; tắt Cửa sổ phát vẫn rớt 23 khung mỗi phút khi Zoom đang họp; lời Phuoc 2026-11-27 (máy luôn chạy kèm Zoom và ứng dụng web) và 2026-12-01 ("chạy mượt") · **Phụ thuộc:** TZ.1 PR 2 (đã merge); phần camera ảo cần TZ.2 (chờ chứng chỉ Developer ID); nên có T1.16 trước để tách phần của chính Hệ thống · **Ước lượng:** PR 1 đo và các biện pháp không cần TZ.2: 2 ngày; PR 2 sau TZ.2: 1 ngày; một buổi đo ở hội trường · **Chạy:** Mac; kết luận trên Mac mini M4 · **Chia PR:** hai PR. Không thêm thư viện.

Buổi nhóm lai nào cũng có Zoom đang họp. Số đo hiện tại nói rằng đúng lúc đó màn LED giật thấy bằng mắt (hơn một khung rớt mỗi giây). **Tiêu chí hai mức ở `docs/kien-truc.md` mục 4.1 là tiêu chí đã duyệt, task này không đổi nó**; việc ở đây là tìm cấu hình đạt được nó, và nếu không cấu hình nào đạt thì báo số để Phuoc quyết.

## 1. Giả thuyết và cách kiểm

Rớt khung khi Zoom chia sẻ có thể tới từ bốn chỗ; mỗi chỗ một cách kiểm riêng, đo xong mới chọn biện pháp:

| Giả thuyết | Dấu hiệu sẽ thấy nếu đúng | Cách kiểm |
| --- | --- | --- |
| H1. WindowServer quá tải vì phải ghép và chụp một cửa sổ Metal 1080p, 60 khung mỗi giây cho Zoom | WindowServer cao; rớt khung giảm mạnh khi Cửa sổ phát nhỏ hơn hoặc vẽ thưa hơn | Đo với Cửa sổ phát 1920×1080 và 1280×720, mỗi cỡ ở 60, 30, 15 khung mỗi giây |
| H2. Đường hiển thị chuyển sang 3 chu kỳ khi có ứng dụng chụp màn (đã thấy ở T1.12) | Trễ đường ống tăng một chu kỳ, số khung "rớt" là khung tới trễ chứ không mất | Tách bộ đếm: khung không kịp dựng và khung dựng kịp nhưng hiện trễ |
| H3. Zoom mã hoá video chiếm GPU và bộ mã hoá, tranh với vòng dựng hình | Rớt khung vẫn còn khi Cửa sổ phát tắt (đã đo: 23 khung mỗi phút); thời gian GPU mỗi khung của ta tăng | Đo thời gian GPU mỗi khung lúc Zoom họp có camera, không camera, có và không chia sẻ |
| H4. Chính Hệ thống vẽ thừa (ô xem trước, nhịp giữ ấm, Cửa sổ phát vẽ lại cả cảnh) | Giảm sau T1.16 | Lặp phép đo sau khi T1.16 merge |

## 2. Các biện pháp, ưu và khuyết

| Biện pháp | Ưu | Khuyết |
| --- | --- | --- |
| **B1. Cửa sổ phát chép hình của đầu ra chính** thay vì dựng lại cảnh lần hai (khi hai nơi cùng cảnh và cùng tỉ lệ): một lần thu nhỏ trên GPU | Bỏ hẳn một lần dựng 1080p mỗi khung | Khi Cửa sổ phát có phụ đề hoặc Cảnh đầu ra riêng thì vẫn phải dựng riêng |
| **B2. Nhịp riêng cho Cửa sổ phát:** mặc định 30 khung mỗi giây (Zoom chia sẻ màn thường không gửi hơn thế), tự xuống 15 khi cảnh chỉ có chữ, lên 30 khi có video | Giảm một nửa tới ba phần tư việc của WindowServer cho cửa sổ này | Video trên Zoom kém mượt hơn 60; cần cài đặt cho người muốn 60 |
| **B3. Cỡ 1280×720 làm mặc định cho Cửa sổ phát**, 1920×1080 là tuỳ chọn | Ít điểm ảnh hơn 2,25 lần cho cả ta, WindowServer và Zoom | Chữ nhỏ kém nét hơn trên Zoom: phải nhìn bằng mắt ở máy người dự |
| **B4. Không vẽ Cửa sổ phát khi không ai chụp nó:** cửa sổ bị che hoàn toàn và không có ứng dụng nào đang chia sẻ thì dừng vẽ, giữ khung cuối | Chi phí bằng 0 ngoài giờ chia sẻ | Không có cách chính thức để biết Zoom đang chụp cửa sổ nào; chỉ suy được từ trạng thái che và từ việc Zoom đang chạy. Sai là người trên Zoom thấy hình đứng: **mặc định tắt**, chỉ bật nếu đo cho thấy nhận biết chắc chắn |
| **B5. Camera ảo (TZ.2) làm đường khuyên dùng** thay cho chia sẻ cửa sổ | Khung hình đi thẳng tới Zoom, không qua WindowServer; chọn một lần | Cần chứng chỉ Developer ID và cài tiện ích hệ thống; Zoom nén hình camera mạnh hơn hình chia sẻ nên chữ nhỏ dễ nhoè (dùng "Chia sẻ, Nâng cao, Nội dung từ camera thứ hai" để giảm) |
| B6. Hạ ưu tiên mọi việc nền của Hệ thống khi Zoom đang họp (ảnh thu nhỏ, lập chỉ mục, dịch sẵn) | Rẻ | Lợi ít nếu nghẽn nằm ở GPU hay WindowServer |
| B7. Hướng dẫn cấu hình Zoom (tắt "Tối ưu cho video" khi chỉ có chữ, tắt nền ảo, tắt HD camera nếu không cần) trong bài trợ giúp | Không code, hiệu quả có thể lớn | Phụ thuộc người trực làm đúng |

**Thứ tự đề xuất:** B1, B2, B3 trong PR 1 (không phụ thuộc gì), kèm B6 và B7; B5 trong PR 2 sau TZ.2; B4 chỉ làm nếu ba biện pháp đầu chưa đủ.

## 3. PR 1: đo, rồi B1, B2, B3, B6, B7

- **Công cụ đo** `scripts/do-zoom-tai.sh` và một chế độ ghi của ứng dụng (biến môi trường): mỗi phút ghi cho từng đầu ra số khung không kịp dựng, số khung hiện trễ, thời gian CPU và GPU mỗi khung (p50, p95), CPU của Hệ thống, của `WindowServer`, của `zoom.us`; xuất CSV. Một lần chạy 10 phút cho mỗi cấu hình; ma trận tối thiểu: Zoom không chạy; Zoom họp có camera; cộng chia sẻ Cửa sổ phát ở 6 tổ hợp cỡ và nhịp của H1. Nội dung chiếu: bài hát có video nền, đổi trang mỗi 5 giây (kịch bản tự bấm sẵn có).
- Kết quả vào `docs/ket-qua-do-zoom.md`: bảng, và một đoạn kết luận giả thuyết nào đúng.
- **B1:** đường chép hình trong lõi dựng hình khi cảnh của Cửa sổ phát bằng cảnh của đầu ra chính; khác cảnh thì đường cũ. Test ảnh: hai đường cho hình trùng nhau trong sai số thu nhỏ.
- **B2:** `BroadcastPacing` (thuần, test được trên Linux nếu đặt ở lõi): chọn nhịp theo hoạt động của cảnh (dùng `SceneActivity` của T1.16 nếu đã có) và theo thiết lập; đổi nhịp không làm nháy.
- **B3:** đổi mặc định cỡ hình cho **cài đặt mới**; người đã chọn 1920×1080 giữ nguyên. Dòng mô tả trong Cài đặt, Đầu ra đổi chữ theo mẫu sẵn có; nếu cần thêm lựa chọn nhịp khung hình vào giao diện thì phải có mẫu `design/` được Phuoc duyệt, trước đó chỉ là thiết lập ẩn.
- **B6:** một cờ chung "đang dưới tải họp" (Zoom hoặc phần mềm họp đang chạy và Cửa sổ phát hoặc camera ảo đang được dùng) để các hàng đợi nền tự hạ ưu tiên.
- **B7:** một bài trợ giúp ngắn "Cài Zoom để trình chiếu mượt".
- Mọi biện pháp có công tắc tắt qua thiết lập ẩn để so sánh trước và sau trong cùng một buổi đo.

### Danh sách thử tay trên Mac

1. Zoom họp có camera, chưa chia sẻ: chiếu bài hát có video nền 5 phút, ghi số khung rớt mỗi phút của LED.
2. Chia sẻ Cửa sổ phát với mặc định mới: ghi lại; so với số đo cũ (94 đến 127).
3. Nhìn trên máy người dự: chữ bài hát cỡ thường đọc rõ ở 1280×720; ghi nhận xét.
4. Phát một video qua Cửa sổ phát: chuyển động chấp nhận được ở 30 khung mỗi giây.
5. Bật phụ đề riêng cho Cửa sổ phát: hình đúng (đường dựng riêng), không lẫn phụ đề lên LED.
6. Tắt từng biện pháp bằng thiết lập ẩn: số khung rớt tăng trở lại (chứng minh biện pháp có tác dụng).
7. Dừng chia sẻ rồi chia sẻ lại 5 lần: không sập, không cửa sổ đen.
8. Rút màn LED khi đang chia sẻ rồi cắm lại: Zoom vẫn có hình, LED trở lại trong 2 giây.

## 4. PR 2 (sau TZ.2): camera ảo làm đường khuyên dùng

- Lặp ma trận đo với camera ảo thay cho chia sẻ cửa sổ, ở hai cách dùng: làm webcam chính, và "Nội dung từ camera thứ hai".
- Nếu camera ảo đạt tiêu chí mà chia sẻ cửa sổ không đạt: Cài đặt, Đầu ra ghi camera ảo là cách khuyên dùng, bài trợ giúp đổi theo; Cửa sổ phát vẫn giữ cho trường hợp cần chữ nét.
- Ghi so sánh độ nét chữ giữa hai đường (ảnh chụp ở máy người dự) vào `docs/ket-qua-do-zoom.md`.

## 5. Buổi đo ở hội trường (Mac mini M4, 3 màn, bộ xử lý LED thật)

Lặp ma trận rút gọn (4 cấu hình tốt nhất) chung với T1.11a. **Kết luận của task dựa trên số của máy này**, vì MacBook M1 Pro chỉ là máy phát triển.

## 6. Tiêu chí nghiệm thu

1. `docs/ket-qua-do-zoom.md` có ma trận đo trước và sau trên MacBook, và kết luận cho từng giả thuyết.
2. Có ít nhất một cấu hình được ghi là mặc định mà dưới tải chuẩn (Zoom họp có camera và đang nhận hình của Hệ thống, Chrome mở) đạt tiêu chí hai mức đã duyệt trên MacBook; lặp lại trên Mac mini ở buổi hội trường.
3. Nếu không cấu hình nào đạt: không hạ ngưỡng; báo coordinator bảng số, phần nghẽn còn lại và các hướng (camera ảo bắt buộc, Zoom chạy trên máy khác nhận hình qua NDI ở giai đoạn 3, giảm đầu ra LED xuống 1080p) để Phuoc quyết.
4. Tám bước thử tay đạt. `plans/CHECKLIST.md`; `.changes/tr7-muot-khi-zoom-hop.md` (`minor`).

## 7. Không làm trong task này

Zoom SDK, NDI ra (giai đoạn 3), thiết bị âm thanh ảo, đổi kiến trúc dựng hình, tách tiến trình (TR.3 phương án B), tối ưu cảnh tĩnh (T1.16), hạ tiêu chí.
