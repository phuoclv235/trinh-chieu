# N7. Nền chuyển động (nền sinh bằng shader, ĐC9)

Lập bằng Fable 5.2 ngày 2026-12-17 theo lời Phuoc "Làm hết, nhanh" (bốn mảng N7, N3, N11, N8). Thứ tự tổng, danh sách mẫu và câu hỏi gom ở [README-led-nang-cao-dieu-khien-ngoai.md](README-led-nang-cao-dieu-khien-ngoai.md). Nguồn: `docs/doi-chieu-tinh-nang.md` dòng ĐC9, `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` dòng N7.

## 1. Việc người trực cần

- Có sẵn vài nền chuyển động nhẹ, đẹp, hợp buổi nhóm thờ phượng, bấm là lên lớp Nền như một video nền, không phải đi tìm và nhập tệp video.
- Đổi màu nền cho hợp Mẫu trình bày (chữ vẫn dễ đọc), chỉnh nhanh chậm, sáng tối, thấy ngay ở bản xem trước.
- Khi Zoom đang họp, nền chuyển động nhẹ máy hơn video nền (không giải mã video), lặp mãi không lộ mối nối, chạy 3 đến 4 giờ không trôi, không giật.
- Dùng được ở mọi chỗ video nền đang dùng được: ngăn Nền của khung Media, Bảng bấm nhanh, Hành động theo trang và theo mục, nền của Mẫu trình bày, vùng Nền trong Cảnh đầu ra (kể cả nhân bản vùng và bộ lọc làm mờ, tối).

Không làm: kho hiệu ứng kiểu VJ, nền phản ứng theo nhạc, người dùng tự viết shader. Chỉ 4 kiểu, làm cho thật đẹp.

## 2. Thiết kế

### 2.1 Quyết định lõi: nền chuyển động là một media có tệp mô tả nhỏ

Một Nền chuyển động là một media trong thư viện, loại video, có tệp `media/<mã>.tcbg` (JSON vài trăm byte) thay cho tệp video. Mọi nơi đang cầm `MediaID` (`ShowState.layers`, `SlideBackground.media`, `QuickBoard`, `MediaPlaylist`, `SlideAction.setLayerMedia`, Gói mang đi) dùng được ngay mà không sửa.

- `SceneResolver` vẫn phát `RenderItem.video(VideoRef…)` như với mọi video nền, vì `MediaKind(fileExtension: "tcbg")` trả `.video`. **Không sửa `RenderScene.swift`, `ShowCommand.swift`, `ShowState.swift`.**
- Lõi dựng hình nhìn đuôi tệp do `MediaLocator.url(for:)` trả về: đuôi `tcbg` thì không đưa vào `VideoPlayerPool` mà giao cho bộ vẽ nền chuyển động.
- Mốc thời gian lấy từ `VideoRef.startedAt` và `pausedAt` có sẵn, nên tạm dừng (T1.22) chạy được, và hai máy nhận cùng một cảnh vẽ ra cùng một hình (sẵn cho đồng bộ nhiều máy 2b).

### 2.2 Mô hình (`CoreModel/Document/GeneratedBackground.swift`, Linux)

```swift
public struct GeneratedBackground: Sendable, Hashable, Codable {
    public static let fileExtension = "tcbg"
    public var schemaVersion: Int            // 1
    public var style: Style                  // drift, glow, silk, dust
    public var palette: [RGBA]               // 2 đến 4 màu; màu đầu là màu nền chính
    public var speed: Double                 // 0...2, mặc định 0,5; 0 là đứng yên
    public var depth: Double                 // 0...1 độ tương phản giữa các mảng màu, mặc định 0,5
    public var dim: Double                   // 0...0,8 làm tối để chữ nổi, mặc định 0,2
    public var grain: Double                 // 0...1 hạt mịn chống sọc màu trên LED, mặc định 0,3
    public var seed: UInt32                  // hai nền cùng kiểu không giống hệt nhau
    public var stillOnBroadcast: Bool        // mặc định true: đứng yên trên hình gửi Zoom (mục 2.5)
}
```

- Giải mã khoan dung như `LookFilters`: khoá thiếu lấy mặc định, giá trị ngoài biên thì kẹp, `style` lạ (bản Hệ thống mới hơn ghi) rơi về `drift`, `palette` rỗng dùng bộ màu mặc định. Tệp không phải JSON, 0 byte, cụt: báo hỏng (mục 4).
- `GeneratedBackground.builtIns`: 6 nền dựng sẵn có `MediaID` cố định (như `OutputLook.BuiltIn`), tên tiếng Việt: Bình minh, Biển đêm, Rừng thông, Hoàng hôn, Đá xám, Tím nhung.
- `GeneratedPalette.derived(from theme: Theme) -> [RGBA]`: lấy tông từ màu nền và màu chữ của Mẫu trình bày, hạ độ sáng tới khi tương phản với màu chữ thân đạt ít nhất 4,5:1. `GeneratedBackground.peakLuminance` (thuần) để trình sửa cảnh báo "chữ khó đọc trên nền này" khi dưới ngưỡng.
- `period(speed:)`: chu kỳ lặp tính bằng giây. Mọi kiểu dùng hàm tuần hoàn có tần số là bội nguyên của chu kỳ gốc 120 giây, và thời gian được lấy phần dư theo chu kỳ bằng `Double` trước khi đưa vào shader, nên chạy nhiều giờ không mất độ chính xác dấu phẩy động và không có mối nối.

Bốn kiểu (tên giao diện, tên code): **Chuyển màu chậm** (`drift`, các mảng màu lớn trôi rất chậm), **Vầng sáng** (`glow`, vài quầng sáng mềm lớn dần rồi tan), **Vân lụa** (`silk`, dải sóng mềm chạy ngang), **Bụi sáng** (`dust`, hạt sáng nhỏ trôi chậm trên nền chuyển màu). Không có chớp, không có chuyển động nhanh hơn 1/20 chiều ngang mỗi giây ở tốc độ mặc định.

### 2.3 Lõi đi kèm (Linux)

- `MediaKind(fileExtension:)` nhận `tcbg` là `.video`. `EndAction.suggested` và `MediaAssetInfo.effectiveEndAction`: media có đuôi `tcbg` luôn là Lặp, `hasAudio` là `false`, `duration` là `nil`.
- `LibraryStore`: `addGeneratedBackground(_:name:)`, `updateGeneratedBackground(id:_:)`, `seedBuiltInGeneratedBackgrounds()` (chỉ tạo tệp còn thiếu, không ghi đè tệp người dùng đã sửa). Ghi tệp theo cách ghi nguyên tử đang dùng cho `media/<mã>.json`.
- `SceneResolver`: với đầu ra đích là Cửa sổ phát hoặc hình gửi Zoom và nền có `stillOnBroadcast`, phát `VideoRef.pausedAt` bằng một vị trí cố định (12 giây) để hình đứng yên. Cần đọc tệp mô tả: lấy qua `ShowContentProvider` (thêm `generatedBackground(_ id: MediaID) -> GeneratedBackground?` có bản mặc định trả `nil`, bản thật đọc từ bộ nhớ đệm của thư viện, không đọc đĩa trong `resolve`).
- `SceneActivity`: cảnh có nền chuyển động với `speed > 0` không phải Cảnh đứng yên; `speed == 0` hoặc đang đứng yên theo `stillOnBroadcast` thì tính là đứng yên.
- Tài liệu: `docs/dinh-dang-tep.md` thêm mục mới "Nền chuyển động (`media/<mã>.tcbg`)"; `docs/thuat-ngu.md` thêm dòng "Nền chuyển động, `GeneratedBackground`, không dùng: shader, nền động, motion background".

### 2.4 Lõi dựng hình (`RenderEngine`, Mac)

- `GeneratedBackgroundPool`: mỗi `MediaID` đang có trong cảnh giữ một texture ngoài màn hình cỡ tối đa 1280×720 (nội dung mềm, không cần 4K), vẽ lại 30 lần mỗi giây bằng một shader duy nhất (`Shaders/Generated.metal`, nhánh theo kiểu). Mọi đầu ra và mọi ô xem trước lấy chung texture đó, nên thêm đầu ra không thêm lượt vẽ.
- Texture đi qua đường vẽ ô chữ nhật thường (`drawQuad`), nên `fit`, chuyển cảnh hoà tan, bộ lọc vùng (mờ, tối, bo góc), nhân bản vùng Nền đều chạy sẵn. Quy tắc "xem trước = LED" tự đúng vì cùng một đường vẽ.
- Chống sọc màu: texture trung gian dùng định dạng 16 bit dấu phẩy động, cộng hạt theo `grain`. Tiêu chí: ở `dim` 0,6 trên LED không thấy bậc màu. Nếu vẫn thấy, vẽ thẳng ở cỡ đầu ra (đo lại GPU).
- Tệp mô tả được đọc ở hàng đợi nền bằng `BoundedFileReader` (thời hạn 5 giây). Trong lúc chưa đọc xong, vẽ màu đầu của bộ màu dựng sẵn cùng kiểu chứ không vẽ đen. Trình sửa đổi thông số thì đẩy thẳng vào bể (`update(id:spec:)`) để thấy ngay, không chờ đọc lại tệp.
- Ảnh thu nhỏ cho khung Media: vẽ một khung tại giây thứ 12 bằng cùng shader.

### 2.5 Vì sao mặc định đứng yên trên hình gửi Zoom

Nền chuyển động liên tục làm bộ mã hoá của Zoom tốn băng thông cho nền thay vì cho chữ, chữ trên Zoom mờ hơn và Zoom ăn CPU hơn. `BroadcastPacing` cũng tự hạ nhịp khi cảnh chỉ có chữ. Vì vậy trên Cửa sổ phát và hình gửi Zoom, nền chuyển động mặc định là một khung đứng yên; LED vẫn chuyển động. Tắt được theo từng nền.

## 3. Phương án, ưu và khuyết

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Media có tệp mô tả `.tcbg`, phát ra `RenderItem.video` (khuyến nghị)** | Không sửa ba tệp nguy hiểm; dùng lại toàn bộ khung Media, ghim, Bảng bấm nhanh, hành động, Gói mang đi, đồng bộ nhiều máy; chép tệp `.tcbg` sang thư viện khác là dùng được; bản Hệ thống cũ gặp tệp này chỉ báo "không giải mã được" ở đúng lớp đó | Loại media vẫn ghi là video nên vài chỗ phải hỏi "có phải nền chuyển động không" (dải tua, thời lượng, Khi phát hết); thêm một đuôi tệp vào định dạng thư viện |
| B. Thêm `RenderItem.generated(…)` vào `RenderScene.swift` | Hợp đồng nói thẳng đây là nền sinh ra; lõi dựng hình không phải nhìn đuôi tệp | Sửa tệp nguy hiểm, mọi `switch` trên `RenderItem` ở lõi, bộ trộn, ảnh chuẩn, Màn chắn phải thêm nhánh; vẫn cần chỗ lưu thông số và vẫn phải nối vào khung Media; lợi ít hơn công |
| C. Nền chuyển động là một Nguồn vào (`InputFrameSource` đăng ký với `InputFrameHub`) | Không sửa hợp đồng; lõi dựng hình không đổi | Nguồn vào là cài đặt của máy, không đi theo thư viện, không vào Gói mang đi; không gán được làm nền của Mẫu trình bày hay ngăn Nền; `InputSourceID` trên máy khác không có nguồn tương ứng |
| D. Dựng sẵn thành tệp video lặp, đóng gói kèm app | Không viết shader | Vẫn tốn giải mã (trái mục tiêu nhẹ máy), không chỉnh màu được, lộ mối nối, phình bản cài |

Chọn A. Thay đổi định dạng là **cộng thêm**: không tăng `schemaVersion`, không cần bước chuyển đổi, không cần `.bak` (chỉ tạo tệp mới, không ghi đè tệp cũ).

## 4. Độ bền (theo `plans/do-ben/README.md` mục 5)

- Tệp `.tcbg` hỏng, 0 byte, cụt, thiếu: chỉ lớp đó trống (lớp dưới lộ ra), `SourceHealth` báo, màn điều khiển cảnh báo nhẹ; không kích hoạt Khi phát hết, không tự sang trang. Bốn biến thể tệp hỏng vào `CorruptCorpus`.
- Biên dịch shader thất bại hoặc tạo texture thất bại (hết bộ nhớ GPU): bể trả `nil`, lớp trống, ghi nhật ký `media.GeneratedBackground`, không `fatalError`, không ép mở.
- Không đọc đĩa trên luồng vẽ hay luồng chính; `resolve` chỉ đọc bộ nhớ đệm.
- Không thêm lệnh hay trường `ShowState` nên không cần mục mới trong Sổ trạng thái; khôi phục sau crash dựng lại nền từ `MediaID` như video nền. Màn chắn chụp khung như cảnh thường.
- Số đo bắt buộc trong PR N7.2 (Mac mini M4 hoặc MacBook M1 Pro, ghi rõ máy): 30 phút chạy liên tục ở 4K60, GPU mỗi khung của nền dưới 1 ms, CPU tiến trình tăng không quá 2% một lõi so với nền màu đặc, bộ nhớ không tăng dần, 0 khung rớt do nền; đo cùng phiên với một video nền HEVC 1080p lặp để so.

## 5. Chia PR

| PR | Nội dung | Chạy | Cần mẫu | Phụ thuộc | Ngày |
| --- | --- | --- | --- | --- | --- |
| **N7.1** Lõi | Mục 2.2, 2.3; test; tài liệu định dạng và thuật ngữ | Linux | Không | Không | 1 |
| **N7.2** Bộ vẽ và nền dựng sẵn | Mục 2.4; lệnh `⌘K` "Thêm bộ Nền chuyển động dựng sẵn" (gọi `seedBuiltInGeneratedBackgrounds`); thẻ trong ngăn Nền dùng giao diện thẻ media có sẵn, ẩn dải tua và thời lượng; số đo mục 4 | Mac | Không (không có màn mới) | N7.1 | 1,5 |
| **N7.3** Trình sửa | Hộp "Nền chuyển động" theo mẫu: tạo mới, nhân bản, đổi kiểu, bộ màu, tốc độ, độ tối, hạt, "Lấy màu theo Mẫu trình bày", công tắc "Đứng yên trên hình gửi Zoom"; chọn Nền chuyển động làm nền trong trình sửa Mẫu trình bày | Mac | **Có** | N7.2, mẫu duyệt | 1,5 |

Sau N7.2 người trực đã dùng được 6 nền dựng sẵn; N7.3 chỉ thêm phần tự chỉnh.

## 6. Mẫu giao diện cần duyệt

`design/generated-backgrounds.html` (1280, 1512, 1920; chỉ giao diện tối):

1. Ngăn Nền của khung Media có thẻ Nền chuyển động (dấu nhỏ phân biệt với video, không có thời lượng), mục chuột phải "Sửa Nền chuyển động…", "Nhân bản", nút "Nền chuyển động mới".
2. Hộp sửa: ô xem sống lớn bên trái có chữ mẫu của Mẫu trình bày đè lên để thấy độ dễ đọc; bên phải là bốn ô chọn kiểu, hàng bộ màu dựng sẵn, ba ô màu tự chọn, thanh Tốc độ, Độ tối, Hạt mịn, công tắc "Đứng yên trên hình gửi Zoom", nút "Lấy màu theo Mẫu trình bày", dòng cảnh báo vàng "Chữ khó đọc trên nền này".
3. Trạng thái: đang lên LED (sửa là thấy ngay, có dòng nhắc), nền dựng sẵn (sửa là tạo bản sao), tệp hỏng.

## 7. Test

- N7.1: mã hoá khứ hồi; giải mã khoan dung (khoá thiếu, giá trị ngoài biên, kiểu lạ, bộ màu rỗng, 5 màu); tệp hỏng trong `CorruptCorpus`; `MediaKind(fileExtension:)`; Khi phát hết luôn là Lặp; `SceneResolver` phát `.video` có `loop: true` cho nền ghim, nền của Mẫu trình bày, vùng Nền nhân bản; đứng yên trên Cửa sổ phát khi `stillOnBroadcast`; `period` và phép lấy dư cho thời gian sau 4 giờ khớp với thời gian đầu chu kỳ; `GeneratedPalette.derived` đạt tương phản 4,5:1 với 20 Mẫu trình bày sinh ngẫu nhiên; `seedBuiltIn` không ghi đè tệp đã sửa; bộ thử lệnh ngẫu nhiên có media `.tcbg` trong thư viện giả.
- N7.2 (macOS): ảnh chuẩn bốn kiểu tại giây 0, 12 và tại đúng một chu kỳ (khung đầu và khung sau một chu kỳ giống nhau); tệp hỏng không làm rớt lớp khác; hai đầu ra dùng chung một texture (đếm lượt vẽ).

## 8. Danh sách thử tay (N7.2, N7.3)

1. `⌘K` "Thêm bộ Nền chuyển động dựng sẵn": ngăn Nền hiện 6 thẻ có ảnh thu nhỏ đúng màu.
2. Bấm thẻ "Biển đêm": LED và ô xem trước cùng chuyển động, giống nhau; chữ trang chiếu vẫn rõ.
3. Mở Zoom, chia sẻ Cửa sổ phát: nền trên Zoom đứng yên, LED vẫn chuyển động; chữ trên Zoom nét.
4. Tạm dừng lớp Nền rồi phát tiếp: nền đứng rồi chạy tiếp, không nhảy.
5. Để chạy 30 phút: không giật, không thấy điểm lặp, chỉ báo khung hình xanh.
6. Thoát Hệ thống, sửa tay tệp `.tcbg` thành chữ rác, mở lại và bấm thẻ đó: lớp Nền trống, các lớp khác bình thường, có cảnh báo nhẹ, app không treo.
7. Giết tiến trình khi nền đang lên LED: Màn chắn giữ khung cuối; mở lại, khôi phục, nền chạy tiếp.
8. (N7.3) Sửa bộ màu khi nền đang lên LED: LED đổi theo trong chưa tới nửa giây; chọn màu quá sáng thì hiện cảnh báo chữ khó đọc.
9. (N7.3) Đặt một Nền chuyển động làm nền của một Mẫu trình bày, chiếu một bài hát dùng mẫu đó.

## 9. Câu cần hỏi Phuoc

1. Bốn kiểu (Chuyển màu chậm, Vầng sáng, Vân lụa, Bụi sáng) và 6 bộ màu dựng sẵn đã đủ chưa? Mặc định: làm đúng bốn kiểu này, bạn xem trên LED rồi chỉnh.
2. Nền chuyển động đứng yên trên hình gửi Zoom là mặc định, được không? Mặc định: có (chữ trên Zoom nét hơn, nhẹ máy hơn).
