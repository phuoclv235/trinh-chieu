# TD.9 Hành động theo mục (cue của tiết mục)

**Trạng thái:** Phuoc chọn **B. Làm thẳng Bảng hành động đầy đủ** (thẻ, 2026-12-15); PR 1 lõi mở được ngay, giao diện chờ mẫu được duyệt · **Model:** đặc tả Fable 5.2; code Opus 5.5 · **Nguồn:** Phuoc 2026-12-15 "Cho phép cue slide với background, cue tiết mục với bố cục LED, với nhạc, các loại cue cần thiết để tiết mục mượt" · **Phụ thuộc:** TD.4 (xong), T1.18 (lõi xong), T1.23 (xong), TD.8 lõi (xong) · **Tệp nguy hiểm:** `CoreModel/Document/ServicePlan.swift`, `SlideAction.swift`, `docs/thuat-ngu.md` (thay đổi cộng thêm, không cần migration)

Mục tiêu: người trực bấm **một lần** vào tiết mục (hoặc một trang) là LED đổi bố cục, nền, nhạc, đồng hồ cùng lúc, không nháy; rời tiết mục thì mọi thứ trở về gọn gàng. Chữ "cue" của Phuoc trong Hệ thống gọi là **Hành động** (đã có "Hành động theo trang"); Bảng lệnh `⌘K` nhận cả từ "cue".

## 1. Hiện trạng (đối chiếu mã ở `main`, 2026-12-15)

| Phuoc cần | Đã có | Còn thiếu |
| --- | --- | --- |
| Cue trang với nền | `SlideAction.setLayerMedia(.background, …)`; thêm ở trình soạn, mục Hành động của trang (TD.4 PR 2, #227, đã phát hành từ 0.9.9) | Chỉ gắn được trong trình soạn, phải mở từng trang; không gắn được ngay ở màn Trực tiếp; gắn cho cả bài phải lặp lại ở trang đầu |
| Cue tiết mục với bố cục LED | `lookID` của mục, chuột phải mục › "Cảnh khi vào mục" (#134) | Chỉ đổi Màn LED; không đặt được Màn hình nhắc và hình gửi Zoom; rời mục không trả cảnh cũ; dòng mục không có dấu cho biết mục có cue |
| Cue tiết mục với nhạc | Lõi `PlanItemAudio` (tự phát, lặp, rời mục thì mờ dần) từ T1.18 PR 1 | **Chưa có ô chọn nhạc trên giao diện** (việc dở của T1.18) |
| Các cue khác | Theo trang: xoá lớp, Clip, Lớp phủ, đồng hồ, Thao tác nhanh, tự sang trang | Theo mục: không có nền, lớp phủ, đồng hồ, Thao tác nhanh. Chưa có ở cả hai: đưa Zoom lên hoặc hạ xuống, bật tắt phụ đề dịch, thông báo màn nhắc, tắt tiếng media |

Kết luận: động cơ chạy hành động đã chắc (một lần dựng cảnh, cô lập lỗi, `⌥` chiếu trần, công tắc tổng). Thiếu là **cấp mục**, **vài loại hành động**, và **cách gắn nhanh, nhìn thấy được**.

## 2. Các loại hành động cần cho một tiết mục mượt

| Nhóm | Hành động | Theo trang | Theo mục | Ghi chú |
| --- | --- | --- | --- | --- |
| Bố cục | Đổi Cảnh đầu ra của Màn LED, Màn hình nhắc, hình gửi Zoom | có | LED có; hai đầu ra kia **mới** | |
| Hình | Đổi Nền, phát Clip, bật Lớp phủ, xoá một lớp | có | **mới** | Thẻ media theo ngăn của T1.23 |
| Nhạc | Phát một lần, phát lặp, dừng mờ dần | có | lõi có, **giao diện mới** | |
| Đồng hồ | Đếm ngược theo thời lượng mục, chạy, dừng, đặt lại | có | **mới** | "Đếm ngược bằng thời lượng dự kiến của mục" là lựa chọn một chạm |
| Zoom | Đưa Zoom lên LED, hạ Zoom | **mới** | **mới** | Ánh xạ `setInputLive`; thứ tự lớp giữ nguyên (trên nền, dưới chữ) |
| Phụ đề dịch | Hiện, ẩn phụ đề trên một đầu ra | **mới** | **mới** | Ánh xạ `setCaptionsVisible`; không tự bật, tắt phiên dịch (tốn tiền API) |
| Màn nhắc | Hiện thông báo cho người trên sân khấu, xoá thông báo | **mới** | **mới** | Ánh xạ `setStageMessage`, tối đa 120 ký tự |
| Tiếng | Tắt, mở tiếng media | **mới** | **mới** | Ánh xạ `setMediaMuted` |
| Chuỗi | Chạy một Thao tác nhanh | có | **mới** | |
| Tự chạy | Tự sang trang; mục tự sang mục kế khi tới giờ | có | có (`atPlannedStart`) | Không đổi |
| Để sau | Đèn (mảng TL), gọi snapshot bàn trộn Wing bằng MIDI hoặc OSC, gửi lệnh ra thiết bị khác | | | Giai đoạn 5; kiểu hành động lạ đã được bỏ qua khoan dung nên thêm sau không vỡ tệp |

## 3. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Hai bước. Bước 1 bản nhanh: menu chuột phải của mục thêm "Nhạc khi vào mục", "Nền khi vào mục", "Cảnh màn nhắc", "Cảnh gửi Zoom", dấu cue trên dòng mục. Bước 2 "Bảng hành động của mục" đầy đủ theo mẫu được duyệt, kéo thả, hành động khi rời mục, các loại mới | Dùng được sớm (khoảng 2 ngày) đúng ba thứ Phuoc gọi tên; bước 1 theo đúng mẫu menu "Cảnh khi vào mục" đã có nên không cần mẫu mới; dữ liệu bước 1 chính là dữ liệu bước 2, không làm lại lõi | Menu chuột phải dài thêm bốn dòng trong lúc chờ bước 2; phần giao diện menu sẽ được thay bằng bảng |
| **B. Làm thẳng Bảng hành động đầy đủ (Phuoc chọn 2026-12-15)** | Một giao diện, không có bản tạm | Chờ dựng mẫu và duyệt rồi mới có gì dùng (khoảng 5 đến 6 ngày); đang xếp sau trình soạn bố cục LED |
| C. Chỉ bản nhanh | Rẻ nhất | Không có kéo thả, không trả lại khi rời mục, không có Zoom, phụ đề, đồng hồ theo mục: chưa đạt "tiết mục mượt" |
| D. Danh sách cue riêng kiểu QLab | Nhìn toàn bộ dòng thời gian | Đã loại ở TD.4: mô hình thứ hai song song chương trình, quá nặng cho người trực tình nguyện |

## 4. Mô hình dữ liệu (cộng thêm, tệp cũ đọc và ghi lại y nguyên)

```swift
// ServicePlan.swift: ba kiểu mục có nội dung (presentation, scripture, media)
public var entryActions: [SlideAction]      // thiếu là rỗng; tối đa 16; không chứa .autoAdvance (bỏ khi đọc)
public var restoreOnLeave: Bool?            // nil coi như true với mục có entryActions

// SlideAction.swift: kiểu mới, khoá "type" mới; bản cũ gặp thì bỏ qua từng phần tử (đã có test khoan dung)
case setInputLive(InputSourceID, Bool)
case setCaptionsVisible(OutputTarget, Bool)
case setStageMessage(String?)
case setMediaMuted(Bool)
case startItemCountdown(Int)                // khe đồng hồ; số giây lấy từ plannedDuration của mục, không có thì bỏ qua
```

- `lookID` và `audio` của mục **giữ nguyên** (không chuyển đổi tệp). Thứ tự khi vào mục: `lookID`, `audio`, rồi `entryActions`, rồi hành động của trang đầu. Cái sau thắng cái trước; trang vẫn thắng mục như hiện nay.
- **Trả lại khi rời mục** (`restoreOnLeave`): lúc vào mục, bộ điều khiển ghi lại giá trị cũ của đúng những thứ mục đã đổi (Cảnh từng đầu ra, media từng lớp, Zoom, phụ đề, thông báo, tắt tiếng). Rời mục sang mục khác thì trả các giá trị đó **trừ** thứ người trực đã tự tay đổi trong lúc mục đang chiếu (tay người thắng máy) và thứ mục kế tự đặt. Nhạc của mục vẫn mờ dần như T1.18. Đồng hồ không trả. Bản ghi nằm trong `ShowState` để khôi phục sau crash (TR.2) và không chạy lại hành động khi khôi phục.
- `lookID` cũ không có `restoreOnLeave` trong tệp: giữ hành vi hiện nay (không trả) để chương trình đã soạn không đổi cách chạy.
- An toàn kế thừa nguyên TD.4 mục 2: chỉ chạy khi mục lên màn thật; không lệnh điều hướng; một hành động hỏng bị bỏ qua, có cảnh báo nhẹ, phần còn lại vẫn chạy; `⌥` bấm là chiếu trần; công tắc tổng "Chạy hành động" tắt được cả hai cấp; Tập dượt không đụng đầu ra; mọi thứ gộp thành **một** lần dựng cảnh.
- Kiểm tra trước buổi nhóm (TD.8): thêm quét `entryActions` trỏ tới media, Cảnh, nguồn, Thao tác nhanh đã mất.

## 5. Giao diện

Phuoc chọn B nên không làm bản tạm qua menu chuột phải; dòng "Cảnh khi vào mục" hiện có giữ tới khi bảng thay nó.

**Bảng đầy đủ (cần mẫu `design/service-flow.html?state=item-actions` được Phuoc duyệt):**
- Dòng mục hiện dấu nhỏ cho từng loại đã gắn (bố cục, nền, nhạc…); di chuột đọc bằng lời: "Vào mục: Màn LED đổi sang Cảnh Thánh ca, nền Sóng xanh, phát nhạc dạo (lặp)".
- Bảng "Hành động của mục" mở từ dấu trên dòng mục hoặc chuột phải mục; có sẵn ba dòng hay dùng (Cảnh từng đầu ra, Nền, Nhạc kèm Tự phát và Lặp) rồi tới "Thêm hành động"; hai phần "Khi vào mục" và "Khi rời mục" (công tắc "Trả lại như trước"), dùng lại `SlideActionAddMenu`.
- **Kéo thả ở màn Trực tiếp:** kéo thẻ Nền, Clip, Lớp phủ, Âm thanh hoặc thẻ Cảnh thả lên dòng mục hay lên thẻ trang là tạo hành động đúng loại; Hoàn tác được; khi Khoá thì không nhận.
- Ô "Sắp đổi" cạnh mục kế tiếp: liệt kê bằng lời những gì sẽ đổi khi bấm, để người trực không bị bất ngờ.
- Thẻ Cảnh và thẻ media: chuột phải › "Gắn vào mục đang chọn".

## 6. Chia PR

| PR | Việc | Chạy | Model | Ước lượng |
| --- | --- | --- | --- | --- |
| 1 | Lõi: `entryActions` (đọc, ghi, chạy khi vào mục), Cảnh cho ba đầu ra, năm kiểu hành động mới, `restoreOnLeave` và bản ghi trả lại trong `ShowState`, khôi phục TR.2, quét TD.8, `docs/dinh-dang-tep.md`, `docs/thuat-ngu.md` | Linux | Opus 5.5 | 3 ngày |
| M | Mẫu `design/service-flow.html?state=item-actions`: bảng, dấu trên dòng mục, kéo thả, ô "Sắp đổi" (1280, 1512, 1920, tối). Chạy song song PR 1 | Linux | Sonnet 5.5 | 0,5 ngày, rồi chờ Phuoc duyệt |
| 2 | Mac: bảng, ô chọn nhạc (đóng việc dở T1.18), dấu, kéo thả, "Sắp đổi" | Mac | Opus 5.5 | 3 ngày, sau PR 1 và sau khi mẫu được duyệt |

**Test bắt buộc (PR 1):** tệp cũ khứ hồi y nguyên; kiểu lạ bị bỏ từng phần tử; thứ tự mục rồi trang; một lần xuất cảnh cho cả chuỗi; media, Cảnh, nguồn đã xoá không chặn phần còn lại; trả lại đúng khi rời mục, không trả thứ người trực đã đổi tay, không trả thứ mục kế tự đặt; đi lùi về mục trước; Đóng băng, Tập dượt, Khoá; khôi phục sau crash không chạy lại; bộ thử lệnh ngẫu nhiên 20 hạt giống.

**Thử tay trên Mac (PR 2):** 1) gắn Cảnh, nền, nhạc cho một bài rồi bấm trang đầu: ba thứ đổi cùng lúc, không nháy; 2) `⌥` bấm: chỉ chữ lên; 3) sang mục kế: nhạc mờ dần; 4) xoá tệp nhạc rồi vào mục: hình vẫn đổi, có cảnh báo nhẹ, không treo; 5) rút màn LED rồi cắm lại giữa mục: đúng cảnh; 6) bản xem trước LED giống hệt LED trong cả quá trình; 7) dấu trên dòng mục và câu đọc bằng lời đúng; 8) Khoá: menu mờ, hành động vẫn chạy.

## 7. Giả định tôi tự chọn (đổi được)

1. Trên giao diện gọi là "Hành động", không thêm từ "cue" (một khái niệm một tên).
2. Mục có hành động thì mặc định **trả lại** khi rời mục; mục cũ chỉ có "Cảnh khi vào mục" giữ cách chạy hiện nay.
3. Phụ đề dịch: hành động chỉ hiện, ẩn; không tự bật phiên dịch.
4. Đèn và snapshot bàn trộn Wing để giai đoạn 5.
