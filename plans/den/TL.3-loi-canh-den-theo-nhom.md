# TL.3 Lõi Cảnh đèn theo nhóm: soạn, chạy, nhả, Tắt đèn, cần tổng, sổ trạng thái

**Đặc tả:** Fable 5.2 (2026-12-16) · **Code:** Opus 5.5 · **Phụ thuộc:** TL.1 và TL.2 PR 1 (PR #293) đã merge; **không** chờ TL.2 PR 2 (mục 8.3) · **Ước lượng:** 2,5 ngày · **Chạy:** Linux · **Chia PR:** hai PR (mục 11), được gộp nếu gọn · **Phạm vi:** bản gọn ở [README mục 0](README.md), thay dòng TL.3 của README mục 10 (bản đầy đủ).

Lời Phuoc (2026-12-11): "Có 6 đèn rgb và 12 đèn 2 màu. Có bộ chia tín hiệu dmx ra 6 dây đèn. Không muốn mua bộ chuyển. Đèn ko chỉnh gì nhiều nên gom lại tự động theo scene cũng đc. Xếp sau".

Sau task này lõi trả lời được trọn câu "bấm một Cảnh đèn thì từng đèn sáng thế nào, mờ trong bao lâu", lưu được cảnh ra tệp, mở lại sau khi thoát đột ngột là đúng đèn cũ. Chưa có giao diện (TL.4m, TL.5), chưa nối vào trang và mục (TL.8).

## 1. Mục tiêu và ranh giới

Có:

- **Cảnh đèn** (`LightScene`) đặt **độ sáng và màu cho từng Nhóm đèn**, kèm danh sách **sửa riêng một đèn**; thời gian mờ vào, mờ ra.
- Chạy, nhả, Tắt đèn, cần tổng qua một bộ điều phối `LightingController` nhận `LightingCommand`, phát `LightingState`.
- Lưu cảnh ở `lighting/scenes/<uuid>.json`; sổ trạng thái đèn `Journal/lighting.json`.
- Gom nhóm tự động theo loại đèn và bộ cảnh khởi đầu, để giàn 18 đèn của Phuoc dùng được ngay sau khi gán địa chỉ.

Không làm (hoãn theo README mục 0; định dạng và máy đèn không cấm làm lại về sau):

- Chuỗi đèn, Mẫu đèn, Bàn chỉnh đèn từng thuộc tính, hiệu ứng, làm nổi, pan và tilt trong cảnh.
- Nhiều Giàn đèn. Trường `rigID` vẫn ghi trong cảnh.
- Sửa `CoreModel`, `LibraryStore`, ứng dụng. `LightingSink` (giao thức phía `CoreModel`) thuộc TL.8.

## 2. Hiện trạng lõi (đối chiếu mã PR #293, 2026-12-16)

Những điểm của máy đèn mà đặc tả này dựa vào. Người code kiểm lại trước khi viết; chỗ nào đã khác thì dừng và hỏi.

| Điểm | Mã hiện có | Hệ quả cho TL.3 |
| --- | --- | --- |
| Đầu vào của máy | `LightingSnapshot` (giàn, loại đèn, `[ActiveSource]`, `grandMaster`, `blackout`, `revision`) | Bộ điều phối chỉ việc dựng ảnh chụp. Đổi `sources` thì tăng `revision`; chỉ đổi cần tổng thì giữ `revision` (máy không dựng lại bảng tra) |
| Trộn thuộc tính thường và màu | Chồng tuần tự: mỗi nguồn theo `(priority, activatedAt)` kéo giá trị về đích một đoạn bằng mức có mặt `f` | Hai nguồn nối nhau cho quãng mờ chéo thẳng, không cần máy nhớ nhịp trước |
| Độ sáng | Cùng mức ưu tiên: lấy lớn nhất (HTP). **Khác mức: mức cao kéo từ giá trị mức dưới về đích của nó theo `f`** | Cảnh nền mới phải đứng **cao hơn một mức** so với cảnh nền cũ thì độ sáng mới mờ chéo thẳng, kể cả khi mờ xuống (mục 5.2). Cùng mức thì mờ xuống bị giữ ở giá trị cũ rồi nhảy |
| Độ sáng ảo | Đèn có bộ phát màu mà không có kênh độ sáng: khoá `(đèn, đầu, .dimmer)` ảo, mặc định 1, nhân vào mọi kênh bộ phát kể cả khi kênh đó được đặt riêng | Đặt `.dimmer` cho mọi loại đèn theo cùng một cách |
| Màu | `LightValue.color` ở khoá `.color`; máy tự đổi ra RGB, RGBW, RGBA, CMY, trắng ấm lạnh. Kênh bộ phát đặt riêng (`.warmWhite`, `.coolWhite`…) thắng màu trộn | Đèn hai màu đặt thẳng hai kênh cho đúng ý (mục 4.2), không đi vòng qua RGB |
| Màu mặc định | Chưa nguồn nào đặt màu: kênh bộ phát về `defaultValue` (0) | Cảnh chỉ đặt độ sáng mà chưa từng có màu thì đèn LED vẫn tối. Xử lý ở mục 4.3 và 6 |
| Tắt đèn, cần tổng của máy | `blackout: Bool`, `grandMaster: Double`, áp tức thời | Tắt đèn có mờ làm bằng một nguồn ưu tiên cao (mục 5.4); `snapshot.blackout` để `false` |
| Nhả | `releasingSince`, `fadeOut`; `ActiveSource.isFinished(at:)` | Bộ điều phối tự tính lúc xong, không phụ thuộc `finishedReleases` của vòng gửi |
| Giá trị đặt cho cả đèn | Khoá `head == nil` lan cho mọi đầu chưa có giá trị riêng | Thành viên nhóm là cả đèn thì đặt một khoá |

## 3. Các quyết định, kèm phương án

### 3.1 Cảnh đèn lưu cái gì

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Theo Nhóm đèn, giá trị trừu tượng (độ sáng, màu hoặc sắc trắng), cộng danh sách sửa riêng từng đèn (khuyến nghị)** | Đúng lời "gom lại theo scene"; trình soạn một hàng mỗi nhóm; thêm, bớt, đổi loại đèn trong nhóm thì cảnh cũ vẫn đúng; tệp ngắn, đọc được bằng mắt | Không đặt được thuộc tính ngoài độ sáng và màu (chớp, pan): chấp nhận, giàn hiện tại không có |
| B. Từng đèn, từng thuộc tính (bản đầy đủ README 4.3) | Mạnh nhất | Trình soạn và tệp phình theo số đèn; thêm đèn vào nhóm phải sửa mọi cảnh; gấp đôi công |
| C. Chụp nguyên 512 byte DMX | Rẻ nhất | Đổi địa chỉ hay loại đèn là mọi cảnh sai; không sửa được bằng tay; không mờ đúng màu |

**Chọn A.** Về sau cần B thì thêm trường `attributes` vào `LightScene` (cộng thêm, không migration).

### 3.2 Chạy nhiều cảnh

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một Cảnh đèn nền, cảnh sau thay cảnh trước bằng mờ chéo; thêm loại Cảnh đèn chồng nằm trên nền, nhả được (khuyến nghị)** | Bấm cảnh nào thấy cảnh đó; "nhả" có nghĩa rõ (điệp khúc sáng lên rồi trả về, bật riêng đèn bục giảng trên mọi cảnh nền); máy đèn đã làm sẵn phần trộn | Hai loại cảnh: phải ghi rõ trên giao diện (TL.4m) |
| B. Chỉ một cảnh, không chồng; "nhả" là về cảnh trước | Đơn giản nhất | "Sáng lên ở điệp khúc" phải soạn thành cảnh riêng cho từng cảnh nền; về cảnh trước dễ nhầm khi bấm nhiều lần |
| C. Chồng tự do theo mức ưu tiên do người dùng đặt | Như bàn đèn chuyên nghiệp | Người trực tình nguyện khó đoán kết quả; trái lời "không chỉnh gì nhiều" |

**Chọn A.** Mặc định mọi cảnh là cảnh nền; cảnh chồng là lựa chọn nâng cao.

### 3.3 Nhóm không được nhắc trong cảnh

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Giữ nguyên như đang ra (khuyến nghị)**, và trình soạn mặc định đặt đủ mọi nhóm | Soạn được cảnh chỉ đổi đèn màu mà không đụng đèn trắng; cảnh đầy đủ thì bấm theo thứ tự nào cũng ra cùng kết quả | Cảnh thiếu nhóm cho kết quả tuỳ cảnh trước: báo ở `SceneValidator` (mức Gợi ý) và hiện dấu trên hàng nhóm |
| B. Về tối | Luôn cùng kết quả | Quên một nhóm là sân khấu tối một phần; không soạn được cảnh "chỉ đổi màu" |

**Chọn A**, đúng README mục 3.3.

### 3.4 Tắt đèn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Một nguồn ưu tiên cao nhất đặt độ sáng 0 cho mọi đèn không có cờ `keepsOnBlackout`, mờ vào 1 giây, bấm lại thì nhả 1 giây (khuyến nghị)** | Mờ êm, không cần sửa máy đèn; nhả là về đúng như trước từng byte; cảnh vẫn đổi được bên dưới trong lúc tối | Thêm một nguồn trong ảnh chụp |
| B. Cờ `snapshot.blackout` sẵn có | Một dòng mã | Cắt tức thời: sân khấu tối đột ngột, trái tinh thần quy tắc an toàn 1 |
| C. Thêm quãng mờ cho cờ `blackout` ngay trong máy đèn | Gọn về khái niệm | Sửa đường nóng vừa viết xong, thêm trạng thái theo thời gian vào máy |

**Chọn A.** Thời gian 0 giây vẫn cho phép (cắt).

### 3.5 Nơi đọc ghi tệp `lighting/`

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. `LightingStore` trong chính target `Lighting`, chỉ Foundation, nhận đường dẫn thư mục thư viện (khuyến nghị)** | Chuỗi Đèn không đụng `LibraryStore` (các chuỗi khác đang sửa); `Lighting` vẫn không phụ thuộc `CoreModel`; lỗi tệp đèn không chạm thư viện bài | Không tự có theo dõi tệp, thùng rác, Gói mang đi của `LibraryStore`: TL.5 kiểm Gói mang đi có chép `lighting/` không |
| B. Phần mở rộng `LibraryStore` (như TL.1 mục 1 ghi) | Một cửa đọc ghi cho cả thư viện | `LibraryStore` phải phụ thuộc `Lighting`; xếp hàng với mọi task sửa `LibraryStore` |

**Chọn A.** Đây là chỗ lệch có chủ đích so với TL.1 mục 1.

### 3.6 Khôi phục khi mở lại

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Luôn gửi lại trạng thái cuối | Đơn giản | Mở máy tuần sau là đèn tự bật theo cảnh tuần trước |
| **B. Tự gửi lại khi sổ còn mới (dưới 12 giờ, như `ShowJournal`); cũ hơn thì không gửi gì, chỉ báo "Cảnh đèn lần trước: …" để bấm chạy lại (khuyến nghị)** | Thoát đột ngột giữa buổi nhóm: mở lại là đúng đèn, không nháy; không bật đèn ngoài ý muốn | Thêm một quyết định lúc mở |
| C. Không bao giờ tự gửi | An toàn tuyệt đối | Sau crash phải bấm lại; khoảng trống tới lúc bấm tuỳ dây USB có giữ khung cuối không |

**Chọn B.**

## 4. Mô hình

Mọi kiểu `Sendable`, `Hashable`, `Codable`, giải mã khoan dung bằng `LenientContainer` như `LightRig`.

### 4.1 Kiểu dữ liệu

```swift
/// Màu của một hàng trong cảnh.
public enum LightTone: Sendable, Hashable, Codable {
    case color(LightColor)            // đèn màu
    case white(balance: Double)       // Sắc trắng: 0 ấm, 0,5 trung tính, 1 lạnh
}

/// Một "hàng" của trình soạn: thứ áp cho một nhóm hoặc một đèn. Trường nil là không đụng tới.
public struct LightLook: Sendable, Hashable, Codable {
    public var intensity: Double?     // 0...1
    public var tone: LightTone?
    public var isEmpty: Bool { intensity == nil && tone == nil }
}

public struct GroupLook: Sendable, Hashable, Codable { public var groupID: UUID; public var look: LightLook }
public struct FixtureLook: Sendable, Hashable, Codable { public var target: HeadRef; public var look: LightLook }

public struct LightScene: Sendable, Hashable, Codable, Identifiable {
    public static let currentSchemaVersion = 1
    public enum Stacking: String, Sendable, Codable { case base, overlay }   // Cảnh đèn nền, Cảnh đèn chồng

    public var schemaVersion: Int
    public var id: UUID
    public var name: String
    public var rigID: UUID?           // giàn lúc soạn; chưa dùng để lọc
    public var stacking: Stacking     // mặc định .base; chuỗi lạ đọc thành .base kèm ghi chú
    public var groups: [GroupLook]    // mỗi nhóm tối đa một dòng; dòng trùng: giữ dòng sau
    public var fixtures: [FixtureLook]   // sửa riêng một đèn, thắng nhóm
    public var fadeIn: Double         // giây, 0...300, mặc định 2
    public var fadeOut: Double?       // giây khi nhả; nil là bằng fadeIn
    public var position: Int          // thứ tự hiển thị, trùng thì theo tên rồi id
}
```

Trong tệp, `GroupLook` và `FixtureLook` ghi phẳng (`groupID`, `intensity`, `tone` cùng cấp); `tone` ghi `{"color": {"red":…,"green":…,"blue":…}}` hoặc `{"white": 0.35}`. Không dùng dạng mã hoá enum tự sinh (`_0`). Ví dụ:

```json
{
  "fadeIn": 2,
  "fixtures": [{ "fixtureID": "…", "intensity": 0 }],
  "groups": [
    { "groupID": "…", "intensity": 0.8, "tone": { "white": 0.35 } },
    { "groupID": "…", "intensity": 0.4, "tone": { "color": { "blue": 0.2, "green": 0.6, "red": 1 } } }
  ],
  "id": "…", "name": "Giảng luận", "position": 2, "schemaVersion": 1, "stacking": "base"
}
```

### 4.2 Đổi cảnh thành giá trị: `SceneResolver`

`SceneResolver.values(scene:rig:profiles:) -> [AttributeKey: LightValue]`, hàm thuần, kết quả không phụ thuộc thứ tự mảng trong tệp:

1. Duyệt nhóm theo **thứ tự của `rig.groups`** (đèn nằm trong hai nhóm: nhóm đứng sau trong Giàn đèn thắng), rồi tới `scene.fixtures` (thắng mọi nhóm; đặt cho một đầu thắng đặt cho cả đèn).
2. Với từng thành viên `HeadRef(fixtureID, head)` còn trong giàn và có loại, chế độ đọc được:
   - `intensity = i`: khoá `(đèn, đầu, .dimmer) = .level(i)`.
   - `tone = .color(c)`: khoá `(đèn, đầu, .color) = .color(c)`. Máy tự đổi ra bộ phát của đèn (đèn hai màu nhận màu thì theo công thức sẵn có của máy).
   - `tone = .white(balance: t)`:
     - Đèn có cả `.warmWhite` lẫn `.coolWhite`: `(…, .warmWhite) = .level(min(1, 2 × (1 − t)))`, `(…, .coolWhite) = .level(min(1, 2 × t))`. Trung tính là cả hai kênh hết cỡ: cùng quy ước "chuẩn hoá theo kênh lớn" của máy đèn, ưu tiên độ sáng tối đa (đổi sắc trắng thì tổng sáng đổi theo; ghi ở mục 12).
     - Đèn khác có bộ phát màu: `(…, .color) = .color(LightTone.rgb(forWhiteBalance: t))`, nội suy thẳng từng đoạn qua ba mốc: ấm `(1; 0,70; 0,40)`, trung tính `(1; 1; 1)`, lạnh `(0,75; 0,85; 1)`.
     - Đèn chỉ có độ sáng: bỏ qua `tone`.
3. Nhóm, đèn không còn trong giàn: bỏ qua, không lỗi (đã có `SceneIssue`). Số `NaN`, ngoài 0…1: kẹp.

Giới hạn đã biết: đặt độ sáng cho **một đầu** của đèn nhiều đầu có kênh độ sáng chung thì máy bỏ qua (không có khoá). Giàn hiện tại không có đèn nhiều đầu; ghi vào chú thích của hàm.

### 4.3 Hàm thuần đi kèm

- `SceneValidator.issues(scene:rig:profiles:allScenes:) -> [SceneIssue]`, mức và lời tiếng Việt theo mẫu `RigIssue`:
  - Chặn: tên rỗng.
  - Nên sửa: trỏ tới nhóm hoặc đèn không còn; cảnh không đặt gì; trùng tên với cảnh khác; hàng có độ sáng lớn hơn 0 cho đèn LED mà **không có màu**, và đây là cảnh nền ("Nhóm … chưa chọn màu: đèn có thể không sáng nếu trước đó chưa có cảnh nào đặt màu").
  - Gợi ý: cảnh nền bỏ trống một nhóm ("Nhóm … giữ nguyên theo cảnh trước"); cảnh nền đưa mọi đèn sân khấu về 0 ("Cảnh này làm tối sân khấu").
- `SceneEditing` (hàm thuần trả cảnh mới): `setLook(group:)`, `setLook(fixture:)`, `clearOverride(fixture:)`, `duplicate` (tên thêm "(bản sao)", `id` mới), `reorder(_:in:)` đánh lại `position` liền nhau.
- `LightLook.suggested(for group:rig:profiles:)`: giá trị khởi đầu cho hàng mới trong trình soạn: độ sáng 0,8; nhóm toàn đèn hai màu thì `.white(balance: 0.5)`, nhóm có đèn màu thì `.color(.white)`. Nhờ vậy cảnh soạn từ giao diện luôn có màu.
- `ScenePreview.swatches(scene:rig:profiles:) -> [GroupSwatch]` (tên nhóm, màu hiển thị dạng RGB, độ sáng, có sửa riêng không): cho nút cảnh ở ô Đèn và trình soạn vẽ đúng thứ sẽ ra đèn khi chưa cắm dây (cùng tinh thần "xem trước = LED"). Sắc trắng đổi ra RGB bằng `rgb(forWhiteBalance:)`.
- `GroupSuggestions.groups(for rig:profiles:) -> [FixtureGroup]`: gom tự động theo khả năng của chế độ kênh: "RGB" (có đỏ, lục, lam), "Hai màu" (chỉ trắng ấm và lạnh; tên theo mẫu `design/lighting.html` đã duyệt 17/12), "Đèn trắng" (chỉ độ sáng); thành viên xếp theo `number`; bỏ nhóm rỗng. `id` cố định theo loại nhóm (UUID hằng) để gọi lại không sinh trùng. TL.5 gọi khi giàn chưa có nhóm nào.
- `SceneTemplates.starter(rig:profiles:) -> [LightScene]`: năm cảnh nền dựng từ các nhóm tự gom, để lần đầu mở là có thứ bấm: "Sáng đều" (mọi nhóm 1, trung tính), "Giảng luận" (hai màu 0,9 trung tính hơi ấm 0,4; màu 0,3 ấm), "Thờ phượng" (hai màu 0,5 ấm 0,25; màu 0,8 lam tím), "Cầu nguyện" (hai màu 0,25 ấm 0,15; màu 0,2 hổ phách), "Nghỉ" (mọi nhóm 0,1 ấm). Tên và số là điểm khởi đầu, Phuoc sửa trong trình soạn.

## 5. Phát

### 5.1 Trạng thái phát

```swift
public struct RunningScene: Sendable, Hashable, Identifiable {
    public var id: UUID                    // mã lượt chạy, cũng là ActiveSource.id
    public var sceneID: UUID
    public var name: String                // chép lúc chạy: cảnh bị xoá vẫn hiện được tên
    public var own: [AttributeKey: LightValue]       // từ SceneResolver
    public var carried: [AttributeKey: LightValue]   // chỉ cảnh nền: giá trị kế thừa (mục 5.2)
    public var startedAt: Double           // giây theo LightingClock
    public var fadeIn: Double
    public var releasingSince: Double?
    public var fadeOut: Double
}

public struct LightingPlayback: Sendable, Hashable {
    public var base: RunningScene?
    public var outgoing: [RunningScene]    // cảnh nền đang bị thay, cũ trước; tối đa 8
    public var overlays: [RunningScene]    // tối đa 8, kể cả cái đang nhả
    public var preview: RunningScene?      // Xem thử trên đèn (mục 5.5)
    public var blackout: BlackoutRun?      // startedAt, fadeIn, releasingSince, fadeOut
    public var grandMaster: Double         // 0...1, mặc định 1
}
```

`LightingReducer.reduce(_ playback:, _ command:, context:) -> (LightingPlayback, [LightingEffect], [LightingNote])` là hàm thuần; `context` mang `now`, giàn, loại đèn, từ điển cảnh. Bộ thử ngẫu nhiên và mọi test phát chạy trên hàm này, không cần luồng.

### 5.2 Chạy Cảnh đèn nền

`runScene(id, fade:)` với cảnh `.base`:

1. `own = SceneResolver.values(...)`. `carried` = mọi khoá của `base.own ∪ base.carried` hiện tại mà `own` không đặt (**kế thừa**: nhóm không nhắc tới giữ nguyên). Chưa có cảnh nền thì `carried` rỗng.
2. Cảnh nền cũ chuyển vào cuối `outgoing` (giữ nguyên, **không** nhả). Cảnh mới thành `base` với `startedAt = now`, `fadeIn = fade ?? scene.fadeIn`.
3. `outgoing` quá 8: bỏ cái cũ nhất (bấm 9 cảnh trong một quãng mờ; chấp nhận một bước nhảy nhỏ).
4. Chạy lại đúng cảnh đang là nền, không còn `outgoing`, `own` không đổi: việc rỗng, ghi chú `.alreadyRunning`.

Vì cảnh mới phủ mọi khoá của các cảnh trước (nhờ `carried`) và đứng cao hơn một mức ưu tiên (mục 5.6), mọi thuộc tính, kể cả độ sáng, đi thẳng từ giá trị đang ra tới đích; bấm cảnh thứ ba giữa quãng mờ không nhảy.

**Dọn (`settle`)**: khi `now >= base.startedAt + base.fadeIn` thì xoá hết `outgoing`. Phép dọn **không được đổi một byte nào** của khung (test 9). Bộ điều phối gọi `settle` ở đầu mỗi lệnh và khi ứng dụng gọi `LightingController.settle()` (TL.5 gọi 4 lần mỗi giây). Luồng chính đứng thì chỉ là dọn chậm, đèn không đổi.

### 5.3 Cảnh đèn chồng và nhả

- `runScene` với cảnh `.overlay`: thêm vào `overlays` (`carried` rỗng). Đang chạy và chưa nhả: việc rỗng. Đang nhả: thêm lượt mới, lượt cũ nhả tiếp (có thể hơi trũng giữa chừng; chấp nhận). Quá 8: từ chối, ghi chú `.tooManyOverlays`.
- `releaseScene(id, fade:)`: đặt `releasingSince = now`, `fadeOut = fade ?? scene.fadeOut ?? scene.fadeIn` cho mọi lượt chồng của cảnh đó. `settle` gỡ lượt đã nhả xong.
- `releaseAllOverlays(fade:)`.
- **Nhả một cảnh nền bị từ chối** (ghi chú `.cannotReleaseBase`): một lệnh nhả không được làm tối hội trường. Muốn tối thì Tắt đèn, muốn đổi thì chạy cảnh nền khác.
- Giữa các cảnh chồng: độ sáng lấy lớn nhất, màu thì cảnh bật sau thắng (hành vi sẵn có của máy ở cùng mức ưu tiên).

### 5.4 Tắt đèn và cần tổng

- `setBlackout(true, fade:)`: tạo `BlackoutRun` (`fade` mặc định 1 giây). `setBlackout(false, fade:)`: nhả. `toggleBlackout`. Bật khi đang bật, tắt khi đang tắt: việc rỗng. Trong lúc Tắt đèn, mọi lệnh chạy cảnh vẫn nhận và chạy bên dưới: mở đèn lại là ra cảnh mới nhất.
- Nguồn của Tắt đèn đặt `.dimmer = 0` cho mọi đèn **không** có `keepsOnBlackout`; dựng lại khi giàn đổi.
- `setGrandMaster(x)`: kẹp 0…1, áp ngay, không tăng `revision`. Không làm mượt trong TL.3: kéo thanh trượt đã đủ mịn ở 40 nhịp mỗi giây; lệnh nhảy bậc từ trang (TL.8) nếu thấy gắt thì thêm quãng mờ cho cần tổng vào máy đèn ở task đó.
- Quy tắc an toàn 1 của README mục 7 (F1 không tắt đèn; nút Tắt đèn phải giữ 0,5 giây hoặc kèm `⇧`) là việc của giao diện và TL.8. Lõi chỉ bảo đảm không lệnh nào khác ngoài `setBlackout`, `toggleBlackout` tạo được nguồn Tắt đèn.

### 5.5 Xem thử trên đèn

Thay cho Bàn chỉnh đèn ở bản gọn: `preview(LightScene?)` đưa cảnh đang soạn (chưa lưu) lên đèn thật làm một nguồn nằm trên mọi cảnh, dưới Tắt đèn, mờ 0,3 giây; gọi lại với cảnh đã sửa thì thay nguồn (lượt cũ vào trạng thái nhả 0,3 giây); `preview(nil)` nhả. Không ghi sổ: mở lại sau crash không khôi phục bản xem thử. "Soạn không ra đèn" của README chính là không gọi `preview`.

### 5.6 Dựng ảnh chụp: `LightingSnapshotBuilder`

Hàm thuần `snapshot(playback:rig:profiles:revision:) -> LightingSnapshot`. Mỗi `RunningScene` thành một `ActiveSource` (`id` giữ nguyên qua các lần dựng, `values = carried` gộp `own`, `delay = 0`, `level = 1`):

| Lớp | `priority` | Ghi chú |
| --- | --- | --- |
| `outgoing[i]` | `i` | |
| `base` | `outgoing.count` | Luôn cao hơn mọi cảnh nền cũ. Sau khi dọn về 0: không đổi khung vì chỉ còn một nguồn trong dải |
| `overlays` | 1000 | |
| `preview` | 9000 | Không dùng `ActiveSource.programmerPriority`: Tắt đèn phải thắng |
| Tắt đèn | 10000 | |

`grandMaster` chép thẳng; `blackout = false`; `highlighted` rỗng. `revision` do bộ điều phối tăng mỗi khi tập nguồn, giàn hoặc loại đèn đổi.

Quy tắc an toàn 2 ("chưa có trạng thái thì không gửi gì"): bộ điều phối **không giao ảnh chụp nào** cho tới khi có ít nhất một nguồn (người dùng chạy cảnh, bật Tắt đèn, hoặc khôi phục từ sổ). Từ đó về sau luôn giao, kể cả khi hết nguồn.

## 6. Bộ điều phối, lệnh, trạng thái

```swift
public enum LightingCommand: Sendable, Hashable, Codable {
    case runScene(UUID, fade: Double?)
    case releaseScene(UUID, fade: Double?)
    case releaseAllOverlays(fade: Double?)
    case setGrandMaster(Double)
    case setBlackout(Bool, fade: Double?)
    case toggleBlackout
    case preview(LightScene?)
    case saveScene(LightScene)            // thêm hoặc sửa
    case deleteScene(UUID)
    case reorderScenes([UUID])
    case replaceRig(LightRig)             // TL.5: sửa Giàn đèn, nhóm
    case restoreLastSession               // chạy lại trạng thái trong sổ cũ (mục 7.3)
}
```

Tên case ổn định (README 4.1 quy tắc 5). `fade` kẹp 0…300.

```swift
@MainActor @Observable public final class LightingController {
    public init(clock: any LightingClock, sink: any LightingSnapshotSink,
                store: (any LightingStoring)?, journal: (any LightingJournaling)?)
    public private(set) var state: LightingState
    public func load(now: Date) async              // đọc giàn, loại đèn, cảnh, sổ; quyết khôi phục (mục 7.3)
    @discardableResult public func send(_ command: LightingCommand) -> [LightingNote]
    public func settle()
    public func prepareForExit(_ mode: ExitMode) -> Double   // .hold hoặc .fadeTo(sceneID); trả số giây cần chờ
}
```

- `send` chạy `LightingReducer`, cập nhật `state`, giao ảnh chụp cho `sink`, thực hiện hiệu ứng (`persistScene`, `deleteSceneFile`, `persistRig`, `journal`) ở nền qua `store`, `journal`. **Không đọc ghi đĩa trên luồng gọi.** Lỗi ghi thành `LightingNote`, không ném.
- Lệnh trỏ tới cảnh không còn: bỏ qua, ghi chú `.sceneMissing(id)` (quy tắc an toàn 6). `LightingNote` có lời tiếng Việt để tầng ứng dụng đưa vào `WarningCenter`.
- `saveScene` của cảnh **đang chạy**: tính lại `own` ngay (nền: như chạy lại với quãng mờ 0,5 giây; chồng: thay lượt, mờ 0,5 giây), để sửa cảnh là thấy trên đèn.
- `deleteScene` của cảnh đang chạy: đèn giữ nguyên (giá trị đã nằm trong `RunningScene`); `state` đánh dấu cảnh không còn.
- `replaceRig`: tính lại `own` của mọi lượt còn cảnh gốc, bỏ khỏi `carried` các khoá nay thuộc `own`; đèn không đổi giá trị thì không đổi byte.
- `prepareForExit(.hold)`: ghi sổ ngay, trả 0 (vòng gửi dừng theo `.hold` ở TL.2 PR 2). `.fadeTo(sceneID)`: chạy "Cảnh nghỉ" rồi trả `fadeIn` của nó (quy tắc an toàn 3; thiết lập nằm ở TL.5).

`LightingState` (chỉ đọc, cho giao diện): danh sách `SceneSummary` (id, tên, loại, `swatches`, số vấn đề) theo `position`; cảnh nền hiện tại và lượt chồng kèm `startedAt`, `fadeIn`, `releasingSince`, `fadeOut` (giao diện tự tính tiến độ theo `LightingClock`); `grandMaster`; `isBlackout`; `isPreviewing`; `rigIssues`; `recoveryOffer` (mục 7.3); `notes` gần nhất (tối đa 20). Giá trị đang ra từng đèn không nằm ở đây (đọc `LightingMeter` qua vòng gửi).

Hai giao thức nhỏ đặt trong `Lighting` để không phụ thuộc TL.2 PR 2:

```swift
public protocol LightingClock: Sendable { func now() -> Double }          // giây, đơn điệu; vòng gửi dùng CHÍNH đồng hồ này cho render(at:)
public protocol LightingSnapshotSink: Sendable { func submit(_ snapshot: LightingSnapshot) }
```

Kèm `MonotonicLightingClock` (đồng hồ đơn điệu của hệ thống) và `ManualLightingClock` (test). `LightingRunner` của TL.2 PR 2 nhận `LightingClock` và tuân `LightingSnapshotSink`; nếu PR đó vào trước với tên khác thì dùng lại tên của nó, không tạo cái thứ hai.

## 7. Tệp và sổ trạng thái

### 7.1 `LightingStore`

Actor trong `Lighting`, nhận `libraryRoot: URL`. Đọc `lighting/rig.json`, `lighting/profiles/*.json`, `lighting/scenes/*.json`; ghi nguyên tử (ghi tệp tạm rồi đổi tên). Mỗi tệp cảnh hỏng chỉ mất đúng cảnh đó: giữ tệp dưới tên `<tên>.bak`, trả `LightingDecodeNote`, các cảnh khác vẫn nạp. Thư mục `lighting/` chưa có: giàn rỗng, không lỗi. `schemaVersion` lớn hơn bản hiểu được: không nạp, không ghi đè (như TL.1 mục 4). Thêm `LightingFileKind.scene` và `LightingCodec.encode(_: LightScene)`, `decodeScene`. Xoá cảnh: chuyển tệp sang `lighting/scenes/.trash/` (giữ 20 tệp mới nhất), không xoá hẳn.

### 7.2 Sổ: `Journal/lighting.json`

`LightingJournal` (actor trong `Lighting`, theo mẫu `ShowJournal` nhưng không dùng chung mã để giữ `Lighting` chỉ phụ thuộc Foundation): `record(_:)` trả về ngay, gộp các lần gọi trong 0,5 giây, ghi nguyên tử; giữ bản trước ở `lighting.prev.json`; lỗi ghi nuốt và báo qua `warnings`. Cùng thư mục `Journal/` với `show.json` (ứng dụng truyền đường dẫn).

```swift
public struct LightingJournalEntry: Sendable, Hashable, Codable {
    public var schemaVersion: Int          // 1
    public var savedAt: Date
    public var rigID: UUID?
    public var base: JournalScene?         // sceneID, name, values (đã gộp carried và own)
    public var overlays: [JournalScene]    // chỉ lượt chưa nhả
    public var grandMaster: Double
    public var blackout: Bool
}
```

`values` ghi thành mảng sắp xếp ổn định `{fixtureID, head, attribute, level | color}`, khoá viết tường minh. Sổ ghi **giá trị đã tính**, không chỉ mã cảnh: khôi phục không phụ thuộc tệp cảnh còn hay đã bị sửa. Không ghi `outgoing`, `preview`, mốc thời gian phát.

Ghi khi tập nguồn, cần tổng hoặc Tắt đèn đổi; và ghi lại (đổi `savedAt`) mỗi 15 phút khi đang có nguồn, để buổi nhóm dài không làm sổ "cũ".

### 7.3 Khôi phục

`LightingRecovery.decide(entry:now:) -> .restore(LightingPlayback) | .offer(name: String) | .nothing`, hàm thuần:

- Không có sổ, sổ hỏng cả hai bản, hoặc sổ không có cảnh nền, cảnh chồng và không Tắt đèn: `.nothing`. Không giao ảnh chụp.
- `now − savedAt` dưới 12 giờ (và không âm quá 5 phút): `.restore`. Mọi lượt `startedAt = now`, `fadeIn = 0`: khung đầu tiên gửi đi là trạng thái cuối, không mờ từ 0. Tắt đèn đang bật thì vẫn bật.
- Cũ hơn: `.offer` (tên cảnh nền). `state.recoveryOffer` khác `nil`; lệnh `restoreLastSession` chạy lại với quãng mờ 2 giây. Lệnh chạy cảnh bất kỳ xoá lời mời.

Khoá trong sổ trỏ tới đèn không còn trong giàn: máy đèn bỏ qua, không lỗi.

## 8. Phạm vi mã và tài liệu

### 8.1 Tệp mới trong `Packages/TrinhChieuCore/Sources/Lighting/`

| Tệp | Nội dung |
| --- | --- |
| `Model/LightScene.swift` | `LightTone`, `LightLook`, `GroupLook`, `FixtureLook`, `LightScene` |
| `Scene/SceneResolver.swift` | mục 4.2 |
| `Scene/SceneValidator.swift`, `SceneEditing.swift`, `ScenePreview.swift` | mục 4.3 |
| `Scene/GroupSuggestions.swift`, `SceneTemplates.swift` | mục 4.3 |
| `Playback/LightingPlayback.swift`, `LightingReducer.swift`, `LightingSnapshotBuilder.swift` | mục 5 |
| `Playback/LightingCommand.swift`, `LightingState.swift`, `LightingController.swift`, `LightingClock.swift` | mục 6 |
| `Store/LightingStore.swift`, `LightingJournal.swift`, `LightingRecovery.swift` | mục 7 |

Sửa: `Codec/LightingCodec.swift` (thêm loại tệp `scene`). **Không sửa `Engine/LightingEngine.swift`**; nếu thấy cần sửa để đạt test thì ghi rõ lý do trong mô tả PR.

### 8.2 Tài liệu trong cùng PR mã

- `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ cộng thêm): "Cảnh đèn nền" (`LightScene.Stacking.base`), "Cảnh đèn chồng" (`.overlay`; không dùng: layer, overlay), "Nhả" (`release`; không dùng: release, off), "Sắc trắng" (`LightTone.white(balance:)`; không dùng: nhiệt độ màu, CCT), "Xem thử trên đèn" (`preview`). Ghi chú cạnh Chuỗi đèn, Mẫu đèn, Bàn chỉnh đèn: "hoãn ở bản gọn".
- `docs/dinh-dang-tep.md` mục 21: thêm `lighting/scenes/<uuid>.json` và `Journal/lighting.json`.
- `docs/kien-truc.md` mục 9: bảng dải ưu tiên của mục 5.6; quy tắc "bộ điều phối không giao ảnh chụp khi chưa có nguồn".
- `Sources/Lighting/CLAUDE.md` và `docs/ban-do-ma.md` (`scripts/ban-do.py --sync`; thêm dòng tra: "bấm Cảnh đèn mà đèn không đổi", "mở lại app đèn không về cảnh cũ", "đổi cảnh bị nháy").
- `.changes/TL.3-canh-den-theo-nhom.md` (`patch`: chưa có gì người dùng thấy), `plans/CHECKLIST.md` mục 4.6.

### 8.3 Quan hệ với TL.2 PR 2

Hai việc độc lập, làm theo thứ tự nào cũng được. Điểm nối duy nhất là `LightingClock` và `LightingSnapshotSink` (mục 6). Khi cả hai đã vào `main`, thêm một test gộp ở `LightingIOTests`: `LightingController` thật giao cho `LightingRunner` thật qua đường gửi giả lập, chạy cảnh mờ 1 giây, bên nhận thấy quãng mờ đúng.

## 9. Test

Đồng hồ giả, không ngủ. Giàn mẫu của Phuoc dựng trong test: 6 đèn "Đèn LED RGB" 3 kênh ở địa chỉ 1 đến 18, 12 đèn "Đèn LED trắng ấm lạnh" 2 kênh ở 19 đến 42, một đường DMX, hai nhóm tự gom.

1. `SceneResolver`: cảnh hai nhóm ra đúng khoá và giá trị; bảng viết tay cho sắc trắng 0; 0,25; 0,5; 0,75; 1 trên đèn hai màu (255/0; 255/128; 255/255; 128/255; 0/255 sau máy đèn ở độ sáng 1) và trên đèn RGB; sửa riêng một đèn thắng nhóm; đèn trong hai nhóm theo thứ tự giàn; đảo thứ tự mảng trong tệp cho cùng kết quả; nhóm và đèn không còn bị bỏ qua.
2. Qua máy đèn thật: cảnh "Giảng luận" ra đúng 42 byte; đèn RGB 3 kênh với độ sáng 0,5 và màu đỏ ra 128, 0, 0 (độ sáng ảo).
3. Mờ chéo nền: A (hai màu 1,0) sang B (hai màu 0,2) trong 2 giây: tại 0; 1; 2 giây ra 255; 153; 51 (sai số 1), đơn điệu, không giữ ở 255 rồi nhảy. Chiều mờ lên tương tự.
4. Bấm ba cảnh nền cách nhau 0,5 giây với quãng mờ 2 giây: mỗi nhịp 25 ms, không byte nào đổi quá 8 đơn vị.
5. Kế thừa: cảnh B chỉ đặt nhóm màu; chạy A rồi B: đèn hai màu giữ giá trị của A suốt quãng mờ và sau khi dọn.
6. Cảnh chồng: chạy trên nền, độ sáng lấy lớn nhất giữa hai cảnh chồng; nhả thì mờ về đúng nền; nhả cảnh nền bị từ chối và đèn không đổi; cảnh chồng thứ 9 bị từ chối.
7. Tắt đèn: mờ 1 giây về 0 trừ đèn `keepsOnBlackout`; trong lúc tối chạy cảnh khác; mở lại ra cảnh mới; bật hai lần liên tiếp là việc rỗng; thời gian 0 thì cắt ngay.
8. Cần tổng 0,5: độ sáng chia đôi; `revision` không tăng.
9. **Dọn không thấy được**: ở mọi thời điểm dọn hợp lệ, `render(at: now)` trước và sau `settle` cho khung giống hệt từng byte (cả sau quãng mờ nền, sau nhả cảnh chồng, sau nhả Tắt đèn).
10. Chưa có nguồn: `sink` không nhận ảnh chụp nào sau `load`, `setGrandMaster`, `saveScene`. Có nguồn rồi thì mọi lệnh đổi phát đều giao đúng một ảnh chụp.
11. Sổ: vòng mã hoá; `restore` rồi `render` cho đúng khung ổn định trước khi thoát (kể cả đang Tắt đèn, đang có cảnh chồng, cảnh gốc đã bị xoá); lượt đang nhả không được khôi phục; sổ 13 giờ tuổi ra `.offer`; `restoreLastSession` chạy lại; sổ ở tương lai quá 5 phút ra `.offer`.
12. `LightingJournal`: 100 lần `record` liên tiếp ghi không quá 3 lần; thư mục không ghi được thì không ném, có cảnh báo; `lighting.json` hỏng thì đọc `lighting.prev.json`.
13. `LightingStore`: ghi rồi đọc lại 20 cảnh; một tệp cảnh hỏng không làm mất 19 cảnh kia và được giữ `.bak`; `CorruptCorpus` 500 biến thể của một tệp cảnh và của `lighting.json`: không sập, không treo (thời hạn 2 giây mỗi tệp); tệp 0 byte; khoá lạ sống sót qua đọc rồi ghi; `schemaVersion` 99 không bị ghi đè.
14. `SceneValidator`: mỗi loại vấn đề một ca dương và một ca âm. `GroupSuggestions` trên giàn mẫu ra đúng hai nhóm 6 và 12 đèn, gọi hai lần không sinh trùng. `SceneTemplates.starter`: năm cảnh, không vấn đề mức Chặn hay Nên sửa, ảnh chụp JSON.
15. Sửa khi đang chạy: `saveScene` cảnh nền đang chạy thì đèn mờ 0,5 giây sang giá trị mới; `deleteScene` thì đèn giữ nguyên; `replaceRig` bỏ một đèn khỏi nhóm thì chỉ đèn đó đổi.
16. **Bộ thử ngẫu nhiên có hạt giống**: 2.000 chuỗi, mỗi chuỗi 200 lệnh ngẫu nhiên (kể cả mã cảnh lạ, `fade` âm, `NaN`, vô cực) xen bước thời gian ngẫu nhiên và `settle`; sau mỗi lệnh: không sập; `outgoing`, `overlays` trong giới hạn; ảnh chụp dựng được, mọi byte sau máy đèn trong 0…255; `settle` không đổi khung; với chuỗi không có `preview`, mọi `fade` từ 0,5 giây trở lên, không byte nào đổi quá 40 đơn vị giữa hai nhịp 25 ms (nhiều quãng mờ chồng nhau cộng tốc độ; một lỗi nhảy thật thường trên 100), trừ nhịp ngay sau khi `outgoing` bị cắt bớt vì quá 8.
17. Hiệu năng (chỉ cảnh báo, theo quy ước CI): `send(.runScene)` với 100 đèn, 20 cảnh dưới 1 ms bản release.

## 10. Tiêu chí xong

- CI `core` xanh; `scripts/check.sh --quick` đạt trước khi đẩy; lint độ bền sạch; `scripts/ban-do.py --check` khớp; độ phủ `Lighting` từ 90%.
- `Lighting` vẫn chỉ import Foundation (và Observation cho bộ điều phối, như `ShowController`), không phụ thuộc `CoreModel`; không cảnh báo strict concurrency trên Linux.
- Không `try!`, `fatalError`, ép mở; không đọc ghi đĩa trên luồng gọi `send`.
- Tài liệu mục 8.2 cập nhật trong cùng PR.
- Mô tả PR ghi mọi chỗ lệch đặc tả kèm lý do, và dòng "Lỗi CI đã gặp". Đặc tả thiếu hoặc mâu thuẫn với mã PR #293: dừng và hỏi, không tự suy luận lại kiến trúc.

Không đụng macOS nên không có danh sách thử tay. Bước nhìn bằng mắt đầu tiên là ở TL.5 (cần dây USB-DMX).

## 11. Chia PR

| PR | Nội dung | Công |
| --- | --- | --- |
| 1 | Mục 4 (mô hình, `SceneResolver`, kiểm, sửa, xem trước, gom nhóm, cảnh khởi đầu), `LightingStore`, loại tệp `scene`; test 1, 2, 13, 14 | 1 |
| 2 | Mục 5, 6, 7.2, 7.3 (phát, bộ điều phối, sổ, khôi phục); test 3 đến 12, 15 đến 17; tài liệu kiến trúc | 1,5 |

## 12. Giả định và điều cần Phuoc xác nhận sau (không chặn code)

| # | Giả định | Nếu sai thì đổi gì |
| --- | --- | --- |
| 1 | "Đèn 2 màu" là trắng ấm và trắng lạnh, hai kênh (**Phuoc xác nhận 2026-12-16**) | Chỉ đổi loại đèn gán trong giàn; `LightTone.color` vẫn dùng được cho đèn hai màu khác |
| 2 | Đèn RGB chạy chế độ 3 hoặc 4 kênh có sẵn trong `BuiltInProfiles` | Thêm chế độ kênh (TL.1), cảnh không đổi |
| 3 | Sắc trắng trung tính là cả hai kênh hết cỡ (sáng nhất; đổi sắc thì tổng sáng đổi tới gấp đôi) | Phuoc muốn độ sáng đều khi đổi sắc: đổi công thức ở `SceneResolver` thành `ấm = 1 − t`, `lạnh = t`, một dòng, cảnh đã lưu không cần chuyển đổi |
| 4 | Quãng mờ mặc định 2 giây; Tắt đèn 1 giây | Hằng số; về sau thành thiết lập ở Cài đặt › Đèn |
| 5 | Sổ dưới 12 giờ thì tự khôi phục | Hằng số `LightingRecovery.maxAge` |
| 6 | Tối đa 8 cảnh chồng cùng lúc | Hằng số |
| 7 | Tên năm cảnh khởi đầu và số của chúng | Sửa trong trình soạn; đổi bảng ở `SceneTemplates` |

Việc nối tiếp đã lộ ra từ đặc tả này: TL.4m cần vẽ hai loại cảnh (nền, chồng), dấu "giữ nguyên" trên hàng nhóm, công tắc "Xem thử trên đèn", lời mời "Cảnh đèn lần trước"; TL.5 kiểm Gói mang đi có chép `lighting/`, gọi `GroupSuggestions` và `SceneTemplates` khi giàn mới, gọi `settle()` 4 lần mỗi giây; TL.8 đặt `LightingSink` ở `CoreModel` với ba việc (chạy, nhả, cần tổng; bỏ "bước kế của Chuỗi đèn").
