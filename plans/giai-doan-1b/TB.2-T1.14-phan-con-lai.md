# TB.2 và T1.14: đối chiếu phần đã có và chia PR phần còn lại (2026-12-15)

Lập bằng Fable 5.2 theo thứ tự Phuoc duyệt 2026-12-15 ("Đồng ý thứ tự theo đề xuất"): việc đầu tiên sau TD.4 PR 2b là trình soạn kéo thả bố cục LED (TB.2) và Cửa sổ Soạn thảo riêng (T1.14 PR 2, PR 3). Cả hai đã có bản nhanh làm cho sự kiện (TB.2 tối giản #114 đến #126, cửa sổ "Sửa bài hát…" và công tắc Live #131, #134). Tệp này ghi phần còn thiếu so với đặc tả và mẫu, và cách chia PR.

Đặc tả gốc: [TB.2](TB.2-trinh-soan-canh-dau-ra.md), [T1.14](T1.14-cua-so-soan-thao.md), [T1.14a](T1.14a-loi-ban-nhap.md). Mẫu: `design/looks.html` (Phuoc duyệt 2026-12-01), `design/editor.html` (mẫu #45, **chưa thấy ghi nhận Phuoc duyệt**).

## 1. Đối chiếu

### 1.1 TB.2 Trình soạn Cảnh đầu ra (`App/TrinhChieu/Outputs/OutputLookEditorWindow.swift`)

| Mục của đặc tả hoặc mẫu | Tình trạng | Ghi chú |
| --- | --- | --- |
| Cửa sổ riêng, mở từ Cài đặt › Đầu ra, `⌥⌘L`, dải Cảnh | Đã có | |
| Mở từ Bảng lệnh ⌘K | Thiếu | `paletteLookCommands()` chỉ đổi cảnh |
| Thẻ chọn đầu ra (LED, Cửa sổ phát; Màn hình nhắc mờ) | Thiếu | Mọi chỗ viết cứng `.program` |
| Bản nháp, "Bỏ thay đổi", "Áp dụng lên màn" `⌘↩` | Thiếu, lệch có chủ đích | `commit()` lưu rồi `setOutputLook` ngay: sửa cảnh đang lên LED thì LED dựng lại mỗi lần thả tay |
| Hoàn tác, Làm lại | Thiếu | |
| Chọn cảnh không đổi LED; nút "Lên LED" | Lệch có chủ đích (Phuoc 2026-12-03) | Giữ |
| Danh sách cảnh, tạo, nhân bản `⌘D`, đổi tên, xoá vào thùng rác; dựng sẵn chỉ xem | Đã có | |
| Thành phần: kéo đổi thứ tự, ẩn hiện, khoá chỗ | Một phần | Có ẩn hiện, lên xuống; chưa kéo thả, chưa khoá (lõi có `setLocked`, `move`) |
| Khung vẽ: kéo, 8 tay nắm, `⇧`, hút, vùng an toàn, mũi tên | Đã có | |
| `⌘` tắt hút, `⌫` xoá vùng, `Esc` bỏ chọn | Thiếu | |
| Lưới, thu phóng, thước | Thiếu | |
| Nền "Hình đang chiếu" / "Chỉ khung" | Thiếu | Vùng chỉ là ô màu có nhãn |
| Ô X, Y, Rộng, Cao | Đã có | |
| Căn 6 nút, "Vừa khung"/"Phủ kín", kiểu phụ đề, "Đổi cỡ khung vẽ…" | Thiếu ở giao diện | Lõi có `align`, `setFit`, `setCanvasSize` |
| Kiểm tra bố cục kèm sửa nhanh | Một phần | Chỉ in dòng cảnh báo |
| Phần khuất TB.4 | Đã có (#226) | |
| Hiệu ứng vùng, thêm vùng Clip, Lớp phủ, nhân bản vùng | Có, vượt TB.2 | Theo lời Phuoc 12-02, 12-03 |
| Đang đóng băng: dòng báo, gửi lại | Thiếu | |
| F1 đến F4 chạy khi cửa sổ này nhận phím | Thiếu | `LiveKeyMonitor.swift` |

### 1.2 T1.14 Cửa sổ Soạn thảo riêng (`Editor/SongEditorWindow.swift`, `EditorCommands.swift`, `EditorToolbar.swift`)

| Mục | Tình trạng | Ghi chú |
| --- | --- | --- |
| Sửa bài ở cửa sổ riêng, cửa sổ chính ở Trực tiếp | Đã có, bản nhanh | Một `Window` đơn, dùng chung `presentationEditing` |
| `EditorSession` theo cửa sổ, tối đa 3 cửa sổ, tiêu đề là tên bài | Thiếu | Lõi `EditorSessions` chưa được dùng |
| Nhỏ nhất 960×600, ngăn thuộc tính dưới 1100 px | Thiếu | |
| Không tự mở lại khi khởi động, không mở trên màn đầu ra | Thiếu | |
| `⌘E` mở cửa sổ, `⌥⌘E`, ⌘K | Một phần | |
| `→`, `Space` chỉ ở cửa sổ chính | Đã có | |
| F1 đến F4 ở mọi cửa sổ, `⌘1` về Trực tiếp | Thiếu | |
| Sửa bài đang lên màn mà màn không đổi | Lệch: công tắc "Live bật/tắt" (Phuoc 12-03), **mặc định Live bật** | Đặc tả mặc định "Áp dụng thủ công" |
| "Đang lên màn" xét mọi lớp (`presentationsOnAir`) | Lệch | `isOnAir` chỉ xét trang chính |
| Dải nháp, đếm thay đổi, "Áp dụng" `⌘↩`, "Bỏ nháp" | Thiếu | Chỉ có nhãn "Chưa lên màn" |
| Nháp ghi đĩa, khôi phục sau sập | Thiếu | Bản giữ chỉ ở bộ nhớ; `DraftStore` chưa được gọi |
| Thư viện đổi từ ngoài khi có nháp | Thiếu, **nghi có lỗi** | `syncEditingPresentation` nạp bản mới nhưng bản giữ cũ còn, lần lưu sau ghi đè (suy từ đọc mã) |
| Hộp bỏ nháp; hộp ba nút khi đóng hoặc thoát | Thiếu | |
| Cài đặt › Trực tiếp "Sửa bài đang lên màn" | Thiếu | |

## 2. Chia PR (theo giá trị cho buổi nhóm Chúa Nhật)

| PR | Máy | Phạm vi | Cần mẫu? |
| --- | --- | --- | --- |
| 0 | Linux | Lõi: `DocumentEditor.undoDepth`, `changeCount(sinceDepth:)`; `DraftPolicy` (`LiveEditMode`, `route`, `DraftBarState`); `ShowState.targets(showingLook:)` (extension ở `Editing/OnAir.swift`); `OutputLook.fixCaptionsOverSlide()`; `LookOverrideProvider`. Test Linux đủ | Không |
| 1 | Mac | An toàn khi sửa lúc đang chiếu, không đổi giao diện: F1–F4 ở mọi cửa sổ của Hệ thống (phím sang trang vẫn chỉ cửa sổ chính); `isOnAir` dùng `presentationsOnAir`; bản giữ ghi `DraftStore` (hoãn 1 giây, ở nền), mở lại thì khôi phục; sửa `syncEditingPresentation`; thoát thì ghi bản giữ; cửa sổ phụ không tự khôi phục, không rơi vào màn đầu ra | Không |
| 2 | Mac | Bản nháp và hoàn tác cho Cảnh đầu ra: cảnh đang lên màn thì nháp, "Bản nháp · n thay đổi", "Bỏ thay đổi", "Áp dụng lên màn" `⌘↩` (lưu rồi `setLook` cho mọi đầu ra đang dùng); cảnh không lên màn tự lưu như cũ; hoàn tác một bước mỗi lần thả; `⌫`, `Esc`, `⌘` tắt hút; hỏi khi đóng còn nháp; dòng báo đóng băng | Không (mẫu `looks.html` đã duyệt) |
| M | Linux | Mẫu bổ sung: `editor.html` gộp công tắc Live vào dải nháp (Q1); `looks.html` trạng thái "cảnh không lên màn", Hiệu ứng, Thêm vùng; ảnh ba cỡ | Là PR mẫu, Phuoc duyệt trước PR 4, 5, 6 |
| 3 | Mac | Tách `EditorSession` khỏi `AppEnvironment`, không đổi giao diện; thêm thuật ngữ | Không |
| 4 | Mac | Dải nháp ba trạng thái, Áp dụng, Bỏ nháp, khôi phục, xung đột, hộp ba nút, Cài đặt › Trực tiếp | **Cần** (PR M) |
| 5 | Mac | Nhiều Cửa sổ Soạn thảo (tối đa 3), tiêu đề tên bài, 960×600 + ngăn, `⌘E`/`⌥⌘E`, ⌘K, chấm đang mở, "Có bản nháp", `⌘1` | **Cần** (PR M) |
| 6 | Mac | Hoàn thiện trình soạn cảnh: thẻ LED/Cửa sổ phát, thành phần kéo đổi thứ tự và khoá, căn, vừa/phủ, kiểu phụ đề, đổi cỡ khung vẽ, lưới, thu phóng, thước, sửa nhanh cảnh báo, ⌘K | Phần lớn đã duyệt; mục Bộ lọc, Thêm lớp đưa vào PR M |
| 7 | Mac | Nền "Hình đang chiếu" qua lớp xem trước sẵn có (không thêm display link), "Chỉ khung", đo CPU, bài hướng dẫn | Không |

Rủi ro chung: không sửa `RenderScene.swift`, `ShowState.swift`, `ShowCommand.swift` (cần thì dừng và hỏi); `docs/thuat-ngu.md` chỉ thêm dòng; theo `plans/do-ben/README.md` mục 5 (tệp nháp hỏng thì bỏ qua, ghi log; ghi đĩa ở nền).

Thử tay chi tiết từng PR ghi trong mô tả PR khi mở.

## 3. Quyết định cần Phuoc (đều có mặc định)

- **Q1. Công tắc "Live bật/tắt" và dải nháp.** **Phuoc chọn A 2026-12-15 ("Nháp mặc định, giữ nút Live").** Khuyến nghị A: một cơ chế, dải nháp là nơi báo và Áp dụng; công tắc Live là lối tắt của cài đặt "Sửa bài đang lên màn"; **mặc định đổi thành Live tắt cho bài đang chiếu** (an toàn: hội chúng không thấy chữ gõ dở). B: giữ mặc định Live bật. C: bỏ công tắc. Chặn PR M, PR 4.
- **Q2. Trình soạn cảnh: nháp cho mọi cảnh hay chỉ cảnh đang lên màn.** Mặc định A: chỉ cảnh đang lên màn mới nháp; cảnh khác tự lưu, nút "Lên LED". Khớp quyết định 12-03 "trình soạn chỉ soạn". Làm theo A ở PR 2.
- **Q3. Thẻ Màn hình nhắc trong trình soạn cảnh.** Mặc định giữ mờ như mẫu, làm cùng việc vùng riêng của màn nhắc.

## 4. Chưa kiểm

`shutdown()` có lưu bản đang giữ khi thoát hay không; lưu cảnh có tự dựng lại Cửa sổ phát và màn nhắc đang dùng chung cảnh hay không. Kiểm ở PR 1 và PR 2.
