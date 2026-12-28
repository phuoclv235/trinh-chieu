# TE.1 Hiệu ứng chữ khi đổi trang và TV.6 Mờ phông camera

Đặc tả 2026-12-22. Nguồn: hai đề xuất khi đối chiếu tính năng với ProPresenter và Resolume (20/12); Phuoc 2026-12-22 "Chạy hết tốc lực để hoàn chỉnh app". Mẫu: `design/text-motion.html` (chạy được chuyển động, cũng là bản đặc tả nhịp). **Phần giao diện và hình ra màn chờ Phuoc duyệt mẫu**; lõi ở mục 3.1 và 4.1 không phụ thuộc mẫu nên làm trước.

## 1. Kết luận

- **TE.1 (khuyến nghị phương án A):** thêm "Hiệu ứng chữ" cho lớp Trang chiếu khi đổi trang: Nổi từng dòng, Nhoè rõ, Quét sáng, cạnh Mờ chéo đang có. Chọn ở Mẫu trình bày; ô "Mẫu chữ khi chiếu" ở Trực tiếp ghi đè được cả buổi. Hiệu ứng chạy theo **dòng**, dòng tách từ chính ảnh chữ đã dựng, nên không đổi bộ dựng chữ.
- **TV.6 (khuyến nghị phương án A):** thêm kiểu "Làm mờ" cạnh "Bỏ phông" của Tách nền (TV.5): dùng lại bộ tách người Vision, bộ điều tiết, mặt nạ; chỉ thêm một lượt làm mờ camera và một cách trộn.
- Cả hai giữ hai quy tắc: **xem trước giống hệt LED** (mọi thứ vẽ trong vòng Metal, không có lớp Core Animation riêng) và **không tăng tải lúc đứng yên** (hiệu ứng chữ chỉ vẽ trong lúc chuyển, tối đa khoảng 1,4 giây; mờ phông chỉ tốn khi camera đã bật tách người, vốn đã vẽ mỗi khung).

## 2. Phương án

### TE.1 Hiệu ứng chữ

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Ba kiểu theo dòng (khuyến nghị)** | Tách dòng từ ảnh chữ (hàng có mực), không đụng Core Text; dùng lại khung `LayerMotion` của Đếm ngược LED và `LayerBlurrer`; tiết chế, hợp thờ phượng; lõi kiểm được trên Linux | Không có kiểu từng từ |
| B. A + Hiện từng từ | Đẹp cho câu gốc, đọc Kinh Thánh chậm | `TextRasterizer` phải trả khung từng từ (Core Text), thêm một PR Mac; trang dài chờ lâu, dễ phân tâm khi hát |
| C. Chỉ hiệu ứng cả khối | Ít việc nhất | Gần như Mờ chéo đổi tên, không có cảm giác chữ dẫn mắt |

### TV.6 Mờ phông camera

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Mờ phông bằng bộ tách người có sẵn (khuyến nghị)** | Lõi TV.5 đã có (mặt nạ, `CutoutGovernor`, `OutputPressure`); áp theo từng vùng camera nên Zoom mờ, LED nét được; máy bận thì lùi về camera nguyên phông | Viền tóc, micro còn chờ đoạn quay FX30 thật để chấm |
| B. Hiệu ứng Chân dung của macOS (Trung tâm điều khiển › Hiệu ứng video) | Gần như không code | App không bật tắt được; áp cho mọi chỗ dùng camera (cả LED, ghi hình); card thu HDMI có được hỗ trợ không: Cần xác nhận |
| C. A + thay phông bằng ảnh, video | Nhận diện Hội Thánh | Lỗi viền lộ rõ hơn mờ; thêm chọn media, thêm lượt giải mã; nên làm sau khi A chạy thật |

Không làm (cố ý): hiệu ứng chạy liên tục khi trang đứng yên (chữ "thở", lấp lánh): bắt máy vẽ mỗi khung suốt bài hát và dễ làm phân tâm.

## 3. TE.1 Hiệu ứng chữ

### 3.1 Lõi (Linux, PR 1, không chờ mẫu)

Kiểu mới trong `CoreModel/Render/TextMotion.swift` (tệp mới):

```swift
public struct TextMotion: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Hashable, Codable, CaseIterable {
        case rise    // Nổi từng dòng
        case focus   // Nhoè rõ
        case sweep   // Quét sáng
    }
    public enum Pace: String, Sendable, Hashable, Codable, CaseIterable { case quick, normal, slow }
    public var kind: Kind
    public var pace: Pace          // nhân thời lượng 0,75 / 1 / 1,35
}
```

- Giải mã khoan dung: `kind` lạ đọc thành `.rise` (kiểu gần nhất, bản sau thêm kiểu không làm hỏng mẫu, cảnh ở bản cũ); `pace` lạ thành `.normal`. (PR 1 chốt `.rise` thay cho `nil` để mẫu có hiệu ứng vẫn có hiệu ứng.)
- `Theme.textMotion: TextMotion?` (tệp nguy hiểm `Document/Theme.swift`): trường tuỳ chọn, `nil` không ghi ra JSON, tệp cũ đọc giống từng byte, **không tăng `schemaVersion`, không cần migration**. `nil` = chỉ Mờ chéo như cũ.
- `RenderLayer.textMotion: TextMotion?` (tệp nguy hiểm `Render/RenderScene.swift`): chỉ đặt trên lớp `.slide`; không ghi khi `nil`. Máy con bản cũ bỏ qua khoá này nên vẫn Mờ chéo (an toàn).
- `SceneResolver`: lớp `.slide` (cả cảnh thường và cảnh theo Cảnh đầu ra) mang `theme.textMotion` của mẫu đang dùng cho trang đó. Kinh Thánh và lời bài hát cùng theo mẫu. Lớp chữ của Đếm ngược, phụ đề, lời nhắn không mang.
- Ghi đè cả buổi: `TextMotionChoice` (`.theme` theo mẫu, `.off`, `.kind(TextMotion)`), hàm thuần `Theme.applying(_ choice:)`. App giữ lựa chọn cạnh `AppSettings.liveTextChoice` (theo máy, giống Mẫu chữ khi chiếu) và áp trong `LibraryContentProvider.theme(_:)`.
- Hình gửi Zoom: `AppSettings.broadcastTextMotion` `.sameAsLED` (mặc định) hoặc `.dissolveOnly`; lõi có hàm thuần bỏ `textMotion` khỏi cảnh vai `broadcast`.

Phép tính thuần (tệp mới `Render/TextMotionPose.swift`), mọi nhịp lấy từ mẫu đã dựng:

| Kiểu | Mỗi dòng | Dòng sau trễ | Dáng ở tiến độ e (đã qua đường cong) |
| --- | --- | --- | --- |
| rise | 0,5 s | 0,08 s | độ đục e, dời xuống (1 − e) × 0,45 em |
| focus | 0,6 s | 0,07 s | độ đục min(1, p × 1,7) (p chưa qua đường cong), nhoè (1 − e) × 0,5 em |
| sweep | 0,7 s | 0,12 s | mép mặt nạ từ −25% tới 100% bề ngang dòng, mép mềm 25% |

- Đường cong `cubic-bezier(0.2, 0.8, 0.2, 1)` (chung với `LayerMotion`). "em" = chiều cao dải dòng.
- Trang cũ (đổi 2026-12-28, Phuoc chọn A "Ra theo dòng, nối nhau", mẫu `design/text-motion-out.html`): từng dòng ra cùng kiểu với lượt vào. Mỗi dòng 0,32 s (Nổi: đi tiếp lên), 0,36 s (Nhoè: tan ra), 0,40 s (Quét: cuốn đi từ trái sang phải), so le 0,05 s, tổng so le không quá 0,15 s, nhân theo Nhịp. Trang mới bắt đầu khi dòng đầu của trang cũ đi được 80%; không có trang cũ thì vào ngay. Đổi trang khi trang trước còn đang vào: dòng chưa vào không bật sáng. Xoá chữ (F3) ra theo kiểu của trang, dài đúng thời lượng mờ khi xoá lớp (mặc định 0,8 s); ⇧F3 cắt ngay. Trước đó: cả khối mờ ra 0,2 s, trang mới sau 0,1 s. Đổi sang trang trống thì không có lượt vào.
- `TextMotionPose.duration(kind, lines:, pace:)` và `pose(kind, line:, of:, elapsed:, pace:) -> TextLinePose(offsetY, opacity, blur, sweepEdge?)`.
- **Bấm nhanh:** lần bấm cách lần trước dưới 0,25 s thì trang đang chạy nhảy về dáng cuối và trang cũ biến ngay; trang mới vẫn chạy đủ (`TextMotionBurst.shouldSnap(previous:now:)`). Người trực không bao giờ phải chờ hiệu ứng.
- **Tách dòng:** `TextLineBands.detect(rowInk: [UInt8], minGap:) -> [ClosedRange<Int>]`: các dải hàng có mực (alpha > 8) cách nhau ít nhất `minGap` hàng trống (mặc định 6% chiều cao dòng ước theo cỡ chữ) là một dòng; dải mảnh hơn 1/4 dòng thì gộp vào dòng gần nhất (dấu, gạch dưới). Không tách được (một dải) thì cả khối chạy như một dòng. Tối đa 12 dải, dư thì gộp đều.
- Test: tệp cũ, mẫu cũ giống từng byte; khoá lạ; đường cong; tổng thời lượng; bấm nhanh; tách dòng có dấu tiếng Việt chồng (ảnh giả có dải dấu mảnh), song ngữ có khoảng trống lớn, một dòng, không có mực.

### 3.2 Bộ dựng hình (Mac, PR 2, sau khi duyệt mẫu)

- `TextRenderer` khi tạo texture chữ thì tính luôn `rowInk` (đã có `BGRABitmap.inkRows`), giữ `TextLineBands` cạnh texture trong `TextureCache` (tính một lần mỗi trang, không mỗi khung).
- `LayerSlot` lớp `.slide`: cảnh mới có `textMotion` thì lượt vào chạy theo `TextMotionPose` thay cho hoà tan; nền và lớp khác vẫn theo `scene.transition`.
- `LayerCompositor`: vẽ texture chữ thành N dải ngang (mỗi dải một quad với toạ độ uv của dải), mỗi dải một dáng. `focus` dùng `LayerBlurrer` ở một phần tư độ phân giải cho từng dải đang nhoè (chỉ trong lúc chuyển; dải đã nét vẽ thẳng). `sweep` thêm hệ số mặt nạ ngang trong `Compose.metal` (một hàm `smoothstep` theo x của dải).
- `compositor.isAnimating` đúng trong lúc có dải chưa xong, nên vòng dựng hình tự về đứng yên khi xong (đã có ở `RenderLoop`).
- Bản xem trước và mọi đầu ra dùng cùng cảnh, cùng đồng hồ: giống hệt LED.
- Độ bền: thiếu bands hay texture chưa sẵn thì vẽ Mờ chéo; không chặn luồng chính.

### 3.3 Giao diện (Mac, PR 3, theo mẫu đã duyệt)

- Sửa mẫu › thẻ Chữ: hàng "Hiệu ứng chữ" (Không, Nổi từng dòng, Nhoè rõ, Quét sáng) và "Nhịp" (Nhanh, Vừa, Chậm); ô thử chữ trong cửa sổ Sửa mẫu chạy hiệu ứng khi đổi.
- Trực tiếp, dưới khung LED, cạnh "Mẫu chữ khi chiếu": "Hiệu ứng chữ: Theo mẫu / Tắt / từng kiểu". ⌘K "Hiệu ứng chữ: …". Lệnh không đi qua remote web (đổi cả buổi).
- Cài đặt › Trực tiếp: "Hiệu ứng trên hình gửi Zoom" (Giống LED, Chỉ Mờ chéo).
- Mẫu "Lời bài hát" dựng sẵn mới tạo có Nổi từng dòng, Vừa; mẫu đã có của thư viện **không tự đổi**.
- Bài trợ giúp ngắn.

## 4. TV.6 Mờ phông camera

### 4.1 Lõi (Linux, PR 1, cùng PR với TE.1 PR 1)

- `InputCutout` thêm `case blur` ("Làm mờ"). Giải mã sẵn khoan dung (giá trị lạ thành `nil`): máy con, bản cũ vẽ camera nguyên khung.
- `BackdropBlur` (`light`, `medium`, `strong`), bán kính Gauss ở khung cao 1080: 12, 24, 40 điểm ảnh, kèm tối nền 0,85. Số chốt lại khi có đoạn quay FX30.
- `LookRegion.backdropBlur: BackdropBlur?` (tệp nguy hiểm `OutputLook.swift`) và `InputRef.backdropBlur: BackdropBlur?` (`RenderScene.swift`): tuỳ chọn, không ghi khi `nil`; `nil` với `cutout == .blur` nghĩa là `.medium`. `repaired()` bỏ khi vùng không phải camera hoặc `cutout != .blur`.
- `SceneResolver+Camera`: như TV.5, chỉ mang `cutout`, `backdropBlur` khi camera của máy cho phép (`allowsCutout`); khoá nội dung tính cả mức mờ.
- Khác `person`: mục `.input` có `cutout == .blur` **vẫn đục** (`LookEditing.isOpaque`, phép che vùng đếm như camera thường).
- `CutoutGovernor`, `OutputPressure` giữ nguyên, áp chung: máy bận thì camera nguyên phông, chuyển mềm 0,3 s, cảnh báo nhẹ ở màn điều khiển "Máy đang bận: camera tạm hiện nguyên phông".
- Lệnh: `ShowCommand` không đổi. Bật tắt nhanh ở Gửi đi là sửa bố cục vai `broadcast` qua `LookEditing.setBackdrop(_:of:)` (hàm thuần mới), có hoàn tác.
- Test: tệp cũ giống từng byte; giá trị lạ; `repaired()`; cảnh có và không có quyền tách; isOpaque; khoá nội dung đổi khi đổi mức.

### 4.2 Bộ dựng hình (Mac, PR 2, có thể làm trước mẫu vì không có giao diện)

- `LayerCompositor.drawInput` khi `cutout == .blur` và có mặt nạ: (1) chép khung camera vào `LayerBlurrer` một phần tư cỡ, làm mờ theo mức, vẽ đầy vùng với tối 0,85; (2) vẽ camera nét qua đường mặt nạ đang có của TV.5 (`source_matte_fragment`) với độ mạnh mặt nạ. Không có mặt nạ (bị điều tiết, chưa có khung) thì chỉ vẽ camera nét.
- Đo trên Mac mini M4: thêm dưới 1 ms mỗi khung 1080p là đạt; ghi vào đặc tả TV.5 mục đo.

### 4.3 Giao diện (Mac, PR 3, theo mẫu đã duyệt)

- Trình soạn Cảnh đầu ra, vùng Camera: công tắc "Tách nền" thành ô "Phông camera" (Giữ nguyên, Làm mờ, Bỏ phông) và "Độ mờ" (Nhẹ, Vừa, Mạnh) khi chọn Làm mờ. Camera chưa cho phép tách thì ô mờ, có liên kết "Cho phép ở Nguồn vào".
- Ô Zoom › hàng Gửi đi: nút "Phông camera" bật tắt Mờ cho bố cục đang gửi (chỉ hiện khi bố cục có camera); ⌘K "Mờ phông camera".
- Bố cục gửi đi dựng sẵn "Camera, chữ dải dưới" và "Chỉ camera": **không tự bật** mờ (camera phải được cho phép tách trước).

## 5. Thứ tự và phụ thuộc

| PR | Nội dung | Máy | Chờ |
| --- | --- | --- | --- |
| 1 | Lõi TE.1 + TV.6 (mục 3.1, 4.1) | Linux | Không |
| 2 | Bộ dựng mờ phông (4.2) | Mac | PR 1 |
| 3 | Bộ dựng hiệu ứng chữ (3.2) | Mac | PR 1, Phuoc duyệt mẫu (nhịp có thể đổi) |
| 4 | Giao diện hai tính năng (3.3, 4.3) | Mac | PR 2, 3, Phuoc duyệt mẫu |

PR 1 sửa ba tệp nguy hiểm (`Theme.swift`, `RenderScene.swift`, `OutputLook.swift`), chỉ thêm trường tuỳ chọn: chạy nối tiếp với thread khác đang sửa cùng tệp.

## 6. Thử tay (PR 3, 4)

1. Mẫu "Lời bài hát" chọn Nổi từng dòng; chiếu một bài song ngữ: từng dòng nổi lần lượt, bản xem trước giống LED.
2. Bấm Trang kế liên tiếp thật nhanh 5 lần: không chờ, không chồng chữ.
3. Đồng hồ khung/giây ở thanh công cụ về "Đứng yên" sau khoảng 1 giây kể từ lần bấm cuối.
4. Nhoè rõ trên trang 4 dòng 4K khi Zoom đang chạy: không rớt khung LED (đèn khung xanh).
5. Ô "Hiệu ứng chữ: Tắt" ở Trực tiếp: mọi bài về Mờ chéo; bật lại theo mẫu.
6. F3 xoá chữ: chữ ra theo kiểu của trang trong 0,8 s (theo Cài đặt); ⇧F3 mất ngay.
7. Bố cục gửi đi có camera đã cho phép tách: bấm "Phông camera" ở Gửi đi: phông nhoè, người nét; LED (không mờ) vẫn nét.
8. Bật máy bận giả (mở thêm hai video 4K): camera về nguyên phông mềm, có cảnh báo; rảnh thì mờ lại.
9. Rút camera giữa lúc mờ: lớp camera giữ khung cuối như cũ, phần còn lại không ảnh hưởng.

## 7. Cần xác nhận

- Phương án TE.1 (A/B/C) và TV.6 (A/B/C): đang theo A.
- Nhịp các kiểu chữ trong mẫu có vừa mắt trên LED 3 m không (đổi số chỉ là sửa bảng mục 3.1).
- Mức mờ Nhẹ/Vừa/Mạnh: chốt khi có đoạn quay FX30 2 phút (việc đã chờ ở TV.5).
