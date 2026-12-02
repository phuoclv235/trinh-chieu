# TR.6 Chịu lỗi tệp và thiết bị, cắm lại là chạy tiếp

**Model:** Opus 5.5 · **Nguồn:** `plans/do-ben/README.md` mục 5 quy tắc 0 và 0b; lời Phuoc 2026-12-01: "Ngay cả khi play một file video bị lỗi thì app cũng ko bị treo, lỗi theo", "rớt thiết bị ngoại vi thì gắn vào chạy tiếp liền" · **Phụ thuộc:** TR.1 · **Ước lượng:** PR 1 (bộ tệp hỏng và test) 1 ngày, PR 2 (Mac: rà và sửa) 2 đến 3 ngày · **Chạy:** PR 1 Linux cộng CI macOS, PR 2 Mac · **Chia PR:** hai PR. Không thêm thư viện.

Quy tắc đã có trong `CLAUDE.md` cho mã mới. Task này áp nó cho **mã đang có**: dựng bộ tệp hỏng dùng chung, rà từng đường đọc tệp và từng loại thiết bị, sửa chỗ chưa đạt, và để lại test giữ cho nó không hỏng lại.

## 1. Hiện trạng (rà mã ngày 2026-12-02)

| Thứ | Đang có | Chưa có hoặc chưa kiểm |
| --- | --- | --- |
| Ảnh hỏng, thiếu | `TextureCache` có trạng thái `.failed` và thử lại sau một khoảng; `LayerCompositor` giữ texture cuối | Chưa có test với ảnh cụt, ảnh khổng lồ, tệp đổi đuôi |
| Video hỏng | `VideoPlayerPool` đánh dấu `failed` khi `AVPlayerItem` báo lỗi | Tệp làm `AVPlayer` đứng ở trạng thái "đang nạp" mãi (không báo lỗi) chưa có thời hạn; chưa có test |
| Thiết bị âm thanh | `audioOutputDeviceUniqueID` đặt theo Cài đặt | Rút thiết bị khi đang phát; cắm lại có tự về đúng thiết bị không: chưa kiểm |
| Màn hình | `OutputWindow` theo màn được gắn | Rút, cắm lại, đổi thứ tự cổng, màn ngủ rồi thức: chưa có kịch bản; chưa rõ gắn theo định danh bền hay theo thứ tự |
| Thư viện trên ổ ngoài, NAS | Media liên kết từ NAS là yêu cầu của giai đoạn 2b | Ổ bị tháo khi đang chiếu: đọc tệp có thể chặn rất lâu |
| Nhập tệp (bài hát, Kinh Thánh, PDF, ảnh) | Bộ nhập ném lỗi có kiểu | Test tệp hỏng mới có lẻ tẻ |

## 2. PR 1: bộ tệp hỏng chuẩn và test

- `scripts/tao-tep-hong.sh` cộng một công cụ Swift nhỏ trong target test: từ các tệp mẫu **đã có trong kho** (không thêm tệp media mới ngoài vài tệp mẫu nhỏ tự tạo, dưới 200 KB tổng) sinh ra, có hạt giống, các biến thể: 0 byte; cắt cụt ở 10%, 50%, 99%; đảo 1% byte ngẫu nhiên; phần đầu đúng phần sau rác; đổi đuôi (văn bản mang đuôi `.mp4`, `.png`, `.mp3`); tệp chỉ có phần đầu khai báo kích thước cực lớn (ảnh 60.000 × 60.000, video dài 10^9 giây); tên tệp có ký tự lạ và dài 255 byte; liên kết tượng trưng trỏ vòng. Tệp sinh ra nằm ở thư mục tạm, không commit.
- Hàm dùng chung `CorruptCorpus.variants(of:seed:)` cho mọi target test.
- Test lõi (Linux): mọi bộ nhập và bộ giải mã tài liệu trong `TrinhChieuCore` (`DocumentCoding`, bộ nhập bài hát, `USFMImporter`, gói mang đi ZIP, `LibraryIndex` với tệp cơ sở dữ liệu hỏng) chạy qua toàn bộ biến thể: kết quả phải là lỗi có kiểu hoặc dữ liệu hợp lệ, trong thời hạn 2 giây mỗi tệp, không sập, bộ nhớ không vượt 200 MB.
- Test media (CI macOS): `MediaProbe`, `ImageLoader`, `VideoSource`, `PDFImporter`, bộ phát lớp Âm thanh (khi T1.18 PR 2 đã có) với toàn bộ biến thể: trả lỗi hoặc `failed` trong 5 giây, không sập, không để lại luồng treo (đếm luồng trước và sau).
- Lỗi tìm thấy: sửa trong PR này nếu dưới nửa ngày mỗi lỗi; lớn hơn thì ghi `plans/feedback-queue.md` kèm tệp tái hiện và báo coordinator, test tương ứng ghi vào sổ cách ly theo quy ước (có hạn), không bỏ im lặng.

## 3. PR 2 (Mac): rà và sửa theo từng loại

### 3.1 Tệp

- **Thời hạn mở:** mọi lần mở video, ảnh, nhạc để chiếu có thời hạn 5 giây (đặt được); quá hạn coi là hỏng: lớp giữ khung cuối hoặc trống, `SourceHealth` báo, cảnh báo ở màn điều khiển ghi tên tệp. Không có lời gọi đồng bộ nào tới AVFoundation, ImageIO hay đĩa trên luồng chính và trên vòng dựng hình (rà bằng tìm kiếm mã và bằng TR.4 khi có).
- **Tệp hỏng giữa chừng:** video phát được 10 giây rồi lỗi giải mã: giữ khung cuối, không thử lại vô hạn (tối đa 3 lần, cách nhau 1, 2, 5 giây), các video khác trong `VideoPlayerPool` không bị ảnh hưởng.
- **Ổ chứa thư viện biến mất** (ổ ngoài, NAS): mọi đọc tệp media qua một hàng đợi có thời hạn; nội dung đã nạp vẫn chiếu; trang mới cần tệp chưa nạp thì chữ vẫn lên, nền giữ cái cũ, cảnh báo "Không đọc được ổ …". Ổ có lại: tự đọc tiếp, cảnh báo tự tắt.
- **Đĩa đầy khi lưu:** lưu thất bại báo rõ, bản trên đĩa còn nguyên (ghi nguyên tử đã có ở `LibraryStore`: kiểm lại bằng test), phần đang chiếu không đổi.

### 3.2 Thiết bị (quy tắc 0b)

Mỗi loại: định danh bền, hành vi khi rớt, hành vi khi có lại, thời gian tối đa.

| Thiết bị | Định danh bền | Khi rớt | Khi có lại |
| --- | --- | --- | --- |
| Màn đầu ra (LED, màn nhắc) | Mã nhà sản xuất, mã kiểu và số sê-ri từ thông tin màn (`CGDisplayVendorNumber`, `ModelNumber`, `SerialNumber`); hai màn trùng hết thì thêm cổng | Cửa sổ đầu ra của màn đó đóng; **không** tự chuyển sang màn khác; đầu ra còn lại vẽ bình thường; thẻ đầu ra ở màn điều khiển chuyển "Mất màn" | Tự mở lại cửa sổ đầu ra đúng vai, đúng Cảnh đầu ra, đúng cảnh đang có, trong 2 giây; không cần bấm |
| Thiết bị phát âm thanh (Wing qua USB) | `uniqueID` của Core Audio | Bộ phát video và lớp Âm thanh **tạm dừng tiếng, không chuyển sang loa máy** (nhạc bật ra loa MacBook giữa hội trường là sự cố); cảnh báo kèm nút "Phát tạm qua thiết bị khác" | Tự gắn lại thiết bị; video tiếp tục có tiếng; nhạc lớp Âm thanh ở trạng thái tạm dừng kèm nút "Phát tiếp" |
| Micro cho phiên dịch (khi có TP.2) | `uniqueID` | Phiên dịch chuyển "Mất tiếng vào", phụ đề cũ tự tắt theo thời hạn sẵn có | Tự thu tiếp |
| Nguồn bắt hình | Theo TZ.4 mục 2 | Giữ khung cuối 5 giây rồi trống | Tự hiện |
| Bàn phím, bộ bấm trình chiếu USB hoặc Bluetooth | Không cần | Không ảnh hưởng gì | Phím hoạt động ngay, không cần chọn lại cửa sổ: cửa sổ chính giữ vai nhận phím |
| Mạng (trang phụ đề, dịch vụ dịch) | Không cần | Theo TP.7 mục 3 và đặc tả TP.3b | Tự nối lại với nhịp lùi dần |

- Nghe thay đổi cấu hình màn (`NSApplication.didChangeScreenParametersNotification`) và thiết bị âm thanh (Core Audio) ở một chỗ duy nhất (`DeviceWatcher`), gộp các thay đổi dồn dập trong 500 ms rồi mới xử lý (cắm một bộ chia HDMI gây nhiều sự kiện liên tiếp).
- Máy ngủ rồi thức, màn ngủ rồi thức: xử lý như rớt rồi có lại.
- Mọi lần rớt và có lại ghi vào nhật ký sự cố cục bộ (TR.4) và Nhật ký buổi nhóm.
- Thẻ trạng thái thiết bị ở màn điều khiển dùng thành phần cảnh báo và đèn sẵn có (`docs/ui-rules.md`); nếu cần thành phần mới thì dựng mẫu `design/` và chờ Phuoc duyệt.

### Danh sách thử tay trên Mac

1. Đưa một tệp `.mp4` hỏng (từ bộ tệp hỏng) lên Nền khi đang chiếu bài hát: chữ vẫn đổi trang, nền giữ cái cũ, có cảnh báo ghi tên tệp, không khựng.
2. Phát một video bị cụt ở giữa: tới chỗ cụt thì giữ khung cuối, không treo.
3. Rút cáp HDMI màn LED khi đang chiếu: màn nhắc và màn điều khiển không đổi, thẻ đầu ra báo "Mất màn". Cắm lại: hình đúng trang trở lại trong 2 giây, không bấm gì.
4. Cắm lại vào **cổng khác**: vẫn đúng vai màn LED.
5. Rút cáp USB của Wing khi video có tiếng đang phát: không có tiếng ra loa máy, có cảnh báo. Cắm lại: tiếng trở lại.
6. Tháo ổ ngoài chứa thư viện khi đang chiếu: trang đang chiếu còn nguyên; sang trang có ảnh chưa nạp thì chữ lên, có cảnh báo. Gắn lại: ảnh tự hiện.
7. Gập máy cho ngủ 1 phút rồi mở: các đầu ra trở lại đúng trang.
8. Rút và cắm lại bộ bấm trình chiếu: bấm sang trang được ngay.
9. Lặp bước 3 mười lần liên tiếp, nhanh: không sập, không rò cửa sổ (đếm cửa sổ đầu ra).

## 4. Tiêu chí nghiệm thu

1. Toàn bộ biến thể của bộ tệp hỏng qua test ở cả hai gói, trong thời hạn, không sập.
2. Chín bước thử tay đạt trên MacBook; bước 3, 4, 5 lặp lại trên Mac mini M4 ở đợt hội trường.
3. Không còn lời gọi đọc tệp hay giải mã đồng bộ trên luồng chính trong đường trình chiếu (liệt kê các chỗ đã dời trong mô tả PR).
4. `plans/CHECKLIST.md`, `.changes/tr6-chiu-loi-tep-thiet-bi.md` (`minor`).

## 5. Không làm trong task này

Camera và thẻ thu hình (giai đoạn 3, sẽ theo cùng bảng 3.2), tự chuyển đầu ra sang màn dự phòng, sửa tệp hỏng, khôi phục sau crash (TR.2), Màn chắn (TR.3).
