# TV.7 Khoá màu cho Nguồn vào (phông xanh)

Fable 5.2 lập, 24/12/2026, thread "Làm tiếp các tính năng nâng cao". Mục thứ hai của gói A (`plans/CHECKLIST.md` mục 4.11; Phuoc chọn gói A 24/12 20:03 giờ VN). **Phuoc "Triển khai" 24/12 20:13 giờ VN: lõi (PR 1) được code;** shader và giao diện (PR 2, PR 3) chờ Phuoc duyệt mẫu (mục 9).

Kết luận: khoá màu là một cách thứ hai để tạo **mặt nạ** cho đường Tách nền đã có (TV.5). Thay vì dùng Vision của macOS để nhận người, bộ trộn tính độ trong suốt ngay trong shader theo độ lệch màu so với màu phông đã chọn. Vì đi chung đường mặt nạ, hai bố cục "Người cạnh chữ", "Người trước trang chiếu" và mọi chỗ đặt Nguồn vào (Nền, Lớp phủ, lớp Zoom, vùng của Cảnh) dùng được ngay. Không đụng tệp nguy hiểm, không thêm thư viện.

## 1. Bối cảnh và mục tiêu

- Kế hoạch gốc, giai đoạn 3: "khoá màu". Đối chiếu 16/12 (N5) để ngoài lộ trình vì gộp chung với NDI; riêng khoá màu không cần thư viện hay thiết bị ngoài camera.
- Dùng ở Hội Thánh: người dẫn đứng trước phông xanh lá hoặc xanh dương, đặt lên trên trang chiếu gửi Zoom (cùng mục đích với TV.5 nhưng viền sạch hơn và nhẹ máy hơn nhiều); đồ hoạ nền xanh từ máy khác; và **đường lùi cho Nguồn trang web** (TH.1) khi trang không giữ được nền trong suốt: cho trang nền một màu phẳng rồi khoá màu đó.
- So với TV.5 (Vision): TV.5 không cần phông nhưng tốn GPU và có viền nhoè quanh tóc, micro; khoá màu cần phông và ánh sáng đều, bù lại gần như không tốn thêm máy. Hai cách bổ sung nhau, người dùng chọn theo từng nguồn.

Ứng dụng tham khảo: OBS (Chroma Key: loại màu, Similarity, Smoothness, Key Color Spill Reduction), vMix (Chroma Key có nút tự lấy màu), ProPresenter (Chroma Key trên đầu vào). Lấy bộ bốn tham số của OBS vì người làm media quen, thêm ống hút lấy màu như vMix.

| Tiêu chí | Ngưỡng |
| --- | --- |
| Camera 1080p bật khoá màu, LED 4K 60, Zoom đang họp | LED không rớt thêm khung so với cùng camera không khoá (đo 10 phút trên Mac mini M4) |
| Phông xanh lá chiếu sáng đều | Phông mất hẳn, không còn đốm ở giữa phông; viền người không răng cưa ở 1080p |
| Áo, tóc gần màu phông | Không tự xử lý được; hộp chỉnh có ô xem mặt nạ đen trắng để người dùng thấy và nới ngưỡng |
| Nguồn mất hình, cắm lại | Tham số khoá màu giữ nguyên theo nguồn, tự áp lại |
| Tắt khoá màu | Hình y như trước khi có tính năng (không đổi một điểm ảnh) |

## 2. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Khoá màu là một nguồn mặt nạ của đường Tách nền sẵn có** (khuyến nghị) | Dùng lại bố cục, công tắc, bộ điều tiết, chỗ đặt và test của TV.5; người dùng học một khái niệm "Tách nền" với hai cách | Phải sửa shader `source_matte_fragment` để nhận mặt nạ tính tại chỗ thay vì texture |
| B. Khoá màu là một bộ lọc của vùng (TB.3 "Bộ lọc") | Áp được cho cả ảnh, video, không chỉ Nguồn vào | Đổi định dạng `OutputLook` (tệp nguy hiểm); mỗi Cảnh phải chỉnh lại; trùng chức năng với Tách nền |
| C. Dùng Core Image `CIColorCube` trước khi đưa khung vào bộ trộn | Ít mã shader | Thêm một lượt xử lý mỗi khung, đi qua bộ nhớ riêng, tốn máy hơn; khó đồng bộ với xem trước |

Chọn A. Khoá màu cho clip video trong thư viện (cần B) ghi vào `docs/de-xuat.md`, chưa làm.

## 3. Mô hình (lõi, Linux)

- `InputSource` thêm trường tuỳ chọn `chromaKey: ChromaKey?` (thiếu là không khoá; đọc khoan dung, bản cũ bỏ qua trường lạ). Áp cho mọi loại nguồn, không riêng camera.
- `ChromaKey` (`Sendable, Hashable, Codable`):

| Trường | Mặc định | Khoảng | Nghĩa |
| --- | --- | --- | --- |
| `color` | xanh lá `#00B140` | RGB | Màu phông; chọn sẵn Xanh lá, Xanh dương, hoặc lấy bằng ống hút |
| `similarity` | 0,40 | 0 đến 1 | Màu lệch dưới mức này là phông |
| `smoothness` | 0,08 | 0 đến 0,5 | Bề rộng viền mềm |
| `spill` | 0,10 | 0 đến 1 | Khử ánh màu phông hắt lên người |
| `enabled` | bật | | Tắt tạm mà không mất tham số |

- `ChromaKey.parameters` trả bộ số cho shader (màu phông đổi sang Cb, Cr theo BT.709, ngưỡng dưới, ngưỡng trên, mức khử ám). Phép tính đặt ở lõi để test trên Linux: bảng màu mẫu (phông chuẩn, da người, trắng, đen, xanh nhạt) phải cho độ trong suốt đúng trong sai số 0,02.
- Quan hệ với TV.5: một nguồn chỉ dùng một cách tại một thời điểm. `InputSource.matteMode` (tính ra, không lưu): `.chroma` khi `chromaKey` bật, ngược lại `.person` khi `allowsCutout`, ngược lại `.none`. Khoá màu thắng vì người dùng đã chủ động dựng phông.
- `CutoutGovernor` bỏ qua nguồn khoá màu (không có gì để hạ mức).
- Hình gửi Zoom, bản ghi hình, máy con: không thêm gì, tham số đi theo `InputSource` như `adjust`. Máy con nhận khung đã nén nên **tính khoá ở máy con** từ cùng tham số (đồng bộ qua kênh cài đặt nguồn sẵn có của TM.9); kiểm ở PR 2.

## 4. Dựng hình (Mac)

- `InputFrameHub.setAdjusts(from:)` mang thêm `ChromaKey.parameters`; `Compositor.drawSource` chọn nhánh mặt nạ theo `matteMode`.
- Shader mới `source_chroma_fragment` trong tệp shader hiện có: đổi điểm ảnh sang Cb, Cr, khoảng cách tới màu phông, `smoothstep(lo, hi, d)` làm độ giữ lại, khử ám bằng cách kéo kênh trội về trung bình hai kênh còn lại theo `spill`, rồi nhân như `matte_fragment` (màu đã nhân sẵn alpha). Bố cục tham số khớp một cấu trúc Swift, có `static_assert` cỡ như `MatteParams`.
- Xem trước = LED: cùng shader vẽ ô xem trước, hình gửi Zoom, bản ghi. Không có đường Core Animation riêng.
- Khung 10 bit hay video range từ card thu: đổi màu theo ma trận của khung (`CVImageBuffer` đã qua bước đổi sang RGB của `CameraCaptureSource`), nên shader chỉ nhận RGB tuyến tính hoá như hiện nay. Kiểm bằng ảnh chuẩn ở PR 2.

## 5. Độ bền

- Tham số ngoài khoảng: kẹp ở lõi, không bao giờ chia cho 0 (`smoothness` tối thiểu 0,001 trong shader).
- Không tạo texture, bộ đệm mới mỗi khung; tham số đi trong bộ đệm hằng 32 byte.
- Shader không biên dịch được trên máy lạ: nguồn vẽ nguyên khung, một cảnh báo nhẹ mã `render`, không sập.
- Test: tham số hỏng trong tệp cài đặt (chuỗi thay số, thiếu trường, màu sai định dạng) phải đọc được với giá trị mặc định.

## 6. Giao diện (cần mẫu, Phuoc duyệt trước khi code)

Đặt trong hộp **Chỉnh hình nguồn** sẵn có (N3a.3), thêm một nhóm "Tách nền":

1. Bộ chọn ba nấc: Không tách, Tách người (chỉ camera; là TV.5), Khoá màu.
2. Khi chọn Khoá màu: ô màu với ba lựa chọn Xanh lá, Xanh dương, **Lấy màu** (bấm vào phông trong ô xem, dùng lại cách "Lấy trắng" của `SourceAdjustImaging`); ba thanh Độ rộng màu, Viền mềm, Khử ám màu.
3. Nút "Xem mặt nạ": ô xem chuyển đen trắng (trắng là giữ, đen là bỏ) để chỉnh cho sạch.
4. Ô xem có nền ca rô để thấy phần trong suốt.

Mẫu `design/chroma-key.html` là một trạng thái mới của hộp Chỉnh hình nguồn, cỡ 1280, 1512, 1920. Số bước việc chính: mở Chỉnh hình nguồn, chọn Khoá màu, bấm Lấy màu vào phông (3 bước; OBS: thêm bộ lọc, chọn Chroma Key, chọn loại màu, chỉnh thanh, 4 bước).

## 7. Chia PR

| PR | Nội dung | Nơi chạy | Ước lượng |
| --- | --- | --- | --- |
| PR 1 | Lõi: `ChromaKey`, `parameters`, `matteMode`, đọc khoan dung, thuật ngữ, test bảng màu | Linux | 1 ngày |
| PR 2 | Shader, `Compositor`, `InputFrameHub`, ảnh chuẩn, đo tải, máy con | Mac | 1,5 ngày |
| PR 3 | Mẫu `design/chroma-key.html` rồi giao diện trong hộp Chỉnh hình nguồn, bài Hướng dẫn, chữ tiếng Anh | Linux (mẫu), Mac | 1,5 ngày |

PR 1 chạy song song với TH.1 PR 1 được, nhưng cùng sửa `InputSource.swift` nên **nối tiếp trong một thread** để khỏi xung đột. Ước lượng là phỏng đoán theo TV.5 và N3a.

## 8. Giả định (tự quyết, đổi được)

1. Chỉ khoá theo màu (Cb, Cr), không khoá theo độ sáng (luma key).
2. Mỗi nguồn một màu khoá.
3. Không có mặt nạ rác (vẽ vùng bỏ thủ công): dùng vùng cắt của nguồn sẵn có để bỏ mép phông.
4. Khoá màu thắng Tách người khi cả hai cùng bật.

## 9. Cần Phuoc chốt

1. Duyệt mẫu `design/chroma-key.html` (dựng xong 24/12, artifact https://claude.ai/artifact/Uqu7C4o9mhvDiejpn3Sqtm; kiểm ở 1280, 1512, 1920 không tràn, không cắt chữ). Chưa duyệt thì chưa code giao diện.
2. Hội Thánh có phông xanh chưa. Chưa có thì tính năng vẫn dùng được cho đồ hoạ nền xanh và Nguồn trang web, nhưng phần người đứng trước phông chưa thử thật được.

## 10. Bản đồ mã và thuật ngữ (làm ở PR 1, PR 2)

- `docs/thuat-ngu.md`: "Khoá màu" (`ChromaKey`; tránh "chroma key", "phông xanh" trên nhãn chính, "Mờ phông" đã là TV.6).
- `docs/ban-do-ma.md`: dòng tra "Khoá màu không ăn, còn đốm, viền xanh, mất cả người" trỏ `Packages/TrinhChieuCore/Sources/CoreModel/Input/ChromaKey.swift`, tệp shader, `Compositor.drawSource`; mã nhật ký `render`.
