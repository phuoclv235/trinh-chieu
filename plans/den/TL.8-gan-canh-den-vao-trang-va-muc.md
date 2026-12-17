# TL.8 Gắn Cảnh đèn vào trang chiếu, mục chương trình và Thao tác nhanh

**Đặc tả:** Fable 5.2 (2026-12-17 giờ VN) · **Code:** Opus 5.5 (mẫu: Sonnet 5.5) · **Phụ thuộc:** TL.3 (lõi Cảnh đèn, #293), TL.5 (nối ứng dụng, PR 1 đến 5), TD.4 (Hành động theo trang), TD.9 (Hành động theo mục, `ItemRestore`), TD.8 (Kiểm tra trước buổi nhóm), N11 (`sendDeviceCommand`, mẫu cho hành động không đổi `ShowState`), K1 (`ControlAction`) · **Ước lượng:** 4 ngày, bốn PR (mục 10) · **Chạy:** PR 1 và mẫu trên Linux, PR 2 và 3 trên Mac · **Tệp nguy hiểm:** `CoreModel/Document/SlideAction.swift` (cộng thêm, không cần migration), `docs/thuat-ngu.md`, `App/TrinhChieu/Environment/AppEnvironment.swift` (thứ tự khởi tạo)

Lời Phuoc: "Đèn ko chỉnh gì nhiều nên gom lại tự động theo scene cũng đc" (2026-12-11); "Cho phép cue slide với background, cue tiết mục với bố cục LED, với nhạc, các loại cue cần thiết để tiết mục mượt" (2026-12-15); "Ẩn toggle module đèn" (2026-12-16); "Ok. Làm hết, nhanh" (2026-12-17).

Sau task này: người trực bấm **một lần** vào tiết mục hay một trang là hình, nhạc **và đèn** đổi cùng lúc; rời tiết mục thì đèn về như trước. Đây là mốc "dùng được trong buổi nhóm" của mảng Đèn (README mục 0).

## 1. Mục tiêu và ranh giới

Có:

- Hai Hành động mới dùng được ở cả ba nơi sẵn có: **trang** (`Slide.actions`), **mục** (`ServicePlanItem.entryActions`), **Thao tác nhanh** (`Macro.steps`): "Chạy Cảnh đèn" và "Nhả Cảnh đèn chồng", kèm thời gian mờ tuỳ chọn.
- Đèn **trả lại khi rời mục** theo đúng công tắc "Trả lại như trước" của TD.9.
- `LightingSink`: đường duy nhất `ShowController` nói với mảng Đèn (kiến trúc mục 9, quy tắc 2).
- Kiểm tra trước buổi nhóm biết về đèn: Cảnh đèn đã xoá, chưa cắm dây, Tắt đèn đang bật, cần tổng gần 0.
- Bảng lệnh `⌘K` tìm được Cảnh đèn; phím tắt gán được cho chín Cảnh đèn đầu.
- Giao diện gắn nhanh: menu "Đèn" trong "Thêm hành động", dòng "Cảnh đèn" có sẵn ở bảng Hành động của mục, dấu đèn trên dòng mục, ô "Sắp đổi", kéo nút Cảnh đèn thả lên dòng mục.

Không làm (lý do ở mục 3 và 11):

- Trường `ServicePlanItem.lightSceneID` (README mục 6 từng ghi): thay bằng `entryActions`.
- Hành động đặt cần tổng, Tắt đèn, bước kế của Chuỗi đèn (`lightCueListGo`).
- Ô Cảnh đèn riêng ở Bảng bấm nhanh (`QuickTarget` mới): ghim qua Thao tác nhanh.
- Remote web điều khiển đèn. Hiệu ứng, Chuỗi đèn, bàn MIDI (TL.9, TL.11 vẫn hoãn).
- Sửa `Lighting`, `LightingIO` ngoài vài thuộc tính đọc (mục 6.1). `CoreModel` vẫn **không** import `Lighting`.

## 2. Hiện trạng (đối chiếu mã trên `main`, 2026-12-17)

| Điểm | Mã hiện có | Hệ quả cho TL.8 |
| --- | --- | --- |
| Hành động | `SlideAction` 17 kiểu; chạy ở `ShowController.perform(_:slideID:)` với trần `actionBudget`, lỗi vào `ShowState.failedActions`; kiểu lạ trong tệp bị bỏ từng phần tử (test từ TD.9) | Thêm kiểu mới là thay đổi cộng thêm: bản cũ mở tệp mới chỉ mất đúng hành động đèn |
| Mẫu "hành động ra ngoài" | `.sendDeviceCommand` + `DeviceCommandSink` (N11): không đổi `ShowState`, không vào sổ, Tập dượt giữ lại, khôi phục sau crash không gửi lại; `RecordingDeviceCommandSink` cho test | TL.8 đi đúng mẫu này, không nghĩ cơ chế mới |
| Hành động theo mục | `entryActions` chạy trong `goLive` theo thứ tự Cảnh của mục, nhạc, hành động của mục, hành động của trang; `leaveItem(touching:)`, `recordItemRestore` so `ShowState.restoreValue(key)` trước và sau | Trạng thái đèn **không nằm trong `ShowState`** nên không dùng được phép so này: cần bản ghi đèn riêng (mục 5.4) |
| Mảng Đèn | `LightingController.send(.runScene/.releaseScene)` trả `[LightingNote]`; `LightingState.base`, `.overlays`, `.scenes` (`SceneSummary`: `id`, `name`, `stacking`), `.grandMaster`, `.isBlackout`, `.isPreviewing`; nhả cảnh nền bị từ chối (`cannotReleaseBase`); tối đa 8 cảnh chồng | Đủ để nối; không thêm lệnh lõi |
| Ứng dụng | `LightingModule` (`AppEnvironment.lighting`): `pressScene`, `diagnostics`; mảng Đèn **mặc định tắt**, tắt thì `session == nil` | Mọi thứ của TL.8 phải im lặng khi công tắc tắt |
| Kiểm tra trước buổi nhóm | `PreflightContent.actionTargets` (đích hỏng của hành động), `PreflightMachineFacts` + `MachineFactsCheck` | Thêm một nhánh và một nhóm số liệu máy |
| Phím | `ControlAction` (hợp đồng JSON, chỉ thêm), `KeyBindingCatalog`, `AppEnvironment.perform(_:origin:)` | Thêm `lightScene(Int)` theo mẫu `look(Int)` |
| Giao diện | `SlideActionAddMenu` (dùng ở trình soạn, bảng Hành động của mục, quản lý Thao tác nhanh), `SlideActionText`, `ItemActionsSheet`, dấu trên dòng mục, ô "Sắp đổi", kéo thẻ lên dòng mục (TD.9 PR 2a, 2b) | Một menu thêm vào là có ở cả ba nơi |

## 3. Các lựa chọn lớn

### 3.1 Gắn đèn vào nội dung bằng gì

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Hai kiểu `SlideAction` mới (chọn)** | Một cơ chế cho trang, mục, Thao tác nhanh; thừa hưởng sẵn `⌥` chiếu trần, công tắc "Chạy hành động", trần 16, cô lập lỗi, Kiểm tra trước buổi nhóm, kéo thả, "Sắp đổi"; tệp cũ không đổi | Sửa một tệp nguy hiểm (cộng thêm); đèn không nằm trong `ShowState` nên phần trả lại phải viết riêng |
| B. Trường `lightSceneID` trên mục và trang (như `lookID`) | Dễ hiểu, một ô chọn | Cơ chế thứ hai song song TD.9; không nhả, không thời gian mờ, không vào được Thao tác nhanh; hai trường mới ở hai tệp định dạng |
| C. Coi đèn là một "thiết bị ngoài" của N11, gửi qua `sendDeviceCommand` | Không đổi `SlideAction` | Mã Cảnh đèn thành chuỗi trong lệnh thiết bị, không kiểm được khi đọc; không trả lại khi rời mục; người dùng phải khai một "thiết bị" cho chính Hệ thống |

Chọn A. Hệ quả: **bỏ** `ServicePlanItem.lightSceneID` của README mục 6; "Cảnh đèn khi vào mục" là một dòng có sẵn ở bảng Hành động của mục, ghi vào `entryActions`.

### 3.2 Rời mục thì đèn làm gì

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **a. Theo công tắc "Trả lại như trước" của mục (chọn):** cảnh nền về cảnh trước khi vào mục, cảnh chồng mục đã bật thì nhả; tay người thắng máy | Đúng lời hứa của TD.9 ("rời tiết mục thì mọi thứ trở về gọn gàng"); bài đặc biệt xong là đèn về đèn giảng mà không phải gắn thêm gì | Thêm bản ghi đèn trong `ItemRestore`; cần hai phép hỏi trạng thái đèn |
| b. Không trả; mục kế tự đặt | Rẻ nhất | Mỗi mục sau một tiết mục đều phải gắn Cảnh đèn, quên một mục là hội trường giữ đèn sân khấu suốt bài giảng |
| c. Công tắc trả lại riêng cho đèn | Linh hoạt | Hai công tắc cạnh nhau cho một ý; chưa có nhu cầu |

Chọn a.

### 3.3 Đang Đóng băng mà trang có hành động đèn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **Giữ lại, bỏ Đóng băng thì chạy (chọn)** | Đèn đi cùng hình: hội chúng không thấy đèn đổi khi LED còn đứng; bỏ Đóng băng là cả hai cùng tới đúng trang | Lệnh giữ nằm trong bộ nhớ, sập khi đang Đóng băng thì mất (đèn giữ cảnh cũ, an toàn) |
| Chạy ngay | Không cần bộ giữ | Đèn đổi trong khi hình đứng: lộ việc đang sửa |
| Bỏ hẳn | Đơn giản | Bỏ Đóng băng xong hình tới trang mới mà đèn sai |

### 3.4 Công tắc "Dùng điều khiển đèn" đang tắt mà chương trình có hành động đèn

Chọn: **bỏ qua im lặng** khi chiếu (không vào `failedActions`, không cảnh báo từng lần), Kiểm tra trước buổi nhóm nêu **một** dòng mức Biết thôi. Lý do: cùng một chương trình mở ở máy soạn không có đèn, hay Hội Thánh tạm quay về bàn đèn cũ, không được ồn cảnh báo. Khuyết: người quên bật công tắc chỉ biết qua Kiểm tra. Phương án kia (cảnh báo mỗi lần) ồn đúng lúc đang chiếu.

## 4. Mô hình dữ liệu (cộng thêm)

```swift
// CoreModel/Document/SlideAction.swift
/// Chạy một Cảnh đèn (TL.8). `fade` giây; `nil` là theo thời gian mờ của chính cảnh.
case runLightScene(UUID, fade: Double?)
/// Nhả một Cảnh đèn chồng (TL.8). `fade` `nil` là theo cảnh.
case releaseLightScene(UUID, fade: Double?)
```

- JSON (`docs/dinh-dang-tep.md` mục 14): `{"type": "runLightScene", "scene": "<uuid>", "fade": 2.5}` và `{"type": "releaseLightScene", "scene": "<uuid>"}`; `fade` chỉ ghi khi khác `nil`. Khoá mới `scene` trong `CodingKeys`.
- `validated`: `fade` không hữu hạn thành `nil`; kẹp `0...300` (bằng `LightScene.fadeRange`; viết hằng `SlideAction.lightFadeRange` trong `CoreModel`, có test so hai hằng ở test ứng dụng vì hai target không thấy nhau).
- `command()` trả `nil` (như `sendDeviceCommand`). `restoreKeys` trả rỗng (đèn đi đường riêng, mục 5.4).
- Không đổi `schemaVersion`, không migration, không `.bak`: tệp cũ đọc và ghi lại y nguyên; bản cũ mở tệp mới bỏ đúng phần tử lạ (đã có test khoan dung, thêm hai mẫu).

```swift
// CoreModel/Control/LightingSink.swift (mới)
public struct LightSceneRef: Sendable, Hashable { public var id: UUID; public var name: String; public var isOverlay: Bool }

public enum LightSceneDirectory: Sendable, Equatable {
    case unavailable                       // công tắc Đèn tắt, hoặc máy không có mảng Đèn
    case available([UUID: LightSceneRef])
}

public enum LightingSinkResult: Sendable { case applied, sceneMissing, rejected, unavailable }

@MainActor public protocol LightingSink: AnyObject {
    /// Cảnh nền đang chạy (không tính cảnh nền cũ đang mờ ra); `nil` khi chưa có.
    var baseSceneID: UUID? { get }
    /// Cảnh chồng đang chạy và chưa nhả.
    func isOverlayRunning(_ id: UUID) -> Bool
    /// Trả ngay; mọi việc mờ, gửi DMX là của mảng Đèn.
    func runScene(_ id: UUID, fade: Double?) -> LightingSinkResult
    func releaseScene(_ id: UUID, fade: Double?) -> LightingSinkResult
}
```

- `ShowContentProvider` thêm `func lightSceneDirectory() -> LightSceneDirectory`, mặc định `.unavailable`. Dùng cho: biết cảnh là nền hay chồng, Kiểm tra trước buổi nhóm, chữ hiển thị.
- `ShowController.init` thêm `lightingSink: (any LightingSink)? = nil` (tham số cuối, sau `deviceSink`). `RecordingLightingSink` cho test (ghi lệnh, giả trạng thái nền và chồng).
- `ItemRestore` thêm trường tuỳ chọn `light: LightRestore?` (thiếu trong sổ cũ là `nil`):

```swift
public struct LightRestore: Sendable, Equatable, Codable {
    public var baseBefore: UUID?     // cảnh nền lúc vào mục; nil là chưa có cảnh nền
    public var baseSet: UUID?        // cảnh nền mục đã đặt; nil là mục không đặt nền
    public var overlaysStarted: [UUID]   // cảnh chồng mục đã bật mà trước đó chưa chạy
}
```

- `ControlAction.lightScene(Int)`: Cảnh đèn thứ mấy theo thứ tự ở ô Đèn, 0 là cảnh đầu. JSON `{"type": "lightScene", "index": 0}`. `isRemoteSafe` là `false`, `isSafeWhileTyping` là `false`, không có phím mặc định.

## 5. Hành vi ở lõi (`ShowController`)

### 5.1 Chạy một hành động đèn

Trong `perform(_:slideID:)`, hai nhánh mới theo thứ tự kiểm:

1. Trừ `actionBudget` như mọi hành động.
2. `state.isRehearsal`: bỏ, không phải lỗi (Tập dượt không đụng đèn, như lệnh thiết bị).
3. Không có `lightingSink`, hoặc `provider.lightSceneDirectory()` là `.unavailable`: bỏ im lặng (mục 3.4).
4. Cảnh không có trong danh mục: ghi `failedActions`, làm tiếp phần còn lại.
5. `releaseLightScene` trỏ tới Cảnh đèn **nền**: ghi `failedActions` (lệnh nhả không được làm tối hội trường).
6. Còn lại: **xếp vào bộ giữ** `pendingLight` (mục 5.2), không gọi nơi nhận ngay.

Không nhánh nào đổi `ShowState` ngoài `failedActions`; không gì vào Sổ trạng thái; khôi phục sau crash (TR.2) không chạy lại. Mảng Đèn có sổ riêng (`Journal/lighting.json`) nên mở lại là đúng đèn cũ.

### 5.2 Bộ giữ: một lần bấm, một lần đổi đèn

`pendingLight` là mảng lệnh trong bộ nhớ của `ShowController` (không `Codable`, không nằm trong `ShowState`).

- **Gộp:** khi xếp lệnh chạy cảnh nền, bỏ mọi lệnh chạy cảnh nền đã xếp trước (cái sau thắng: trang thắng mục). Lệnh chạy và nhả của **cùng** một cảnh chồng: chỉ giữ lệnh sau cùng. Nhờ vậy vào mục có đèn A mà trang đầu có đèn B thì mảng Đèn chỉ nhận B, không mờ chéo hai lần.
- **Xả:** ở cuối mỗi lệnh ngoài cùng của `send(_:)`, cùng chỗ giao cảnh hình, nếu không Đóng băng. Thứ tự xả: nhả cảnh chồng, chạy cảnh nền, chạy cảnh chồng. Kết quả `.sceneMissing`, `.rejected` (ví dụ đã đủ 8 cảnh chồng) ghi `failedActions`; `.unavailable` bỏ im lặng. "Cảnh đang chạy rồi" là `.applied`.
- **Đóng băng:** không xả; lệnh mới tiếp tục gộp vào bộ giữ. Bỏ Đóng băng (`setFreeze(false)`) thì xả. Bật Tập dượt thì xoá bộ giữ.
- **Trần:** bộ giữ tối đa 16 lệnh (bằng trần hành động của một nơi); vượt thì bỏ lệnh cũ nhất không phải cảnh nền.
- Nơi nhận trả ngay: `runScene` chỉ là một lần `LightingController.send`, không đọc đĩa, không chờ dây. Đường đổi trang không thêm việc chặn (độ bền mục 5).

### 5.3 Thứ tự và các công tắc sẵn có

- Thứ tự trong một lần lên màn giữ nguyên TD.9: Cảnh của mục, nhạc của mục, `entryActions`, hành động của trang. Đèn nằm trong hai nhóm sau.
- `⌥` bấm (chiếu trần) và công tắc "Chạy hành động" tắt: không hành động nào chạy, kể cả đèn (đã có ở `runActions`).
- Thao tác nhanh bấm tay (Bảng bấm nhanh, `⌘K`, phím, Mốc trên video): các bước đèn chạy như trên. Thao tác nhanh gọi từ remote web cũng chạy bước đèn (remote đã được phép `runMacro`); remote **không** có nút đèn trực tiếp.
- Mục media có lớp chiếu (`cueLayeredMedia`): `entryActions` chạy như hiện nay, đèn cũng chạy; không có bản trả lại (lệch sẵn có của TD.9: trang chữ không đổi nên không có lúc "rời mục").
- F1 (Xoá tất cả) và mọi lệnh xoá lớp **không đụng đèn** (README mục 7 quy tắc 1).

### 5.4 Trả lại khi rời mục

Khi vào mục có `restoresOnLeave` và có ít nhất một hành động đèn được xếp (tính cả bước của Thao tác nhanh trong `entryActions`; **không** tính hành động của trang):

- Ghi `LightRestore`: `baseBefore = sink.baseSceneID` (đọc trước khi xếp lệnh), `baseSet` là cảnh nền cuối cùng mục xếp, `overlaysStarted` là các cảnh chồng mục xếp chạy mà `sink.isOverlayRunning` lúc đó là `false`.
- `ItemRestore` được lập cả khi `changes` rỗng nhưng `light` khác `nil`.
- Đang Đóng băng lúc vào mục: vẫn ghi như trên (giá trị "trước" là đèn thật đang sáng, đúng thứ cần trả về).

Khi rời mục (`leaveItem`), sau phần trả hình, tiếng:

- **Cảnh nền:** nếu `baseSet != nil`, `baseBefore != nil`, `sink.baseSceneID == baseSet` (người trực chưa tự bấm cảnh khác: tay người thắng máy) và mục sắp vào không tự đặt cảnh nền: xếp `runScene(baseBefore, fade: nil)` vào bộ giữ. `baseBefore == nil` thì **giữ nguyên** (không có lệnh nào đưa hội trường về tối).
- **Cảnh chồng:** mỗi cảnh trong `overlaysStarted` còn đang chạy và mục sắp vào không tự chạy nó: xếp `releaseScene(id, fade: nil)`.
- **Mang sang:** mục sắp vào có đặt cảnh nền thì bản ghi của nó lấy `baseBefore` gốc của mục đang rời (như `carried` của TD.9), để rời mục sau vẫn về đúng đèn ban đầu.
- Không có nơi nhận, hoặc danh mục `.unavailable`: bỏ qua, xoá bản ghi.
- Cảnh `baseBefore` đã bị xoá: nơi nhận trả `.sceneMissing`; **không** ghi `failedActions` cho lệnh trả lại (không phải hành động của người soạn), đèn giữ nguyên.
- Chiếu nguồn ngoài chương trình không tính là rời mục; mục cũ chỉ có `lookID` không có `restoreOnLeave` giữ cách chạy cũ (cả hai thừa hưởng TD.9).

Mở lại sau crash: `ItemRestore.light` đọc lại từ Sổ trạng thái, mảng Đèn tự khôi phục từ sổ của nó; rời mục sau đó so với trạng thái đèn thật, đúng như trước khi sập.

### 5.5 Kiểm tra trước buổi nhóm

Nội dung (`PreflightContent.actionTargets`, tính cả bước Thao tác nhanh):

| Tình huống | Mức | Lời |
| --- | --- | --- |
| Danh mục `.available`, hành động trỏ tới Cảnh đèn không còn | Nên sửa (đích hỏng `lightScene:<uuid>`, gộp theo trang hay mục như các đích hỏng khác) | "Cảnh đèn đã xoá: hành động đèn ở … sẽ bị bỏ qua." |
| Danh mục `.available`, "Nhả" trỏ tới Cảnh đèn nền | Nên sửa | "… là Cảnh đèn nền, không nhả được." |
| Danh mục `.unavailable`, chương trình có ít nhất một hành động đèn | Biết thôi, **một dòng** cho cả chương trình | "Chương trình có N hành động đèn nhưng điều khiển đèn đang tắt trên máy này: đèn sẽ không đổi." |

Máy (`PreflightMachineFacts.lighting: LightingFacts?`, `nil` khi công tắc tắt; `MachineFactsCheck`):

| Số liệu | Mức | Lời |
| --- | --- | --- |
| Dây USB-DMX không nối, chương trình **có** hành động đèn | Nên sửa | "Chưa thấy dây USB-DMX: hành động đèn vẫn chạy nhưng đèn không nhận." |
| Dây không nối, chương trình không có hành động đèn | Biết thôi | "Chưa thấy dây USB-DMX." |
| Giàn đèn có vấn đề (`rigIssueCount > 0`) | Nên sửa | "Giàn đèn có N vấn đề (Cài đặt › Đèn)." |
| Tắt đèn đang bật | Nên sửa | "Tắt đèn đang bật: Cảnh đèn chạy nhưng sân khấu vẫn tối." |
| Cần tổng dưới 10% | Nên sửa | "Cần tổng đèn đang ở N%." |
| Đang Xem thử trên đèn | Biết thôi | "Đang xem thử một Cảnh đèn chưa lưu." |

Không điểm nào ở mức Chặn: đèn hỏng không được cản việc chiếu.

## 6. Nối vào ứng dụng (PR 2, Mac, không thêm giao diện)

### 6.1 Cầu nối

- `App/TrinhChieu/Lighting/LightingShowBridge.swift`: lớp `@MainActor` tuân `LightingSink`, giữ yếu `LightingModule`. `runScene` và `releaseScene` gọi `session.controller.send(...)` rồi đổi `[LightingNote]` ra `LightingSinkResult`: `sceneMissing` → `.sceneMissing`; `tooManyOverlays`, `cannotReleaseBase` → `.rejected`; `alreadyRunning`, `notRunning`, rỗng → `.applied`; không có phiên hoặc `phase != .running` → `.unavailable`. Ghi nhật ký mã `light`, một dòng mỗi lệnh ("Trang chạy Cảnh đèn …").
- Lệnh từ trang, mục **không** bấm `pressScene` (hàm đó bật tắt cảnh chồng theo kiểu nút): hành động chạy là chạy, nhả là nhả.
- `baseSceneID`, `isOverlayRunning` đọc `LightingState.base`, `.overlays` (bỏ dòng có `releasingSince`).
- Danh mục: `AppContentProvider.lightSceneDirectory()` dựng từ `LightingState.scenes`; công tắc tắt thì `.unavailable`.
- `LightingModule.Diagnostics` thêm `isBlackout`, `grandMaster`, `isPreviewing` cho `LightingFacts`.
- `AppEnvironment`: tạo cầu nối **trước** `ShowController` (cầu nối chỉ giữ yếu `LightingModule`, không cần phiên đèn đã chạy), truyền `lightingSink:`. Bật tắt công tắc Đèn giữa buổi không dựng lại `ShowController`: cầu nối tự trả `.unavailable` khi không có phiên.
- Dây rút giữa buổi: lệnh vẫn `.applied` (bộ điều phối nhận, vòng gửi tự nối lại, cắm lại là đúng cảnh mới nhất). Cảnh báo rớt dây đã có ở `WarningCenter.lightingProblem`.

### 6.2 Chữ và phím (cùng PR 2, theo mẫu chữ sẵn có, không bố cục mới)

- `SlideActionText`: "Đèn: chạy Cảnh "Thờ phượng"", thêm " · mờ 3 giây" khi có `fade`; "Đèn: nhả Cảnh "Điệp khúc""; cảnh không còn: "Đèn: Cảnh đèn đã xoá"; công tắc tắt: "Đèn: Cảnh đèn (điều khiển đèn đang tắt)". Biểu tượng `lightbulb`.
- `failedActions` có hành động đèn: cảnh báo nhẹ sẵn có đọc "Không chạy được Cảnh đèn …".
- `AppEnvironment.perform(.lightScene(i), origin:)`: gọi `lighting.pressScene` với cảnh thứ `i`; công tắc tắt hoặc không có cảnh thứ `i` thì không làm gì. Đang Khoá vẫn chạy (như các phím chiếu); đang Tập dượt **không** chạy.

## 7. Giao diện (PR 3, Mac, sau khi mẫu được duyệt)

Mọi mục dưới đây chỉ hiện khi công tắc "Dùng điều khiển đèn" bật. Tắt công tắc: không menu, không dấu, không lệnh `⌘K`, không nhóm phím; hành động đèn đã gắn vẫn hiện trong danh sách hành động với dòng chữ mờ ở mục 6.2 (để người soạn biết nó tồn tại và xoá được).

1. **Menu "Thêm hành động" › Đèn** (`SlideActionAddMenu`, có ở trình soạn, bảng Hành động của mục, quản lý Thao tác nhanh): phần "Chạy Cảnh đèn" liệt kê mọi cảnh theo thứ tự ô Đèn, mỗi dòng có dải màu nhóm và nhãn "Chồng" như `SceneButton`; phần "Nhả Cảnh đèn chồng" chỉ liệt kê cảnh chồng. Chưa có cảnh nào: dòng "Chưa có Cảnh đèn" và "Soạn cảnh…".
2. **Dòng hành động đèn** trong danh sách: chữ mục 6.2 và ô chọn thời gian mờ: Theo cảnh (mặc định), Cắt ngay, 1, 2, 3, 5, 10 giây.
3. **Bảng Hành động của mục:** dòng có sẵn "Cảnh đèn" đứng sau ba dòng Cảnh đầu ra, Nền, Nhạc: một ô chọn "Không đổi" hoặc một Cảnh đèn nền. Chọn là thêm hay thay hành động `runLightScene` cảnh nền **đầu tiên** trong `entryActions`; "Không đổi" là xoá nó. Cảnh chồng thêm qua "Thêm hành động".
4. **Dấu trên dòng mục:** thêm dấu đèn; câu đọc bằng lời nối thêm "đèn sang Cảnh Thờ phượng" hoặc "bật đèn chồng Điệp khúc".
5. **Ô "Sắp đổi":** thêm dòng đèn theo cùng lời.
6. **Kéo thả:** kéo một nút Cảnh đèn ở ô Đèn thả lên dòng mục là gắn vào mục (cảnh nền thay cảnh nền đang gắn, cảnh chồng thêm mới); Hoàn tác được; đang Khoá không nhận. Chuột phải nút Cảnh đèn › "Gắn vào mục đang chọn". Bấm nút như thường vẫn là chạy cảnh.
7. **Ô Đèn:** dòng "đang sáng" thêm chữ nhỏ "theo mục …" khi cảnh nền hiện tại do một mục đặt (`ShowState.itemRestore?.light?.baseSet` trùng cảnh đang chạy).
8. **Bảng lệnh `⌘K`:** "Cảnh đèn: <tên>" cho từng cảnh (bấm như `pressScene`), "Nhả mọi Cảnh đèn chồng"; nhận từ khoá không dấu "den", "canh den", "light".
9. **Cài đặt › Phím tắt:** nhóm "Đèn", chín dòng "Cảnh đèn 1" đến "Cảnh đèn 9" (kèm tên cảnh hiện ở vị trí đó), mặc định chưa gán. Tắt đèn **không** gán phím được (phải giữ 0,5 giây hoặc `⇧` bấm, README mục 7).
10. **Xoá Cảnh đèn** (cửa sổ Cảnh đèn): hộp hỏi nêu số nơi đang dùng trong chương trình đang mở và trong Thao tác nhanh ("đang gắn ở ít nhất N nơi; các hành động đó sẽ bị bỏ qua"). Đếm bằng hàm lõi `LightSceneUsage.count(of:plan:macros:documents:)` trên dữ liệu đã nạp; không quét cả thư viện.

Bảng bấm nhanh: muốn một ô đèn thì tạo Thao tác nhanh có bước đèn rồi ghim (đã có sẵn); không thêm kiểu ô mới.

## 8. Mẫu giao diện (PR M)

Sonnet 5.5, Linux, chỉ giao diện tối, 1280, 1512, 1920; dùng lại `tokens.css`, `ui.css`, không màu hay kiểu mới.

| Tệp, trạng thái | Vẽ gì |
| --- | --- |
| `design/service-flow.html?state=item-actions-light` | Bảng Hành động của mục có dòng "Cảnh đèn", một dòng hành động đèn kèm ô thời gian mờ, menu "Thêm hành động › Đèn" đang mở; dòng mục có dấu đèn; ô "Sắp đổi" có dòng đèn |
| `design/service-flow.html?state=item-actions-light-off` | Cùng bảng khi công tắc Đèn tắt: dòng hành động đèn chữ mờ, không có menu Đèn |
| `design/lighting.html?view=live&state=cue` | Ô Đèn: dòng "theo mục Thánh ca 2", một nút Cảnh đèn đang được kéo, menu chuột phải "Gắn vào mục đang chọn" |
| `design/settings-shortcuts.html?state=lighting` | Nhóm "Đèn" chín dòng |

Ảnh vào `design/screenshots/` và `/mnt/project-files/den-tl8m/`. PR 3 chỉ mở khi Phuoc duyệt mẫu; PR 1 và PR 2 không chờ.

## 9. Test và thử tay

**PR 1, bắt buộc (Linux, `RecordingLightingSink`):**

1. Tệp cũ khứ hồi y nguyên; hai kiểu mới khứ hồi; `fade` vô hạn, âm, quá 300; kiểu lạ cạnh kiểu đèn bị bỏ từng phần tử.
2. Trang có đèn: bấm trang, nơi nhận nhận đúng một lệnh; `⌥` bấm, "Chạy hành động" tắt, Tập dượt: không lệnh nào.
3. Mục đèn A, trang đầu đèn B (đều nền): nơi nhận chỉ nhận B. Chạy rồi nhả cùng một cảnh chồng trong một lần bấm: chỉ lệnh sau.
4. Không có nơi nhận; danh mục `.unavailable`: không lệnh, `failedActions` rỗng. Cảnh không còn: `failedActions` có đúng hành động đó, hình vẫn đổi.
5. Nhả cảnh nền: `failedActions`. Nơi nhận trả `.rejected`: `failedActions`.
6. Đóng băng: bấm ba trang có đèn, nơi nhận chưa nhận gì; bỏ Đóng băng, nhận đúng cảnh nền cuối. Bật Tập dượt khi đang giữ: bộ giữ rỗng.
7. Trả lại: vào mục (nền X sang A, bật chồng O), rời mục: nhận `runScene(X)`, `releaseScene(O)`. Người trực đổi nền sang Y giữa mục: không trả nền. `baseBefore` rỗng: không lệnh nền. Mục kế tự đặt nền B: không trả X ở giữa, rời mục kế thì về X. `restoreOnLeave` là `false`: không trả. Chồng O đã chạy từ trước khi vào mục: không nhả khi rời.
8. Khôi phục sau crash: `ItemRestore.light` khứ hồi qua sổ; khôi phục không gọi nơi nhận; rời mục sau khôi phục trả đúng. Sổ cũ không có `light` đọc được.
9. Thao tác nhanh có bước đèn: bấm tay chạy; gắn vào mục thì tính vào bản trả lại.
10. Kiểm tra trước buổi nhóm: ba tình huống nội dung, sáu số liệu máy; công tắc tắt và không có hành động đèn thì không dòng nào.
11. `ControlAction.lightScene` khứ hồi JSON; không thuộc `isRemoteSafe`.
12. Bộ thử lệnh ngẫu nhiên 20 hạt giống sẵn có thêm hành động đèn: bất biến "mỗi lần bấm nhiều nhất một lệnh chạy cảnh nền", "Tập dượt không có lệnh nào", "không lệnh nào khi không có nơi nhận".
13. Thời gian: 10.000 lần đổi trang có hành động đèn với nơi nhận giả, p95 không chậm hơn bộ không đèn quá 5% (nhân `CorpusBudget.timeFactor`, theo CI-28; tách bước hiệu năng như các test p95 khác).

**PR 2 (test ứng dụng):** bảng đổi `LightingNote` ra `LightingSinkResult`; công tắc tắt trả `.unavailable`; `SlideAction.lightFadeRange == LightScene.fadeRange`; `Diagnostics` ra `LightingFacts`.

**Thử tay trên Mac (kèm PR 3; bước ghi [dây] chờ Phuoc có dây USB-DMX, các bước khác xem bằng dải màu ở ô Đèn):**

1. Bật "Dùng điều khiển đèn", gắn Cảnh đèn "Thờ phượng" cho một bài bằng dòng "Cảnh đèn" ở bảng Hành động của mục; dòng mục hiện dấu đèn.
2. Bấm trang đầu của bài: hình, nhạc đổi và ô Đèn chuyển sang "Thờ phượng", có chữ "theo mục …". [dây] Đèn thật mờ sang cảnh mới, không nháy.
3. Sang mục kế không gắn đèn: ô Đèn về cảnh trước đó.
4. Giữa bài tự bấm một cảnh nền khác rồi sang mục kế: đèn **giữ** cảnh vừa bấm.
5. Gắn cảnh chồng "Điệp khúc" vào trang điệp khúc và "Nhả" vào trang kế: bấm qua lại, nhãn "Chồng" bật tắt đúng.
6. Đóng băng, bấm sang trang có đèn: ô Đèn chưa đổi; bỏ Đóng băng: hình và đèn cùng đổi.
7. `⌥` bấm trang có đèn, rồi bật Tập dượt và bấm: đèn không đổi.
8. Xoá Cảnh đèn đang gắn: hộp hỏi nêu số nơi dùng; bấm trang đó: hình vẫn lên, có cảnh báo nhẹ; Kiểm tra trước buổi nhóm nêu "Cảnh đèn đã xoá".
9. Tắt công tắc Đèn: menu Đèn, dấu, nhóm phím biến mất; bấm trang có đèn không cảnh báo; Kiểm tra nêu một dòng Biết thôi.
10. [dây] Rút dây giữa bài, bấm sang mục có đèn, cắm lại: trong 2 giây đèn lên đúng cảnh của mục đang chiếu; hình không khựng lúc rút, lúc cắm.

## 10. Chia PR

| PR | Việc | Chạy | Model | Công | Chờ |
| --- | --- | --- | --- | --- | --- |
| 1 | Lõi: hai kiểu `SlideAction`, `LightingSink`, `LightSceneDirectory`, bộ giữ, Đóng băng, `LightRestore`, Kiểm tra trước buổi nhóm, `ControlAction.lightScene`, `KeyBindingCatalog`, `LightSceneUsage`; `docs/dinh-dang-tep.md` mục 14, `docs/thuat-ngu.md`, `docs/kien-truc.md` mục 9 (quy tắc 2: còn hai việc chạy và nhả; sơ đồ ghi "2 lệnh phát") | Linux | Opus 5.5 | 1,5 | TL.5 PR 5 merge (không chung tệp, chỉ để `main` ổn) |
| M | Mẫu mục 8 | Linux | Sonnet 5.5 | 0,5 | Song song PR 1; rồi chờ Phuoc duyệt |
| 2 | Mac nối: `LightingShowBridge`, `AppEnvironment`, danh mục, số liệu máy, chữ, `perform(.lightScene)` | Mac | Opus 5.5 | 0,75 | PR 1 |
| 3 | Mac giao diện mục 7 | Mac | Opus 5.5 | 1,25 | PR 2 và mẫu được duyệt |

Tổng 4 ngày (README mục 0 ghi 3,5: bớt 0,75 vì ô Đèn đã làm ở TL.5; thêm trả lại khi rời mục, bộ giữ khi Đóng băng và mẫu). Mỗi PR: `scripts/ban-do.py --sync`, dòng tra mới ở `docs/ban-do-ma.md` ("Bấm trang, mục mà đèn không đổi theo; rời mục đèn không về" → `ShowController.swift` phần đèn, `LightingShowBridge.swift`, `LightingReducer.swift`), tệp `.changes/`, cập nhật `plans/CHECKLIST.md` mục 4.6; soát `docs/nhat-ky-loi-ci.md` mục 3 (CI-28 cho test đo giờ).

## 11. Giả định tôi tự chọn (đổi được, không chặn code)

| # | Giả định | Đổi thì tốn gì |
| --- | --- | --- |
| 1 | Gắn đèn bằng Hành động (phương án A), không có trường `lightSceneID` | Thêm trường sau vẫn được, nhưng thành hai cơ chế |
| 2 | Rời mục: đèn trả lại theo công tắc "Trả lại như trước" của mục | Một cờ riêng cho đèn: khoảng 0,25 ngày |
| 3 | Đóng băng giữ lệnh đèn, bỏ Đóng băng thì chạy | Đổi một điều kiện ở chỗ xả |
| 4 | Công tắc Đèn tắt: bỏ qua im lặng, Kiểm tra nêu một dòng | Đổi mức cảnh báo |
| 5 | Hành động của **trang** không trả lại (như mọi hành động theo trang): muốn hết điệp khúc thì đèn lắng xuống, gắn "Nhả" vào trang kế, hoặc gắn cảnh nền khác | Trả lại theo trang là cơ chế mới, chưa có ở hình và tiếng |
| 6 | Không có hành động đặt cần tổng, Tắt đèn từ trang hay mục | Thêm kiểu hành động: 0,5 ngày; Tắt đèn tự động trái quy tắc an toàn 1 |
| 7 | Thời gian mờ mặc định "Theo cảnh" | Đổi mặc định ở giao diện |
| 8 | Remote web không có nút đèn; phím đèn không có mặc định; Tắt đèn không gán phím | Thêm vào danh sách cho phép của remote: 0,25 ngày |
| 9 | Bảng bấm nhanh ghim đèn qua Thao tác nhanh, không thêm kiểu ô | `QuickTarget.lightScene`: 0,5 ngày, sửa định dạng `quick-board.json` (cộng thêm) |
| 10 | Tập dượt: đèn không đổi (kể cả phím Cảnh đèn); bấm tay ở ô Đèn vẫn chạy như TL.5 | Một điều kiện |

Việc lộ ra cho sau: hiệu ứng và Chuỗi đèn (TL.9, hoãn) sẽ thêm kiểu hành động theo cùng đường `LightingSink`; máy con (mảng TM) không chuyển lệnh đèn, đèn chỉ chạy ở máy chủ.
