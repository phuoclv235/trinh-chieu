# Kết quả bản thử phiên dịch (TP.0)

Số đo của công cụ `SpeechProbe` (PR #63). Mỗi lần đo thêm một mục, không xoá mục cũ. **Không chép bản chép lời hay bản dịch đầy đủ vào đây**: các tệp đó nằm ngoài repo, ở `~/TrinhChieu-do/ket-qua/` trên Mac của Phuoc.

## Lần đo 1 (2026-12-02, commit ece999f)

### Môi trường

| Mục | Giá trị |
| --- | --- |
| Máy | MacBook Pro M1 Pro, macOS 27.0.1, mạng gia đình (Wi-Fi) |
| Bản ghi | Hai bản Phuoc thu: `en.m4a` (tiếng Anh, 53 giây, lời mời đi phát tờ rơi dịp Giáng Sinh), `vi.m4a` (tiếng Việt, 51 giây, mở đầu bài giảng về đức tin thật) |
| Nhận dạng | Gemini `gemini-3.5-transcribe-live` qua WebSocket, gửi âm thanh theo nhịp thời gian thật (khối 100 ms) |
| Dịch | Claude Haiku hoặc Claude Sonnet, bảng thuật ngữ chuẩn của ứng dụng |
| Bản chép chuẩn | Chưa có, nên **chưa tính được tỉ lệ sai chữ và nhớ thuật ngữ** |
| Khoá API | Keychain dịch vụ `trinhchieu-probe`; đã kiểm thư mục kết quả không chứa khoá (`grep "AIza\|sk-ant-"` rỗng) |

### Bảng số đo

Trễ dịch: từ lúc có đoạn để dịch tới lúc có bản dịch. USD/giờ dịch: chi phí dịch quy ra một giờ nói, có lưu đệm lời nhắc.

| Tệp | Dịch | Ngôn ngữ đặt | Đoạn chốt, nháp | Nhãn ngôn ngữ | Trễ dịch trung vị / p95 | Thuật ngữ dịch sai | Chữ bịa | USD/giờ dịch |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| en.m4a | Haiku | en | 5, 92 | en | 1,57 s / 2,49 s | 0 | 0 | 0,030 |
| vi.m4a | Haiku | vi | 3, 103 | vi | 0,83 s / 2,18 s | 0 | 0 | 0,047 |
| en.m4a | Haiku | tự nhận | 5, 92 | **không có** | 1,34 s / 3,78 s | 0 | 0 | 0,025 |
| vi.m4a | Haiku | tự nhận | 3, 103 | **không có** | 1,05 s / 1,57 s | 0 | 0 | 0,046 |
| en.m4a | Sonnet | en | 5, 92 | en | 1,54 s / 2,62 s | 1 | 0 | 0,561 |
| vi.m4a | Sonnet | vi | 3, 102 | vi | 0,89 s / 1,87 s | 0 | 0 | 0,899 |

Chi phí nhận dạng của Gemini chưa tính (công cụ chưa có giá; nhập bằng `--asr-usd-per-hour` ở lần sau).

### Nhận xét

1. **Bản nháp nhanh và đều, đoạn chốt thưa.** Gemini gửi bản nháp mỗi 0,1 đến 0,2 giây (92 đến 103 bản nháp trong khoảng 50 giây) nhưng chỉ chốt 3 đến 5 đoạn: tiếng Anh khoảng mỗi 10 đến 12 giây, tiếng Việt chốt ở giây 29, 36, 52. Cột "trễ chốt" của công cụ ra 0 giây vì nó đo từ bản nháp cuối tới bản chốt, không đo độ dài đoạn. Nếu phụ đề chỉ dịch đoạn chốt, chữ dịch có thể trễ tới 10 đến 30 giây sau lời nói; công cụ đã chia đoạn chốt thành mệnh đề để dịch, nhưng thời điểm có mệnh đề vẫn theo đoạn chốt. **Cần đo riêng "trễ từ lời nói tới phụ đề dịch trên màn"** trước khi chọn kiến trúc TP.2 (dịch theo bản nháp ổn định hay theo đoạn chốt).
2. **Chế độ tự nhận ngôn ngữ không gắn nhãn** (`?` ở mọi đoạn). Chế độ hai chiều Anh, Việt cần biết đoạn nào là tiếng gì để dịch đúng chiều; với Gemini phải tự nhận bằng cách khác (đoán theo chữ có dấu, hoặc hỏi mô hình dịch).
3. **Haiku đủ nhanh và rẻ:** trễ dịch trung vị 0,8 đến 1,6 giây, rẻ hơn Sonnet khoảng 19 lần (0,03 đến 0,05 USD mỗi giờ so với 0,56 đến 0,90). Sonnet dịch câu tiếng Việt sát nghĩa và tự nhiên hơn ở vài chỗ (đọc tay các đoạn đầu), nhưng có 1 thuật ngữ dịch sai ở bản tiếng Anh. Với hai bản ghi ngắn này chưa đủ để kết luận chất lượng.
4. Không có chữ bịa trong khoảng lặng ở cả 6 lần.
5. Nhận dạng tiếng Việt đọc tay thấy đúng ý, có vài từ nghe nhầm. Cần bản chép chuẩn để có số sai chữ.

### Việc tiếp theo đề xuất

- Phuoc (hoặc người trong Hội Thánh) gõ bản chép chuẩn cho hai bản ghi, chạy lại với `--reference` để có tỉ lệ sai chữ và nhớ thuật ngữ.
- Đo thêm Soniox, Deepgram, Speechmatics (cần khoá) cho cùng hai bản ghi để so.
- Thêm vào công cụ số đo "từ lúc nói tới lúc có bản dịch của câu đó" theo mốc âm thanh, thay vì chỉ trễ dịch sau đoạn.
- Bản ghi dài hơn (10 phút bài giảng thật, có hát xen) để đo độ ổn định, chi phí và hành vi khi hát.
