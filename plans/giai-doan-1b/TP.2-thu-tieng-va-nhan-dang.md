# TP.2 Thu tiếng và nhận dạng

**Model:** Opus 5.5 · **Phụ thuộc:** TP.3a (đã merge), TP.3b PR 1 (`DraftStabilizer`, `LanguageGuesser`), kết quả TP.0 · **Ước lượng:** PR 1 lõi nửa ngày đến một ngày, PR 2 Mac 3 đến 4 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 4, nay xếp ngay sau đợt Zoom) · **Chia PR:** hai PR. Không thêm thư viện.

Lấy tiếng người giảng từ bàn trộn (Wing qua USB) hoặc từ Zoom, đưa tới dịch vụ nhận dạng, trả lời gốc về `CaptionSession`.

## 1. Chọn bộ nhận dạng

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Gemini Live ngay bây giờ, sau lớp chốt sớm của TP.3b; giữ bộ chuyển đổi thay được** | Đã có khoá và đã đo: bản nháp tới mỗi 0,1 giây; làm được ngay | Chốt câu chậm (10 đến 30 giây) nên phụ thuộc hẳn vào lớp chốt sớm; không có nhãn ngôn ngữ; chất lượng tiếng Việt mới đo trên bản ghi ngắn |
| B. Chờ đo Soniox, Deepgram, Speechmatics rồi mới làm | Có thể có lựa chọn tốt hơn (chốt nhanh, có nhãn ngôn ngữ) | Cần Phuoc lấy khoá dùng thử; đứng việc trong lúc chờ |
| C. Nhận dạng trên máy (WhisperKit, đã có trong danh sách thư viện cho giai đoạn 7) | Không tốn tiền, không cần mạng | Mac mini M4 base đang gánh trình chiếu và Zoom; số đo cho thấy máy đã căng; trễ và chất lượng tiếng Việt chưa đo |

**Chọn A, làm sao cho B chỉ là thêm một tệp.** Mọi thứ riêng của nhà cung cấp nằm trong một kiểu cài `SpeechTranscribing`; phần thu tiếng, kênh, mức âm, phát hiện tiếng nói, nối lại dùng chung. Khi Phuoc có khoá của một nhà cung cấp khác: chạy `SpeechProbe` (đã có), nếu tốt hơn thì thêm bộ chuyển đổi thứ hai và đổi mặc định trong Cài đặt.

## 2. PR 1 (Linux): phần thuần

Trong `LiveCaption` (hoặc `CaptionAudio` mới), không đụng thiết bị:

- `ChannelSelection` (kênh đơn, hoặc cặp kênh trộn về một kênh) và `AudioFormatConverter`: từ khung PCM nhiều kênh, tần số bất kỳ (44,1, 48, 96 kHz), Float32 hoặc Int16, ra PCM 16 kHz một kênh Int16 đúng như `SpeechTranscribing.append` yêu cầu. Lấy mẫu lại bằng bộ lọc tự viết đơn giản (đa pha hoặc nội suy có lọc thông thấp); chất lượng đủ cho lời nói, có test đo độ méo với sóng sin 1 kHz và 3 kHz.
- `LevelMeter`: mức đỉnh và RMS theo dBFS cho đồng hồ mức, phát hiện kẹt đỉnh (clip) và "im lặng tuyệt đối" (toàn số 0: dây chưa cắm hoặc sai kênh).
- `SpeechGate`: phát hiện có tiếng nói theo năng lượng có ngưỡng thích nghi, giữ thêm 300 ms đầu và 500 ms cuối; lúc không có tiếng nói thì **không gửi âm thanh** (tiết kiệm tiền và tránh chữ ma khi ban hát đang hát). Tham số trong `Limits`, có công tắc tắt.
- `ReconnectPolicy`: nhịp lùi dần 0,5, 1, 2, 5 giây rồi mỗi 5 giây, có nhiễu ngẫu nhiên có hạt giống; bộ đệm vòng giữ 5 giây âm thanh gần nhất để gửi bù khi nối lại (quá 5 giây thì bỏ phần cũ: chữ trễ vô ích).
- `GeminiLiveMessages`: mã hoá và giải mã các thông điệp của giao thức theo **tài liệu hiện hành của nhà cung cấp** và theo mã `SpeechProbe` đã chạy được (PR #63), thành `TranscriptSegment` với `language = .undetermined`. Thuần dữ liệu, test bằng thông điệp mẫu tự soạn.
- Test độ bền: khung âm thanh rỗng, số kênh 0, tần số 0 hoặc âm, khung 10 triệu mẫu, thông điệp JSON hỏng hoặc cụt: không sập.

## 3. PR 2 (Mac): thiết bị, mạng, ghép

- **Nguồn tiếng** (target phía Mac):
  1. Thiết bị vào của Core Audio qua `AVAudioEngine` hoặc `AVCaptureSession`: chọn **thiết bị và kênh** (Wing USB có 48 kênh; theo `plans/giai-doan-1b/README.md` mục thiết lập âm thanh, bus "Lời nói" ra một kênh USB cố định). Không đổi thiết bị vào mặc định của hệ thống.
  2. Tiếng của ứng dụng Zoom qua ScreenCaptureKit (khi diễn giả ở xa): dùng chung quyền Ghi màn hình của TZ.3.
- **Bộ chuyển đổi Gemini Live** cài `SpeechTranscribing` bằng `URLSessionWebSocketTask`, dùng `GeminiLiveMessages`; khoá lấy qua `SecretProviding` (Keychain), không vào nhật ký. Gợi ý từ vựng (`hints`): tên sách Kinh Thánh, mục bảng thuật ngữ, tên riêng trong chương trình hôm nay.
- **Đường đi:** nguồn tiếng → `ChannelSelection` → `AudioFormatConverter` → `LevelMeter` → `SpeechGate` → bộ chuyển đổi → `DraftStabilizer` → `LanguageGuesser` → `CaptionSession`. Toàn bộ ở hàng đợi riêng, ưu tiên thấp hơn vòng dựng hình; không gì chạm luồng chính ngoài việc cập nhật đồng hồ mức 15 lần mỗi giây.
- **Độ bền (bắt buộc):**
  - Rút thiết bị vào (cáp USB của Wing): phiên chuyển "Mất tiếng vào", không sập, không treo; cắm lại thì tự thu tiếp đúng thiết bị và đúng kênh theo `uniqueID` trong 2 giây.
  - Mất mạng hoặc dịch vụ đóng kết nối: theo `ReconnectPolicy`; phụ đề cũ tự tắt theo thời hạn sẵn có; trạng thái hiện ở bảng Phiên dịch.
  - Phiên của dịch vụ có giới hạn thời lượng: nối phiên mới trước khi hết hạn, không hở tiếng (gửi chồng 1 giây, `DraftStabilizer` khử lặp theo quy tắc 5).
  - Khoá sai hoặc hết hạn mức: dừng thử lại, báo rõ, không gửi tiếp.
  - Đầu ra hình không được rớt khung thêm: đo dưới tải chuẩn, ghi vào mô tả PR.
- **Riêng tư:** âm thanh chỉ rời máy khi phiên dịch đang Bật **và** `SpeechGate` thấy tiếng nói; đèn "đang gửi tiếng" hiện rõ ở bảng Phiên dịch. Không ghi âm ra đĩa. Ghi vào bài trợ giúp rằng tiếng buổi nhóm được gửi tới dịch vụ nhận dạng.
- Giao diện đầy đủ thuộc TP.4 (mẫu TP.1m); task này chỉ thêm phần chọn nguồn tiếng và kênh vào tab Cài đặt "Phiên dịch" đúng theo mẫu `design/settings-translation.html`; chỗ nào mẫu chưa có thì dừng và hỏi.

### Danh sách thử tay trên Mac

1. Chọn Wing USB và đúng kênh bus "Lời nói": đồng hồ mức nhảy theo tiếng nói; chọn sai kênh thì báo "im lặng".
2. Bật phiên dịch, nói tiếng Việt 1 phút: lời gốc hiện ở bảng Phiên dịch, từng cụm chốt trong khoảng 1 đến 3 giây.
3. Chuyển sang nói tiếng Anh: nhãn ngôn ngữ đổi sau một đến hai cụm, bản dịch đổi chiều.
4. Im lặng 30 giây: đèn "đang gửi tiếng" tắt; nói lại thì bật, không mất từ đầu câu.
5. Rút cáp USB của Wing khi đang nói: báo "Mất tiếng vào", đầu ra không đổi. Cắm lại: tự thu tiếp.
6. Tắt Wi-Fi 20 giây rồi bật: báo mất kết nối, tự nối lại, không sập.
7. Phát nhạc ban hát vào kênh đó: không ra chữ ma, hoặc rất ít (ghi lại số dòng sai trong 2 phút).
8. Chạy 30 phút liên tục với video nền: bộ nhớ không tăng quá 30 MB, khung rớt đầu ra không xấu hơn trước.
9. Đổi sang nguồn "tiếng của Zoom": nhận dạng được người nói từ xa.

## 4. Tiêu chí nghiệm thu

1. Test PR 1 xanh, sạch dưới Thread Sanitizer.
2. Chín bước thử tay đạt; số đo trễ đầu cuối (nói tới chữ gốc, nói tới chữ dịch) với hai bản ghi của Phuoc ghi vào `docs/ket-qua-ban-thu-phien-dich.md`.
3. `plans/CHECKLIST.md`, `.changes/tp2-thu-tieng-nhan-dang.md` (`minor`).

## 5. Không làm trong task này

Nhận dạng trên máy, tách người nói, ghi âm buổi nhóm, khử ồn (để bàn trộn lo), nhà cung cấp thứ hai (thêm khi có số đo), phát tiếng dịch.
