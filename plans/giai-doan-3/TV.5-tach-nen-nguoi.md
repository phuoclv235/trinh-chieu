# TV.5 Tách nền người, chồng lên trang chiếu

**Model:** Opus 5.5 · **Nguồn:** lời Phuoc 2026-12-16 (19:40 giờ VN) "có thêm chức năng chồng người, xóa phông người đó lên trang chiếu trên zoom"; 2026-12-17 "Ok. Làm hết, nhanh" · **Phụ thuộc:** TV.1 (camera, đã xong), TV.2 (vùng camera luôn bật, "Chữ dàn theo vùng", đã xong) · **Ước lượng:** PR 1 lõi 1,5 ngày, PR 2 Mac 3 ngày, PR 3 giao diện 1 ngày · **Chạy:** PR 1 Linux ngay; PR 2 Mac; PR 3 sau khi Phuoc duyệt mẫu · **Tệp nguy hiểm:** `Packages/TrinhChieuCore/Sources/CoreModel/Render/RenderScene.swift` (thêm một trường tuỳ chọn vào `InputRef`, mục 3.1), `Packages/TrinhChieuCore/Sources/CoreModel/Document/OutputLook.swift` (thêm một trường tuỳ chọn vào `LookRegion`, mục 3.2). Không sửa `ShowCommand.swift`, `ShowState.swift`.

Lập bằng Fable 5.2 ngày 2026-12-17. Đánh giá khả thi và ba phương án A, B, C nằm ở [nhieu-luong-gui-zoom-va-tach-nguoi.md](nhieu-luong-gui-zoom-va-tach-nguoi.md) mục 3; tệp này là đặc tả code của phương án A đã chọn (tách người bằng Vision của macOS, không thêm thư viện ngoài: Vision là khung hệ thống).

Người dự Zoom và bản ghi thấy **người giảng không có phông**, đứng cạnh chữ hoặc trước trang chiếu. Màn LED không đổi. Người điều khiển chỉ chọn một bố cục gửi đi; mọi thứ còn lại tự chạy, và khi máy không kham nổi thì hình tự về khung camera thường, không bao giờ đứng hay đen.

## 1. Số đo làm nền (đã đo và chưa đo)

Đã đo 2026-12-17 trên MacBook Pro M1 Pro, video 1080p30 có một người, 120 khung, hai lượt (bảng đầy đủ ở tệp đánh giá mục 3.4):

| Mức của Vision | Trung bình | p95 | Mặt nạ ra | Dùng khi trực tiếp |
| --- | --- | --- | --- | --- |
| fast | 10 đến 15 ms | 10 đến 19 ms | 256 × 192 | Có, là bậc lùi |
| balanced | 20 đến 22 ms | 26 đến 27 ms | 512 × 384 | Có, **mặc định** |
| accurate | 56 ms | 67 đến 68 ms | 2016 × 1512 | Không (không kịp 30 khung) |

Điều suy ra cho thiết kế: camera 30 khung cho 33 ms mỗi khung; balanced p95 27 ms chỉ dư 6 ms **trên máy rảnh**. Khi LED, Zoom và ghi hình cùng chạy thì gần như chắc sẽ có lúc vượt. Vì vậy mặt nạ **không được gắn cứng với khung camera**: hình người luôn chạy đủ khung, mặt nạ đến trễ thì dùng lại mặt nạ trước, và có bộ điều tiết tự hạ bậc (mục 3.5).

Chưa đo, và đặc tả đã có nhánh cho từng kết quả (mục 6): chất lượng viền trên đoạn quay FX30 thật (Phuoc: "Đoạn clip chưa có"); mức chiếm GPU hoặc Neural Engine; tải trên Mac mini M4 khi LED 4K, Zoom và ghi hình cùng chạy.

## 2. Quyết định thiết kế

### 2.1 Thông tin "tách nền" nằm ở đâu

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Hai tầng: vùng của bố cục xin tách (`LookRegion.cutout`), camera của máy cho phép (`InputSource.allowsCutout`); cảnh mang kết quả trong `InputRef.cutout`** | Bố cục đi theo thư viện sang máy khác, còn sức máy là của từng máy: máy yếu tắt công tắc là mọi bố cục tự về khung thường. Bản xem trước, hình gửi đi, bản ghi đọc cùng một cảnh nên giống hệt nhau. Không thêm lệnh, không đụng `ShowState` | Sửa hai tệp nguy hiểm, mỗi tệp một trường tuỳ chọn |
| B. Chỉ một công tắc trên camera: bật là camera đó tách nền ở mọi nơi | Không sửa `OutputLook.swift` | Camera ghim lên LED cũng mất phông (không ai muốn); không có bố cục "người cạnh chữ" đi kèm; vẫn phải sửa `RenderScene.swift` để bản xem trước khớp đầu ra |
| C. Tạo một Nguồn vào ảo "camera đã tách nền" (mã `camera-…-cutout`), không sửa hợp đồng | Không đụng tệp nguy hiểm nào | Hai nguồn cho một camera làm rối danh sách, ngân sách camera, bí danh Camera chính, `CameraMatcher`; lõi dựng hình phải biết một nguồn là "có trong suốt" bằng đường ngầm, đúng kiểu hợp đồng ngoài sổ mà `RenderScene` sinh ra để tránh |

**Chọn A.** Cả hai trường đều tuỳ chọn, không ghi ra JSON khi `nil`, bản app cũ đọc cảnh và bố cục mới thì vẽ camera nguyên khung (đúng bằng bậc lùi cuối). Không tăng số phiên bản định dạng, cùng cách với `textLayout`, `bleed`, `source`.

### 2.2 Mặt nạ đến chậm hơn hình

Hình người luôn lấy khung camera mới nhất. Mặt nạ là một nguồn phụ đi kèm, trễ được. Lõi dựng hình không bao giờ chờ mặt nạ. Viền có thể trễ vài khung khi người cử động nhanh; đổi lại hình không giật. Đây là cách duy nhất giữ được quy tắc "không chặn vòng dựng hình".

### 2.3 Lúc chưa có mặt nạ và lúc phải bỏ tách

Chưa có mặt nạ đầu tiên, hoặc bộ điều tiết về bậc "bỏ tách": camera vẽ **nguyên khung trong vùng của nó** (kiểu C của bản đánh giá), chuyển qua lại bằng mờ dần 0,3 giây. Không có trạng thái nào làm vùng camera trống hay đen do lỗi. Người rời khỏi khung thì vùng trống là đúng (trang chiếu lộ ra).

### 2.4 Bố cục đi kèm

Thêm **vào cuối** `OutputLook.BuiltIn` (thứ tự cũ không đổi):

| Mã | Tên | Vùng, theo thứ tự vẽ |
| --- | --- | --- |
| `person-beside-text` | Người cạnh chữ | nền (kín); trang chiếu (x 0,04, y 0,10, rộng 0,52, cao 0,80, `.band`); camera chính (x 0,56, y 0,06, rộng 0,44, cao 0,94, `.fill`, `cutout: .person`); phụ đề (`OutputLook.defaultCaptionFrame`) |
| `person-over-slide` | Người trước trang chiếu | nền (kín); trang chiếu (kín, co cả trang như thường); camera chính (x 0,62, y 0,30, rộng 0,38, cao 0,70, `.fill`, `cutout: .person`); phụ đề (`OutputLook.defaultCaptionFrame`) |

| | "Người cạnh chữ" | "Người trước trang chiếu" |
| --- | --- | --- |
| Ưu | Chữ không bao giờ bị người che; khi phải bỏ tách, khung camera vuông vức nằm gọn bên phải, vẫn đẹp | Đúng nguyên văn "chồng người lên trang chiếu"; giữ nguyên dàn trang của bài |
| Khuyết | Chữ nhỏ hơn trang gốc (dồn vào 52% bề ngang) | Người che góc phải dưới của trang; khi phải bỏ tách thì khung camera che hẳn góc đó |

**Khuyến nghị dùng "Người cạnh chữ" cho buổi nhóm**, "Người trước trang chiếu" cho bài có trang soạn chừa sẵn góc phải. Cả hai đều làm vì chỉ khác toạ độ.

Vùng camera đặt chạm đáy khung để người đứng "trên sàn" chứ không lơ lửng. Camera 16:9 đặt `.fill` vào vùng dọc sẽ cắt hai bên: người không đứng giữa khung thì chỉnh bằng "vùng nguồn" sẵn có của vùng (TB.3) trong trình soạn.

## 3. PR 1 (Linux): lõi

### 3.1 `RenderScene.swift` (tệp nguy hiểm)

```swift
/// Kiểu tách nền của một nguồn vào (TV.5). Chỉ một giá trị; thêm kiểu mới (khoá màu) thì thêm case.
public enum InputCutout: String, Sendable, Hashable, Codable {
    case person                     // giữ người, bỏ phông
}
// InputRef thêm: public var cutout: InputCutout?   // nil: vẽ nguyên khung như cũ
```

- `InputRef` chuyển sang mã hoá viết tay (hiện đang tự sinh): giữ nguyên ba khoá `id`, `crop`, `source` đúng như bản tự sinh đang ghi (kiểm bằng test so chuỗi JSON của cảnh cũ, không đổi một byte); khoá `cutout` chỉ ghi khi khác `nil`; giá trị lạ đọc thành `nil` (`try?`), không làm hỏng cả cảnh.
- `init(id:crop:source:cutout:)` với `cutout` mặc định `nil`: mọi chỗ gọi cũ biên dịch nguyên.
- Nghĩa với lõi dựng hình: mục `.input` có `cutout != nil` là **không đục**, kể cả khi `fit == .fill` phủ kín khung vẽ. Lõi dựng hình trên máy không có mặt nạ (máy con 2b, bản cũ) vẽ nguyên khung.
- Chú thích đầu tệp và `docs/kien-truc.md` mục 5: ghi thêm một dòng về trường này. Báo thread máy con (TM, PR 317 đang mở) rằng hợp đồng có thêm khoá tuỳ chọn; giao thức của họ không phải đổi vì bộ giải mã bỏ qua khoá lạ.

### 3.2 `OutputLook.swift` (tệp nguy hiểm)

```swift
// LookRegion thêm: public var cutout: InputCutout?   // nil: nguyên khung. Chỉ có nghĩa với .input(id) mà id.isCamera
```

- Mã hoá: chỉ ghi khoá `cutout` khi khác `nil`; giá trị lạ đọc thành `nil`. Tệp bố cục cũ mở rồi lưu giữ nguyên nội dung.
- `OutputLook.repaired()`: `cutout` trên vùng không phải camera (trang chiếu, nền, nguồn Zoom, cửa sổ) bị bỏ kèm một dòng sửa. Nguồn Zoom không tách ở task này (mục 7).
- `LookEditing.isOpaque(region)` trả `false` khi `region.cutout != nil`. Hiện `SceneResolver+Layers.swift` dòng 182 bỏ nền bên dưới khi vùng nguồn phủ kín và đục; thiếu bước này thì người đã tách sẽ đứng trên nền đen.
- Hai bố cục dựng sẵn ở mục 2.4.
- `docs/dinh-dang-tep.md` mục 10: thêm trường, ghi hành vi của bản cũ.

### 3.3 Danh sách Nguồn vào của máy

`Packages/TrinhChieuCore/Sources/CoreModel/Input/InputSource.swift`:

```swift
public enum CutoutQuality: String, Sendable, Hashable, Codable, CaseIterable {
    case balanced                   // mặc định (20 ms, mặt nạ 512 × 384 trên M1 Pro)
    case fast                       // máy yếu (10 đến 15 ms, mặt nạ 256 × 192)
}
// InputSource thêm, chỉ có nghĩa với camera:
//   public var allowsCutout: Bool          // "Tách nền" của camera này trên máy này. Mặc định false
//   public var cutoutQuality: CutoutQuality // mức cao nhất được dùng. Mặc định .balanced
```

- Giải mã khoan dung như các trường camera khác: thiếu hoặc hỏng thì về mặc định. Chỉ ghi khi là camera và khác mặc định.
- Không có `accurate`: số đo cho thấy không kịp 30 khung.
- `ShowContentProvider` thêm `func allowsCutout(_ id: InputSourceID) -> Bool` có bản mặc định trả `false` trong phần mở rộng (các nơi cài đặt cũ không phải sửa). `InputSourceList` và `LibraryContentProvider` trả theo camera thật sau khi giải bí danh `camera-main`.

### 3.4 `SceneResolver`

- `SceneResolver+Camera.swift`, `cameraLayer(_:region:frame:in:)`: nếu `region.cutout != nil` **và** `provider.allowsCutout(id)` thì đặt `ref.cutout = region.cutout`; ngược lại để `nil`. Lớp vẫn `kind: .zoom`, vẫn qua `isCameraLayer`.
- `contentID` của lớp: thêm `cutout` vào chuỗi băm khi khác `nil`, để bật tắt công tắc của camera có chuyển cảnh mềm thay vì nhảy.
- Camera đang **ghim** (không qua vùng) không bao giờ có `cutout`.
- Mọi đầu ra dùng bố cục có vùng tách đều nhận cùng tham chiếu (LED, hình gửi đi, màn nhắc, bản xem trước của trình soạn): quy tắc Xem trước = LED tự được giữ vì thông tin nằm trong cảnh.
- `InputDemand`: thêm `cutouts(in scenes: [RenderScene]) -> Set<InputSourceID>` (mã thật các camera đang được xin tách ở ít nhất một cảnh đang dùng). Bộ tách người ở PR 2 chỉ chạy cho các mã này; không cảnh nào xin thì tải về 0.

### 3.5 Bộ điều tiết `CutoutGovernor` (tệp mới `CoreModel/Input/CutoutGovernor.swift`)

Hàm thuần, không đồng hồ riêng: nhận mẫu và thời điểm, trả bậc đang dùng. Một bộ cho mỗi camera.

```swift
public enum CutoutLevel: Int, Sendable, Comparable, Codable {
    case bypassed = 0       // vẽ nguyên khung
    case fast = 1
    case balancedHalf = 2   // balanced, tách cách một khung (15 mặt nạ mỗi giây)
    case balanced = 3
}
public struct CutoutSample: Sendable {
    public var duration: Duration       // một lần tách mất bao lâu
    public var maskAge: Duration        // tuổi mặt nạ lúc khung gần nhất được vẽ
    public var failed: Bool             // Vision trả lỗi hoặc quá thời hạn
    public var pressure: OutputPressure // mục 3.6
}
public struct CutoutGovernor: Sendable {
    public init(ceiling: CutoutQuality, tuning: CutoutTuning = .standard)
    public mutating func observe(_ sample: CutoutSample, now: Duration)
    public mutating func reset(now: Duration)   // người dùng bật lại công tắc, đổi bố cục
    public var level: CutoutLevel { get }
    public var notice: CutoutNotice? { get }    // cảnh báo nhẹ cho màn điều khiển
}
```

Quy tắc (mọi con số nằm trong `CutoutTuning`, là giá trị khởi đầu suy từ số đo mục 1, chốt lại sau lần đo ở PR 2):

| Việc | Điều kiện | Kết quả |
| --- | --- | --- |
| Bậc xuất phát | `ceiling == .balanced` thì `balanced`, `.fast` thì `fast` | |
| Ngân sách một lần tách | `balanced`, `fast`: 33 ms; `balancedHalf`: 66 ms | |
| Hạ một bậc | Trong cửa sổ 2 giây: trên 25% số mẫu vượt ngân sách, **hoặc** trên 50% số mẫu có `maskAge` trên 100 ms, **hoặc** `pressure` từ `strained` trở lên suốt cửa sổ, **hoặc** 3 mẫu `failed` liên tiếp | Xuống bậc kế; cửa sổ tính lại từ đầu |
| Hạ thẳng về `bypassed` | `pressure == .overloaded` suốt 1 giây, hoặc 10 mẫu `failed` liên tiếp | LED luôn được ưu tiên |
| Thử nâng một bậc | Ở bậc hiện tại yên ổn 20 giây (không điều kiện hạ nào chạm) và chưa tới `ceiling` | Lên bậc kế |
| Nâng hụt | Phải hạ lại trong 10 giây sau khi nâng | Thời gian chờ lần nâng sau gấp đôi (20, 40, 80 giây, tối đa 5 phút) |
| Từ `bypassed` thử lại | Sau 30 giây yên ổn (`pressure == .normal`), gấp đôi mỗi lần hụt | Lên `fast` |
| Thôi thử | 3 lần về `bypassed` trong 10 phút | Ở `bypassed` tới khi `reset`; `notice = .suspended` |

`CutoutNotice`: `.lowered` ("Tách nền đang chạy mức nhẹ vì máy bận"), `.bypassed` ("Tách nền tạm tắt vì máy bận, camera hiện nguyên khung"), `.suspended` ("Tách nền đã tắt cho buổi này vì máy bận nhiều lần. Đổi Mức sang Nhẹ ở Thiết lập camera để bật lại"; đổi mức dựng lại bộ tách nên bộ điều tiết bắt đầu lại). Chữ xưng "Hệ thống", "bạn" theo quy chuẩn khi lên giao diện ở PR 3.

`CutoutTuning` còn mang các số cho bộ vẽ (PR 2 đọc, PR 1 chỉ khai báo và kiểm miền giá trị): bề ngang bản thu nhỏ 512 điểm, tỉ lệ trộn mặt nạ theo thời gian 0,5, độ mềm viền 1,2% bề ngang mặt nạ, co viền vào 0,4%, mờ dần khi đổi giữa tách và nguyên khung 0,3 giây.

### 3.6 Áp lực đầu ra `OutputPressure` (tệp mới `CoreModel/Render/OutputPressure.swift`)

Dùng chung cho TV.5 và TZ.18 để hai việc cùng nhường LED theo một thước đo và đúng thứ tự đã hứa với Phuoc (màn LED, hình gửi chính, bản ghi, luồng gửi phụ, tách nền).

```swift
public enum OutputPressure: Int, Sendable, Comparable, Codable { case normal, strained, overloaded }
public struct OutputPressureMeter: Sendable {
    public mutating func observe(droppedProgramFrames: Int, now: Duration)  // số khung LED rớt từ lần gọi trước
    public var pressure: OutputPressure { get }
}
```

- `strained`: từ 2 khung LED rớt trong 2 giây gần nhất. `overloaded`: từ 10 khung trong 2 giây. Về `normal` sau 5 giây không rớt khung nào. Ngưỡng là tham số.
- Tách nền phản ứng sau 2 giây `strained`; luồng gửi phụ của TZ.18 sau 5 giây. Nhờ lệch pha này tách nền nhường trước, đúng thứ tự.
- Thread nào merge trước (TV.5 PR 1 hoặc TZ.18 PR 1) thì thêm tệp này; thread sau dùng lại, không tạo bản thứ hai.

### 3.7 Tài liệu và ghi chú đi kèm PR 1

- `docs/thuat-ngu.md` (chỉ thêm dòng): "Tách nền | `InputCutout`, `cutout` | Xoá phông, người không phông". Trên giao diện chỉ dùng "Tách nền".
- `docs/ban-do-ma.md` mục 1, thêm dòng tra: "Người tách nền đứng trên nền đen", "Tách nền không lên dù đã chọn bố cục", "Tách nền tự tắt giữa buổi" trỏ tới `SceneResolver+Camera.swift`, `OutputLook.swift`, `CutoutGovernor.swift`. Chạy `scripts/ban-do.py --sync` vì có tệp mã mới.
- `docs/dinh-dang-tep.md`: mục bố cục và mục danh sách Nguồn vào.
- `.changes/tv5-tach-nen-loi.md` (`minor`).
- `Packages/TrinhChieuCore/Sources/CoreModel/CLAUDE.md`: thêm tệp mới và kiểu chính.
- `plans/CHECKLIST.md` mục 4.5.

### 3.8 Test của PR 1

- **Hợp đồng:** JSON của cảnh có `.input` không `cutout` giống từng byte với bản trước khi sửa (so với chuỗi cố định chép từ bản hiện tại); khứ hồi có `cutout`; `"cutout": "la"` đọc thành `nil` và cảnh vẫn đọc được; JSON thiếu `source` và `cutout` đọc được.
- **Bố cục:** khứ hồi vùng có và không có `cutout`; tệp cũ mở rồi lưu giữ nguyên; `repaired()` bỏ `cutout` trên vùng trang chiếu, vùng nguồn Zoom, vùng cửa sổ.
- **Cảnh:** ảnh chụp cảnh (quy trình T1.5) của hai bố cục mới ở bốn trạng thái: camera cho phép tách (mục `.input` có `cutout`, **nền vẫn được vẽ bên dưới**), camera không cho phép (không `cutout`), máy không có camera (vùng bị bỏ, nền lộ ra), chưa lên trang. Camera vừa ghim vừa có vùng tách: một mục, có `cutout`. Camera chỉ ghim: không `cutout`. `camera-main` đổi sang camera chưa bật công tắc: `cutout` mất, `contentID` đổi. Cảnh `program` ghim Sân khấu Zoom trong khi cảnh `broadcast` dùng "Người cạnh chữ": không mục Zoom nào ở `broadcast`.
- **Nhu cầu:** `InputDemand.cutouts` rỗng khi không cảnh nào xin; có đúng một mã khi hai cảnh cùng xin một camera; giải đúng bí danh.
- **Bộ điều tiết:** chuỗi mẫu dựng sẵn theo số đo (balanced 20 đến 27 ms: giữ `balanced` suốt 5 phút); mẫu 40 ms liên tục: xuống `balancedHalf` sau 2 giây, giữ ở đó; mẫu 80 ms: xuống tới `bypassed`; `overloaded` 1 giây: về thẳng `bypassed`; hồi phục có gấp đôi thời gian chờ; 3 lần `bypassed` trong 10 phút thì `suspended` tới `reset`; `ceiling == .fast` không bao giờ lên quá `fast`; mẫu có `duration` âm, bằng 0, cực lớn, thời điểm đi lùi không làm sập và không đổi bậc sai. Không đặt `#expect` trong vòng lặp lớn (bài học CI đã ghi).
- **Áp lực:** ngưỡng, độ trễ về `normal`, số âm.

### 3.9 Tiêu chí nghiệm thu PR 1

| # | Tiêu chí | Kiểm bằng |
| --- | --- | --- |
| 1 | Cảnh và bố cục cũ mã hoá giống hệt trước | Test so chuỗi JSON |
| 2 | Bản cũ đọc được cảnh, bố cục mới và vẽ camera nguyên khung | Test giải mã bỏ khoá lạ; test giá trị lạ |
| 3 | Người đã tách luôn có nền bên dưới | Ảnh chụp cảnh |
| 4 | Không cảnh nào xin tách thì nhu cầu tách rỗng | Test `InputDemand.cutouts` |
| 5 | Bộ điều tiết không bao giờ dao động nhanh hơn một lần đổi bậc mỗi 2 giây | Test tính chất trên chuỗi mẫu ngẫu nhiên có hạt giống cố định |
| 6 | `scripts/check.sh --quick` xanh; `scripts/ban-do.py --check` xanh | CI `core.yml` |

## 4. PR 2 (Mac): bộ tách người và bộ vẽ

Phác để PR 1 chừa đúng chỗ; chi tiết chốt khi làm, không cần đặc tả lại nếu không đổi hợp đồng.

- `PersonMatteSource` trong `Packages/TrinhChieuMedia/Sources/RenderEngine/`: hàng đợi riêng cho mỗi camera, lấy khung camera mới nhất (bỏ khung cũ, không xếp hàng), thu nhỏ còn 512 điểm bề ngang, chạy `VNGeneratePersonSegmentationRequest` ở mức do `CutoutGovernor` chỉ định, có thời hạn 100 ms mỗi lần gọi. Kết quả là kết cấu một kênh trong bể ba tấm, đổi nguyên tử; lõi dựng hình đọc tấm mới nhất, không khoá, không chờ.
- Chỉ chạy cho mã trong `InputDemand.cutouts`; hết nhu cầu 2 giây thì dừng (dùng lại nhịp của `CaptureSupervisor`).
- Bộ vẽ: mục `.input` có `cutout` nhân alpha với mặt nạ đã phóng (lọc song tuyến), làm mềm và co viền theo `CutoutTuning`, trộn theo thời gian với mặt nạ trước. Chưa có mặt nạ hoặc bậc `bypassed`: hệ số trộn về "nguyên khung" trong 0,3 giây. Bộ lọc của lớp (`LayerEffects`: bo góc, độ đục, bóng) áp sau như mọi lớp.
- Lỗi của Vision, camera mất, mặt nạ hỏng cỡ: chỉ vùng đó về nguyên khung hoặc giữ khung cuối theo quy tắc camera sẵn có; cảnh báo nhẹ qua `health`. Không `try!`, không ép mở.
- `OutputPressureMeter` lấy số khung rớt của đầu ra `program` từ `RenderStatistics`.
- Đo bắt buộc trước khi merge: MacBook M1 Pro và Mac mini M4, khi LED 4K đang chiếu, Zoom đang họp có gửi hình, đang ghi hình; ghi số khung LED rớt có và không tách nền, mức chiếm GPU bằng `powermetrics`. Kết quả ghi vào tệp đánh giá mục 3.4.
- Nhật ký dùng `Logger(.media, "PersonMatte")` (mã module theo `docs/ban-do-ma.md` mục 3).

## 5. PR 3 (Mac): giao diện, sau khi Phuoc duyệt mẫu

Mẫu bổ sung vào `design/input-sources.html` (công tắc "Tách nền" và ô "Mức" trong thẻ camera, nhãn "Thử nghiệm") và `design/looks.html` (công tắc "Tách nền" trong bảng thuộc tính của vùng camera; hai bố cục mới trong danh sách). Ô Zoom tab Gửi đi thêm hai dòng bố cục; dòng mờ kèm chú thích khi camera chính chưa bật "Tách nền". Cảnh báo của `CutoutNotice` hiện ở dải cảnh báo nhẹ sẵn có, không làm nhảy danh sách.

Danh sách thử tay (viết đủ ở PR 3): chọn "Người cạnh chữ", lên bài hát, xoá chữ, đổi Camera chính, rút cắm camera, tắt công tắc trên camera giữa buổi, chạy tải nặng cho tới khi tự về nguyên khung rồi tự hồi, mở bản ghi xem lại, so bản xem trước với cửa sổ Zoom trên máy khác.

## 6. Nhánh theo kết quả các phép đo còn chờ

| Phép đo | Kết quả | Việc làm |
| --- | --- | --- |
| Đoạn quay FX30 thật (chờ Phuoc) | Viền nhìn được | Bỏ nhãn "Thử nghiệm"; chốt số trong `CutoutTuning` |
| | Viền rung ở tóc, tay, micro | Tăng trộn theo thời gian và độ mềm viền trong `CutoutTuning` (không đổi mã); giữ nhãn "Thử nghiệm" |
| | Màn LED sau lưng bị nhận nhầm là người, hoặc người quá nhỏ trong khung | Khuyên trong bài trợ giúp: zoom camera vào người, dùng "vùng nguồn" cắt bớt LED. Nếu vẫn hỏng: giữ tính năng mặc định tắt, ghi `docs/de-xuat.md` phương án khoá màu (thêm case vào `InputCutout`, hợp đồng đã chừa chỗ) |
| Tải trên Mac mini M4 cùng LED, Zoom, ghi hình | `balanced` giữ được | Không đổi |
| | Chỉ `fast` giữ được | Đặt `cutoutQuality` mặc định `.fast` cho máy đó ở Cài đặt; bộ điều tiết vốn tự lùi nên không cần sửa mã |
| | Bật tách là LED rớt khung dù ở `fast` | `OutputPressure` đưa về `bypassed`; tính năng chỉ khuyên dùng khi không ghi hình hoặc không gửi ba luồng; ghi rõ trong bài trợ giúp |
| Mức chiếm GPU | Tranh GPU với vòng dựng hình LED | Ở PR 2 thử cho Vision chạy trên Neural Engine thay vì GPU nếu API của macOS 15 cho chọn thiết bị tính (tra tài liệu Apple lúc làm, chưa kiểm), rồi đo lại |

## 7. Không làm trong task này

Tách nền cho nguồn Zoom và cửa sổ; thay phông bằng ảnh riêng cho từng camera (đã làm được bằng cách đặt vùng ảnh bên dưới trong bố cục); khoá màu phông xanh; mức `accurate`; tách nhiều người thành từng lớp riêng; tách nền trên máy con 2b (máy con vẽ nguyên khung nếu có nguồn).
