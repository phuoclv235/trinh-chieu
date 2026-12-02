# TD.4 Hành động theo trang và Thao tác nhanh

**Model:** Opus 5.5 · **Nguồn:** ĐC1 (`docs/doi-chieu-tinh-nang.md` mục 4.1) · **Phụ thuộc:** TR.1, TR.2 PR 1, TD.5 PR 1 (hành động điều khiển đồng hồ); chạy nối tiếp vì sửa `ShowCommand.swift`, `ShowState.swift`, `CoreModel/Document/*` · **Ước lượng:** PR 1 lõi 3 ngày, PR 2 Mac 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac · **Chia PR:** hai PR. Là nền cho TD.6 (Vòng trước giờ nhóm) và TD.7 (Bảng bấm nhanh).

Một trang chiếu mang theo việc cần làm khi nó lên màn: đổi Cảnh đầu ra, đổi nền, phát nhạc, chạy đồng hồ, tự sang trang sau N giây. Một lần bấm làm đủ. Vì thứ tự chạy tự động giữa buổi nhóm dễ gây bất ngờ, đặc tả này đặt **an toàn lên trước tiện lợi**.

## 1. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Danh sách hành động gắn vào trang (`Slide.actions`), cộng "Thao tác nhanh" là chuỗi lệnh có tên dùng lại được** | Trường tuỳ chọn, tệp cũ không đổi; người soạn thấy hành động ngay trên thẻ trang; Thao tác nhanh dùng lại cho Bảng lệnh, Bảng bấm nhanh, remote | Hành động rải theo từng trang, khó nhìn toàn cảnh: cần dấu trên thẻ và bộ lọc "trang có hành động" |
| B. Danh sách cue riêng chạy song song với chương trình (kiểu QLab) | Mạnh, nhìn được toàn bộ dòng thời gian | Mô hình thứ hai bên cạnh chương trình buổi nhóm; quá nặng cho người trực tình nguyện; 10 ngày trở lên |
| C. Chỉ làm tự sang trang và lặp | 1,5 ngày, đủ cho Vòng trước giờ nhóm | Không đạt "một lần bấm làm đủ" của ĐC1; về sau vẫn phải đổi định dạng lần nữa |

**Chọn A.**

## 2. Quy tắc an toàn (bắt buộc)

1. Hành động chỉ chạy khi trang **lên màn** bằng `goLive`, `next`, `previous`; không chạy khi xem trước, khi sửa, khi khôi phục sau crash (TR.2).
2. Hành động **không chứa lệnh điều hướng** (`goLive`, `next`, `previous`, `loadPlan`, `selectItem`) và Thao tác nhanh không gọi Thao tác nhanh khác: không thể tạo vòng lặp. Tự sang trang là hẹn giờ riêng (mục 4), không phải lệnh trong danh sách.
3. Mỗi trang tối đa 16 hành động; mỗi Thao tác nhanh tối đa 32 lệnh. Vượt thì phần thừa bị bỏ khi đọc tệp, có cảnh báo.
4. Một hành động lỗi (media đã xoá, Cảnh đầu ra không còn) bị bỏ qua, các hành động khác vẫn chạy, có một cảnh báo ở màn điều khiển (cô lập lỗi).
5. **Luôn có lối chiếu "trần":** `⌥` bấm thẻ trang đưa trang lên mà không chạy hành động. Công tắc tổng "Chạy hành động theo trang" trong `ShowSettings`, mặc định bật, tắt bằng một lần bấm ở cột phải.
6. Bấm tay bất kỳ lệnh điều hướng nào đều **huỷ** hẹn giờ tự sang trang đang chờ. `F1` huỷ hẹn giờ.
7. Đóng băng: hẹn giờ tự sang trang tạm dừng, chạy tiếp phần còn lại khi bỏ đóng băng. Tập dượt: hành động chạy trong phạm vi tập dượt như lệnh bấm tay.
8. Thẻ trang có hành động mang dấu rõ (PR 2), di chuột hoặc mở ra thấy danh sách bằng lời.

## 3. Mô hình dữ liệu (tệp nguy hiểm, thay đổi cộng thêm)

```swift
// Slide.swift: trường tuỳ chọn, thiếu là rỗng; tệp cũ đọc như trước, không tăng schemaVersion
public var actions: [SlideAction]

public enum SlideAction: Sendable, Hashable, Codable {
    case setLook(OutputTarget, lookID: UUID)
    case clearLayer(LayerKind)
    case setLayerMedia(LayerKind, MediaID?)          // nền hoặc lớp phủ (T1.17)
    case playAudio(MediaID, loop: Bool)              // lớp Âm thanh (T1.18)
    case stopAudio(fade: Double)
    case setTimer(Int, TimerSetup)                   // TD.5
    case startTimer(Int)
    case pauseTimer(Int)
    case resetTimer(Int)
    case runMacro(UUID)
    case autoAdvance(after: Double, then: AdvanceTarget)   // giây, kẹp 1...3600; tối đa một cái mỗi trang
}
public enum AdvanceTarget: String, Sendable, Codable { case next, firstSlideOfItem }

// Tài liệu mới macros/<uuid>.json, DocumentKind.macro
public struct Macro: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String
    public var steps: [SlideAction]                  // không chứa .runMacro, .autoAdvance (bị bỏ khi đọc)
}
```

- `SlideAction` có `func command() -> ShowCommand?` ánh xạ sang lệnh sẵn có; `SlideAction` là kiểu riêng (không nhúng thẳng `ShowCommand`) để danh sách cho phép là danh sách đóng, đúng quy tắc 2.
- Giải mã khoan dung: `type` lạ (do bản Hệ thống mới hơn ghi) bị bỏ qua từng phần tử, không làm hỏng cả trang; có test.
- `docs/dinh-dang-tep.md`: mục "Hành động theo trang" và "Thao tác nhanh"; quy ước `DocumentMigration` cho thay đổi cộng thêm (không cần bước chuyển đổi; ghi rõ lý do).
- `LibraryStore`: đọc, ghi, xoá vào thùng rác cho `macros/`, như `looks/` và `plan-templates/`.

## 4. Lệnh và trạng thái (tệp nguy hiểm)

```swift
// ShowCommand
case goLive(LiveSource, slideIndex: Int, runActions: Bool = true)   // thêm trường tuỳ chọn; JSON cũ không có thì true
case runMacro(UUID)
case setAutoAdvancePaused(Bool)
case cancelAutoAdvance

// ShowState
public var autoAdvance: AutoAdvanceState?     // nil: không có hẹn giờ
public struct AutoAdvanceState: Sendable, Hashable, Codable {
    public var slideID: UUID                  // trang đã đặt hẹn giờ; trang khác lên màn thì hẹn giờ mất
    public var dueAt: Date?                   // nil khi đang tạm dừng
    public var remaining: Double              // giây còn lại lúc tạm dừng
    public var then: AdvanceTarget
}

// ShowSettings
public var runSlideActions: Bool = true
```

- `ShowController`: sau khi một trang lên màn và cảnh đã được giao, chạy lần lượt `actions` của trang đó qua đúng đường `send` nội bộ (cùng kiểm tra Khoá, Đóng băng, Tập dượt như lệnh bấm tay), gộp thành **một** lần dựng cảnh cuối để không nháy hình. Nhật ký buổi nhóm ghi mỗi hành động với nguồn "theo trang".
- `tick`: tới `dueAt` thì thực hiện `next` hoặc về trang đầu của mục; trang đích có hành động thì hành động của nó chạy (đây là cách vòng lặp thông báo hoạt động). Ở cuối chương trình với `.next`: hẹn giờ mất, không làm gì.
- Hẹn giờ không dồn: máy ngủ hoặc nghẽn quá lâu thì chỉ sang **một** trang khi tỉnh lại.
- `ShowSnapshot` (TR.2): `autoAdvance` khôi phục ở trạng thái tạm dừng; thêm các lệnh mới vào bộ sinh lệnh của TR.1.
- `next`, `previous` bấm tay luôn chạy hành động của trang đích (trừ khi công tắc tổng tắt).

## 5. PR 1 (Linux): test và tiêu chí

- Tệp cũ không có `actions` đọc và ghi lại y nguyên; khứ hồi mọi `SlideAction`; phần tử lạ bị bỏ từng cái; cắt còn 16 và 32.
- Thứ tự chạy; một hành động lỗi không chặn cái sau; đúng một lần xuất cảnh cho cả chuỗi (đếm lời gọi `sink`).
- `runActions: false` và công tắc tổng tắt: không hành động nào chạy, hẹn giờ không đặt.
- Tự sang trang: tới hạn thì sang; bấm tay huỷ; `F1` huỷ; đóng băng dừng và chạy tiếp đúng phần còn lại; `firstSlideOfItem` lặp ba vòng đúng thứ tự, bỏ qua trang `enabled == false`; cuối chương trình; đồng hồ nhảy 10 phút chỉ sang một trang.
- Thao tác nhanh: chạy, không lồng nhau (tệp cố ý chứa `runMacro` trong `Macro` bị bỏ), macro đã xoá cho cảnh báo.
- Bộ thử lệnh ngẫu nhiên với thư viện mẫu có trang mang hành động và hẹn giờ 1 giây: 20 hạt giống không sập, không vòng lặp vô hạn (mỗi `send` và mỗi `tick` kết thúc trong số bước có trần; test đặt trần 100 lệnh nội bộ cho một lần `send`).
- Ảnh chụp cảnh hiện có không đổi; độ phủ `CoreModel/Show` không dưới 90.
- `docs/thuat-ngu.md`: "Hành động theo trang | `SlideAction`", "Tự sang trang | `AutoAdvanceState`" ("Thao tác nhanh | `Macro`" đã có). `.changes/td4-loi-hanh-dong-theo-trang.md` (`minor`).

## 6. PR 2 (Mac): giao diện (cần mẫu `design/` được Phuoc duyệt)

- Trình soạn: mục "Hành động" trong bảng thuộc tính của trang; thêm bằng danh sách chọn có lời tiếng Việt ("Đổi Cảnh đầu ra của Màn LED thành…", "Tự sang trang sau … giây"); kéo đổi thứ tự.
- Chế độ Trực tiếp: dấu trên thẻ trang; vòng đếm quanh thẻ đang hẹn giờ kèm số giây còn lại; nút "Tạm dừng tự chạy" và công tắc tổng ở cột phải; `⌥` bấm chiếu trần.
- Quản lý Thao tác nhanh: tạo, đổi tên, xoá; xuất hiện trong Bảng lệnh `⌘K`.

### Danh sách thử tay trên Mac

1. Gắn "Đổi nền thành video A" và "Phát nhạc B" vào trang 1 của một bài: bấm trang 1, cả hai chạy trong một lần bấm, hình không nháy.
2. `⌥` bấm cùng trang: chỉ chữ lên, nền và nhạc không đổi.
3. Ba trang thông báo, mỗi trang "Tự sang trang sau 5 giây", trang cuối "về trang đầu của mục": lặp đều; vòng đếm hiện trên thẻ.
4. Đang lặp, bấm một trang khác bằng tay: vòng lặp dừng tại đó (trang đó không có hẹn giờ).
5. Đang lặp, bật Đóng băng 10 giây rồi tắt: tiếp tục đúng phần còn lại.
6. Xoá video A khỏi thư viện rồi bấm trang 1: nhạc vẫn phát, có cảnh báo về video, không treo.
7. Tắt công tắc tổng: bấm trang 1 chỉ lên chữ.
8. `F1` khi đang lặp: màn trống, không tự sang trang nữa.
9. Buộc thoát khi đang lặp, mở lại: đúng trang, hẹn giờ ở trạng thái tạm dừng.

## 7. Không làm trong task này

Hành động theo mục chương trình (nhạc của mục đã có ở T1.18), hành động khi **rời** trang, điều kiện ("nếu… thì…"), gửi MIDI, OSC, HTTP ra ngoài (giai đoạn 5), Vòng trước giờ nhóm (TD.6), lưới Bảng bấm nhanh (TD.7).
