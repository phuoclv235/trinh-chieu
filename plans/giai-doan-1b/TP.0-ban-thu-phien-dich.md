# TP.0 Bản thử đo phiên dịch

**Model:** Opus 5.5 đo, Fable 5.2 viết kết luận · **Phụ thuộc:** bản ghi âm và khoá API từ Phuoc · **Ước lượng:** 4 ngày · **Chạy:** Mac (mạng của container đám mây có thể chặn các dịch vụ này)

## Mục tiêu

Chọn **nhà cung cấp nhận dạng giọng nói** và **cách dịch** cho phiên dịch Anh và Việt qua lại bằng số đo trên bài giảng thật, như bản thử Metal đã làm cho dựng hình. Mã của task này là công cụ đo, **không** đi vào ứng dụng; TP.2 và TP.3 viết bộ chuyển đổi chính thức sau khi có kết luận.

## Chuẩn bị (cần Phuoc)

1. Ba bản ghi âm, mỗi bản 10 đến 15 phút, thu từ bàn trộn Behringer Wing qua USB (bus chỉ có micro người nói, không nhạc; xem `README.md` mục 3.3) nếu được: **V** giảng tiếng Việt; **A** giảng tiếng Anh; **X** có thông dịch xen kẽ hai tiếng. Thiếu A hoặc X thì dùng đoạn Phuoc chọn từ bài giảng công khai, ghi nguồn. Để ở `~/TrinhChieu-do/` trên Mac, **không đưa vào repo**.
2. Khoá API dùng thử của các dịch vụ ở mục "Ứng viên". Thread code gửi Phuoc hướng dẫn tạo từng khoá. Khoá lưu trong Keychain (`security add-generic-password -s trinhchieu-probe -a <tên dịch vụ>`), công cụ đọc từ đó; không ghi vào tệp, không in ra nhật ký.
3. Bản chép chuẩn: với mỗi bản ghi, một đoạn 3 phút. Công cụ tạo bản nháp bằng dịch vụ tốt nhất ở chế độ không trực tiếp, Phuoc sửa lỗi (khoảng 10 phút mỗi đoạn). Lưu cạnh bản ghi âm.

## Ứng viên

Trước khi viết mã, đọc tài liệu hiện hành của từng dịch vụ (giao thức truyền trực tiếp, mã mô hình, giá) và ghi đường dẫn vào báo cáo. Số giá trong `README.md` mục 4.2 lấy từ trang của một nhà cung cấp, phải kiểm lại ở đây.

| Vai | Ứng viên | Ghi chú |
| --- | --- | --- |
| Nhận dạng | Soniox (truyền trực tiếp, tự nhận ngôn ngữ) | Rẻ nhất theo trang của họ; có dịch kèm |
| Nhận dạng | Google (mô hình truyền trực tiếp hiện hành) | |
| Nhận dạng | Deepgram (Nova-3 đa ngữ) | |
| Dịch | Dịch kèm của dịch vụ nhận dạng (nếu có) | Một kết nối |
| Dịch | Claude Haiku 5.5 kèm bảng thuật ngữ và 3 câu ngữ cảnh | Đọc skill `claude-api` trước khi viết; bật prompt caching cho phần bảng thuật ngữ |
| Dịch | Claude Sonnet 5.5, cùng lời nhắc | Làm mức trần chất lượng để so, không nhất thiết dùng |

Thêm hoặc bớt một ứng viên được phép nếu tài liệu cho thấy dịch vụ không còn hỗ trợ tiếng Việt truyền trực tiếp; ghi lý do.

## Công cụ

Target thực thi mới `SpeechProbe` trong `Packages/TrinhChieuMedia/Package.swift` (dòng lệnh, không giao diện, không thêm thư viện: `URLSessionWebSocketTask`, `AVAudioFile`, `AVAudioConverter`).

```
swift run -c release SpeechProbe --audio <tệp> --reference <tệp.txt> --asr soniox|google|deepgram \
    --translate none|vendor|haiku|sonnet --glossary <tệp.json> --report <tệp.md> [--summary <tệp.md>]
```

- Đọc tệp âm thanh, chuyển 16 kHz một kênh, gửi theo **nhịp thời gian thật** (khối 100 ms) để độ trễ đo được là thật.
- Ghi mọi sự kiện kèm mốc giờ đơn điệu: chữ nháp, chữ chốt (kèm nhãn ngôn ngữ và độ tin cậy nếu dịch vụ trả), bản dịch.
- Ghi bản chép đầy đủ và bản dịch ra tệp văn bản cạnh báo cáo.
- Bảng thuật ngữ thử: `Packages/TrinhChieuMedia/Sources/SpeechProbe/glossary-probe.json`, khoảng 60 mục Tin Lành Anh và Việt (Đức Chúa Trời / God, Đức Chúa Jêsus Christ / Jesus Christ, Đức Thánh Linh / Holy Spirit, Hội Thánh / church, sự cứu rỗi / salvation, ân điển / grace, sự xưng công bình / justification, Tiệc Thánh / the Lord's Supper, báp-têm / baptism, Mục sư / pastor, buổi nhóm / service, tên 66 sách theo `books-vi.json`...). Đây là hạt giống cho bảng mặc định của TP.3.

## Số đo

| Số đo | Cách tính |
| --- | --- |
| Tỉ lệ sai chữ | So với bản chép chuẩn 3 phút. Chuẩn hoá: NFC, chữ thường, bỏ dấu câu. Tiếng Việt tính theo âm tiết, tiếng Anh theo từ |
| Nhớ thuật ngữ | Số lần thuật ngữ trong bảng xuất hiện ở bản chuẩn mà bản nhận dạng viết đúng |
| Nhận đúng ngôn ngữ (bản X) | Tỉ lệ đoạn chốt mang đúng nhãn; thời gian từ lúc đổi tiếng tới đoạn đúng nhãn đầu tiên |
| Trễ chữ chốt | Mốc đoạn chốt tới trừ mốc âm thanh kết thúc đoạn; trung vị và p95 |
| Trễ bản dịch | Mốc bản dịch tới trừ mốc âm thanh kết thúc đoạn; trung vị và p95. Mục tiêu p95 dưới 4 giây |
| Chữ bịa | Số đoạn chốt xuất hiện trong khoảng lặng hoặc nhạc (bản ghi có đoạn nhạc thì đánh dấu tay) |
| Chi phí | USD mỗi giờ âm thanh cho nhận dạng; USD mỗi giờ cho dịch (đếm token thật, có và không có prompt caching) |
| Điểm bản dịch | 30 đoạn lấy mẫu đều mỗi chiều. Fable 5.2 chấm mù (không biết ứng viên) theo ba thang 1 đến 5: đúng nghĩa, đúng thuật ngữ Tin Lành, tự nhiên. Phuoc xem 10 đoạn điểm thấp nhất và 10 đoạn ngẫu nhiên |
| Tải máy | Chạy ứng viên tốt nhất cùng `ProbeApp` (cảnh chuẩn của T0.6) và tải chuẩn (Zoom, Chrome): khung rớt, CPU, RAM, so với không chạy phiên dịch |
| Mạng | Băng thông lên; hành vi khi rút mạng 10 giây rồi cắm lại (nối lại được không, mất bao nhiêu chữ) |

## Đầu ra

- `docs/ket-qua-ban-thu-phien-dich.md`: môi trường, đường dẫn tài liệu từng dịch vụ, bảng số đo từng ứng viên trên từng bản ghi, 10 ví dụ bản dịch đặt cạnh nhau, bảng ưu khuyết, **khuyến nghị một cặp chính và một cặp dự phòng**, điểm cần Phuoc quyết. Không chép nguyên văn dài của bài giảng vào repo: mỗi ví dụ tối đa hai câu.
- Cập nhật `plans/giai-doan-1b/README.md` mục 4.4 và bảng Trạng thái.
- `.changes/tp0-ban-thu-phien-dich.md`.

## Tiêu chí nghiệm thu

1. Ít nhất 3 dịch vụ nhận dạng và 2 cách dịch có đủ số đo trên bản V và A; bản X có số đo nhận ngôn ngữ.
2. Báo cáo có khuyến nghị kèm ưu khuyết và con số chi phí cho một buổi nhóm 2 giờ.
3. Không khoá API, không tệp âm thanh, không bản chép đầy đủ nào nằm trong repo hay trong nhật ký CI (`git grep` các tiền tố khoá trước khi đẩy).
4. Công cụ chạy lại được bằng một lệnh; `swift build` target `SpeechProbe` xanh trên CI macOS.

## Rủi ro

- Dịch vụ không cho tài khoản dùng thử truyền trực tiếp tiếng Việt: thay ứng viên, ghi lại.
- Bản ghi lấy từ micro phòng thay vì bàn trộn sẽ cho số xấu hơn thực tế: ghi rõ nguồn tiếng trong báo cáo.
