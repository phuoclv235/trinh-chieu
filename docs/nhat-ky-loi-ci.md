# Nhật ký lỗi CI và cách xử lý

Phuoc yêu cầu 2026-12-16: "lưu lại log các lỗi CI và cách xử lý qua các lần để lần sau không bị lỗi CI lặp lại"; "ghi nhớ để các lỗi CI khác trong tương lai cũng được cập nhật vào".

Tệp này là **bộ nhớ chung về lỗi CI** của mọi thread. Khác với `docs/so-cach-ly-test.md` (chỉ ghi test chập chờn đang cách ly hoặc đã sửa), ở đây ghi **mọi kiểu CI đỏ**: định dạng, biên dịch, test, workflow, máy CI.

## 1. Quy tắc bắt buộc

1. **Trước khi đẩy:** chạy `scripts/check.sh --quick` (container đám mây có Swift từ 16/12, khoảng 5 phút; chỉ sửa định dạng thì `swift format lint --strict <tệp>` vài giây) và soát mục 3 "Mười điều kiểm trước khi đẩy" cho phần Linux không kiểm được (mã App, CI macOS). Không có `swift` (phiên cũ, cài lỗi) thì mục 3 là hàng rào duy nhất.
2. **Khi CI đỏ:** chạy `scripts/tra-loi-ci.sh <số PR | mã run | tệp log>`. Kịch bản lấy log các job lỗi, rút ra bước lỗi, test hỏng, dòng `error:`, rồi so với cột "Dấu hiệu" của từng mục dưới đây và in mã mục khớp (CI-xx). Làm theo "Cách sửa" của mục đó.
3. **Lỗi chưa có trong nhật ký** (kịch bản báo "LỖI MỚI") hoặc cách sửa trong nhật ký không đủ: sửa xong thì **thêm hoặc bổ sung mục trong cùng PR sửa lỗi**, theo mẫu ở mục 5. Lỗi đã có: chỉ cần tăng cột "Lần gặp" và ngày gần nhất khi PR đó vốn đã đụng tệp này; không bắt buộc sửa riêng.
4. Mô tả PR có dòng "Lỗi CI đã gặp" (mẫu PR): ghi mã CI-xx đã gặp hoặc "Không".
5. Test chập chờn vẫn theo `docs/so-cach-ly-test.md` (không tắt, không bỏ qua lặng lẽ); ghi ở cả hai nơi, nhật ký này trỏ sang sổ đó.

## 2. Thống kê 26/11 đến 15/12/2026

326 lần chạy đỏ (core 194, macos 129), 306 job lỗi. Một job có thể đỏ ở nhiều bước.

| Bước lỗi | Số job | Mục |
| --- | --- | --- |
| Test TrinhChieuCore | 111 | CI-07 đến CI-16, CI-27, CI-28, CI-55 |
| Định dạng (swift format lint) | 89 | CI-01 |
| Test TrinhChieuCore dưới Thread Sanitizer | 42 | CI-14 |
| Test hiệu năng TrinhChieuCore | 38 | CI-13 |
| Build và test App (macOS) | 30 | CI-10, CI-11, CI-12, CI-23, CI-24, CI-26, CI-41, CI-57, CI-59, CI-79, CI-83, CI-84 |
| Test TrinhChieuMedia | 14 | CI-16, CI-21, CI-22, CI-58 |
| Phiên bản gói Cầu nối Zoom | 9 | CI-03 |
| Build TrinhChieuCore / Media | 13 | CI-04, CI-05, CI-09, CI-72 |
| Phát lại phụ đề, SSE, compose-draft | 17 | CI-17 |
| Job core quá 20 phút (17/12, sau thống kê) | 4 | CI-34 |
| Bản đồ mã khớp với mã | 1 | CI-25 |

Bài học lớn nhất: **khoảng một phần ba số job đỏ là lỗi định dạng**, gần như luôn do mã viết ở container không có `swift format`. Từ 14/12, lỗi thường gặp nhất chuyển sang test hẹn giờ dưới TSan (CI-14).

## 3. Mười điều kiểm trước khi đẩy

1. Dòng dài tối đa **120 ký tự**, thụt lề **4 dấu cách** (`.swift-format`). Xuống dòng giữa danh sách tham số thì mỗi tham số một dòng, dấu `)` cùng thụt với dòng mở; mảng, từ điển nhiều dòng có dấu phẩy cuối (CI-01).
2. Không `.forEach { }` (dùng `for in`), không ngoặc quanh điều kiện `if (x)`, `case let (a, b)` thay vì `case (let a, let b)` (CI-01).
3. Mã trong `Packages/TrinhChieuCore` không `import AppKit/UIKit/AVFoundation/Metal`, không dùng API chỉ Foundation của Apple mới có (CI-04, CI-05) Dùng `CGRect`, `CGPoint`, `CGSize` thì thêm `#if canImport(CoreGraphics) import CoreGraphics #endif` (CI-48). Không gọi `DispatchSemaphore.wait()`, `NSLock.lock()` trong hàm `async` (CI-49).
4. `#expect` / `#require` gọi hàm ném lỗi thì có `try` trong ngoặc; hàm async thì có `await` (CI-08). Không gọi hàm `mutating` bên trong `#require` / `#expect`: gán ra biến trước (CI-07).
5. Biểu thức dài trong `#expect` (nhiều phép so sánh, literal lồng nhau) tách thành biến có ghi kiểu (CI-09).
6. Đổi chữ ký hàm, thêm case enum: grep mọi chỗ dùng trong `App/`, `Extensions/`, `Tests/` (CI-23); thêm phím mặc định thì sửa cả `legacyKey` của `KeyBindingParityTests` (CI-41). Mã App: đủ `@MainActor`, `Sendable`, không bắt `var` trong closure chạy song song (CI-10). Kiểu trùng tên SwiftUI ghi đủ `CoreModel.` (CI-11). App chỉ dùng API `public` của gói (CI-12); hàm `nonisolated` trong kiểu `@MainActor` không dùng hằng main actor ở giá trị mặc định (CI-59); hằng của View dùng trong `onGeometryChange` ghi `nonisolated static let` (CI-79); không đặt `await` sau `||`, `&&`, `??` (CI-81). Chèn khai báo mới trên một hàm có sẵn: chú thích và thuộc tính của hàm cũ phải còn liền với hàm (CI-57).
7. Test có hạn giờ (`withDeadline`, `eventually`, đếm nhịp) nhân hạn với `CorpusBudget.timeFactor` (CI-14).
8. Đổi kiểu trong `CoreModel/Document/*` hoặc cách dựng hình: cập nhật giá trị chốt cứng (dấu vân tay, ảnh chuẩn) trong cùng PR (CI-16).
9. Đổi mã `Extensions/ZoomBridge/Kit`: chạy `scripts/zoom-kit-version.sh --write` và commit tệp phiên bản (CI-03).
10. Không `try!`, `fatalError`, ép mở `!` trong mã chạy thật (lint-do-ben, CI-02), kể cả `try!` của thư viện qua dữ liệu NULL (CI-18).

## 4. Các mục lỗi

Cột "Dấu hiệu" là biểu thức chính quy (grep -E) mà `scripts/tra-loi-ci.sh` dò trong log. Giữ đúng định dạng dòng `- **Dấu hiệu:**` để kịch bản đọc được.

### CI-00. Container đám mây không có Swift (nguyên nhân gốc, đã xử lý 16/12)

- **Dấu hiệu:** `swift: command not found`
- **Lần gặp:** mọi thread Linux từ 26/11 đến 15/12.
- **Nguyên nhân:** container đám mây không cài Swift; `download.swift.org` không nằm trong danh sách mạng cho phép, Docker Hub giới hạn lượt tải ẩn danh (429), bản sao ECR báo "Data limit exceeded". Thread không chạy được `scripts/check.sh --quick` trước khi đẩy, nên CI là lần biên dịch đầu tiên.
- **Cách sửa (Phuoc chọn A 2026-12-16):** môi trường cho phép `download.swift.org`; kịch bản khởi tạo cài Swift 6.1.3 vào `/opt/swift` (khoảng 30 giây) và nối `swift` vào `/usr/local/bin`. Đã chạy thử: `scripts/check.sh --quick` đủ bước trong 5 phút trên container 4 nhân.
- **Gặp lại:** phiên mở trước 16/12 hoặc cài lỗi (kịch bản chỉ ghi cảnh báo, không chặn phiên). Cài tay bằng đúng các lệnh trong kịch bản khởi tạo (cài đặt môi trường đám mây của dự án), hoặc theo mục 3.

### CI-01. Định dạng swift format lint

- **Dấu hiệu:** `LỖI +Định dạng \(swift format lint\)|warning: \[(AddLines|Indentation|LineLength|TrailingComma|ReplaceForEachWithForLoop|NoParensAroundConditions|UseLetInEveryBoundCaseVariable|AlwaysUseLowerCamelCase)\]`
- **Lần gặp:** 89 job, 26/11 đến 15/12 (nhiều nhất 02/12: 28).
- **Quy tắc hay vi phạm:** `AddLines` "add 1 line break" (86 chỗ: tham số xuống dòng nửa vời, closure `isTargeted:` một dòng), `Indentation` (80), `LineLength` (34), `ReplaceForEachWithForLoop` (6), `TrailingComma` (3).
- **Cách sửa:** sửa đúng dòng log chỉ ra. Trên Mac: `swift format --in-place <tệp>` rồi commit. Tên tham số giữ lowerCamelCase kể cả khi bắt chước API C (`cdataBlock`).
- **Lệch bản công cụ (16/12):** core Linux xanh mà `check.sh --full` trên MacBook (swift-format 6.4) đỏ ở kiểu bộ (tuple) xuống nhiều dòng trong `typealias` (`RemoteConnection.swift`, `AddLines`, `Indentation`). Sửa: đặt tên cho kiểu bộ bằng `typealias` riêng để mỗi dòng ngắn, cả hai bản cùng nhận. Tránh viết kiểu bộ nhiều dòng. 17/12 PR 332: lặp lại với kiểu hàm trong `typealias` xuống dòng sau `->` (`LightingModule.swift:15`); sửa: xuống dòng ngay sau `=`, cả kiểu hàm một dòng.
- **Phòng:** mục 3, điều 1 và 2.

### CI-02. lint-do-ben (mã tự sập)

- **Dấu hiệu:** `lint-do-ben: [0-9]+ chỗ có thể làm sập`
- **Lần gặp:** 1 (11/12).
- **Cách sửa:** thay `try!` bằng `try?` hoặc `do/catch` kèm trạng thái hỏng; `fatalError` bằng trả lỗi; `!` bằng `guard let`. Xem `plans/do-ben/README.md` mục 5.

### CI-03. Phiên bản gói Cầu nối Zoom chưa ghi

- **Dấu hiệu:** `Mã Cầu nối \(Kit\) đã đổi: phiên bản`
- **Lần gặp:** 9 (11/12, TZ.16, TZ.17).
- **Cách sửa:** `scripts/zoom-kit-version.sh --write`, commit `Extensions/ZoomBridge/Shared/ZoomBridgeKitVersion.swift`. Nhớ: trước Deploy kế tiếp phải đóng gói lại Kit trên MacBook (`scripts/dong-goi-zoom-bridge-kit.sh`).

### CI-04. Gói lõi dùng module chỉ có trên Apple

- **Dấu hiệu:** `no such module '(AppKit|UIKit|AVFoundation|Metal|CoreGraphics|CoreText|Security)'`
- **Lần gặp:** 2 (26/11).
- **Cách sửa:** chuyển mã sang `TrinhChieuMedia` hoặc App; nếu bắt buộc ở lõi thì bọc `#if canImport(AppKit)`.

### CI-05. API Foundation khác giữa Linux và macOS

- **Dấu hiệu:** `waitsForConnectivity' is a get-only property|has no member 'subtracting'|is unavailable from asynchronous contexts|could not decode String from database`
- **Lần gặp:** 6 (02/12, LiveCaption).
- **Ví dụ đã gặp:** `URLSessionConfiguration.waitsForConnectivity` chỉ đọc trên FoundationNetworking (bọc `#if canImport(Darwin)`); `[String].subtracting` không có (đổi sang `Set`); `NSLock.lock()` cấm trong hàm async trên Linux (dùng `withLock` hoặc `Mutex`).
- **Phòng:** API mạng, khoá, tập hợp trong lõi: tra cả Foundation Linux (swift-corelibs-foundation) trước khi dùng.

### CI-06. Máy CI không tải được gói hệ thống (SQLite, zlib)

- **Dấu hiệu:** `sqlite3\.h' file not found|Could not connect to archive\.ubuntu\.com|could not build C module 'GRDBSQLite'`
- **Lần gặp:** 6 (01/12).
- **Cách sửa:** đã sửa trong `core.yml`: bước "Cài SQLite" thử lại 4 lần, nghỉ tăng dần, dừng hẳn nếu vẫn lỗi. Gặp lại thì chạy lại job một lần, không sửa mã.

### CI-07. Gọi hàm mutating trong `#require` / `#expect`

- **Dấu hiệu:** `cannot use mutating member on immutable value: '\$0' is immutable`
- **Lần gặp:** 12 job (28/11 đến 10/12).
- **Nguyên nhân:** macro của swift-testing bọc lời gọi trong closure `$0.f($1)` nên `$0` là hằng.
- **Cách sửa:** `let id = presentation.duplicateSlide(x)` rồi `let value = try #require(id)`.

### CI-08. Thiếu `try` / `await` trong macro test

- **Dấu hiệu:** `call can throw, but it is not marked with 'try'|is 'async' but is not marked with 'await'`
- **Lần gặp:** 18 job (27/11 đến 08/12).
- **Cách sửa:** `#expect(try f())`, `#expect(await g())`; hàm test thêm `throws` / `async` tương ứng. Hàm `@Test` gọi async thì phải `async`.

### CI-09. Trình biên dịch không suy được kiểu kịp

- **Dấu hiệu:** `unable to type-check this expression in reasonable time|generic parameter '[A-Za-z]+' could not be inferred`
- **Lần gặp:** 10 (27/11 đến 23/12; `ProbeReport.swift`, test phụ đề, `BuiltInProfilesTests.swift` PR 293: `Set(a + b).count == a.count + b.count` trong `#expect`, chỉ macOS chậm, Linux qua; 17/12 PR 312: `MainWindow.body` thêm một `.sheet(item: Binding(get:set:))` viết tại chỗ làm cả chuỗi modifier quá nặng; 23/12 PR 465: lại `MainWindow.body`, thêm hộp Mở gói).
- **Cách sửa:** tách biểu thức thành biến có ghi kiểu; literal số trộn `Double`/`Int` thì ghi rõ kiểu. View có chuỗi modifier dài (`MainWindow.body`): đưa `Binding` ra thuộc tính riêng có ghi kiểu, không viết `Binding(get:set:)` tại chỗ. Từ 23/12 các hộp `.sheet(item:)` gắn vào `AppEnvironment` nằm ở `MainWindowSheets` (cuối `MainWindow.swift`): hộp mới thêm vào đó, không thêm vào `MainWindow.body`.
- **Thêm 30/12 (PR 613):** `MediaPanel.body` (khung Media) thêm 8 `onChange` + 3 `alert` cho chọn nhiều: hết giờ ở `.onDisappear`. Sửa: dời các modifier mới sang hàm `selectionHandling(_:)`, `selectionAlerts(_:)` nhận `some View`. Phòng: view đã có trên 25 modifier thì modifier mới vào hàm con, không nối thêm vào chuỗi.

### CI-10. Swift 6 strict concurrency (chủ yếu App, chỉ thấy ở CI macOS)

- **Dấu hiệu:** `is not concurrency-safe because|is unavailable from asynchronous contexts|risks causing data races|reference to captured var .* in concurrently-executing code|main actor-isolated .* in a synchronous nonisolated context|actor-isolated property .* nonisolated autoclosure|capture of .* with non-sendable type|converting non-Sendable function value to`
- **Lần gặp:** 17 job (27/11 đến 10/12).
- **Cách sửa:** `static let` chứa kiểu không Sendable (ví dụ `LocalizedStringKey`) thêm `@MainActor`; biến bắt trong `Task` đổi thành `let` chụp trước; đọc thuộc tính actor trong `#expect` thì `let x = await actor.x` trước. Khối `NotificationCenter.addObserver(..., queue: .main) { note in MainActor.assumeIsolated { ... note ... } }` báo `sending 'note' risks causing data races` (PR 379): tính sẵn giá trị từ `name` bên ngoài, bắt `[weak window]` (kiểu MainActor), bỏ `note`.
- **Phòng:** mã App không build được trên Linux, nên tự soát từng `Task {}` / closure `@Sendable` trước khi đẩy.
- **Thêm 27/12 (PR 568):** `converting non-Sendable function value to '@MainActor @Sendable () -> Void'`: tham số khai `@MainActor () -> Void` nhưng nơi gọi đưa closure lưu kiểu `() -> Void` (`MediaCard.onSend`). Sửa: tham số không thoát ra ngoài (non-escaping) của hàm đã ở main actor chỉ khai `() -> Void`; đưa closure lưu vào nút thì viết `Button { onX() }`. Thử được trên Linux bằng một tệp nhỏ cùng kiểu với `swiftc -swift-version 6 -typecheck`.
- **Thêm 2/1/2027 (PR 715, Mac Studio):** `type 'any MTLTexture' does not conform to the 'Sendable' protocol` khi trả texture từ `state.withLock { ... }` (Mutex đòi kết quả Sendable), và `reference to captured var 'frames'` khi dùng biến `var` trong khoá. Sửa: tính sẵn giá trị Sendable (mốc giờ) ngoài khoá rồi bắt `let`; lấy cả `Slot` ra khỏi khoá như mã cũ (`state.withLock { $0.slots[i] }.texture`), không trả `MTLTexture` trực tiếp.
- **Thêm 22/12 (PR 413):** `instance method 'lock' is unavailable from asynchronous contexts`: hàm `async` gọi `NSLock.lock()`/`unlock()`. Sửa: `lock.withLock { … }` (hoặc dời phần khoá sang hàm đồng bộ).
- **Thêm 21/12 (PR 406):** `MainActor.assumeIsolated { Task { … } }` báo `ambiguous use of 'init(priority:operation:)'` vì `Task` là biểu thức trả về duy nhất của closure. Sửa: gán `let task: Task<Void, Never> = Task { … }` rồi `_ = task`.
- **Thêm 22/12 (PR 424):** `member 'reconnecting(attempt:)' expects argument of type 'Int'`: so `phase == .reconnecting` với case có tham số (`NodeClientPhase.reconnecting(attempt:)`). Sửa: `if case .reconnecting = phase`. Phòng: trước khi viết `== .tênCase` ở App, mở khai báo enum xem case có tham số không.
- **Thêm 30/12 (PR 613):** `reference to captured var 'self'`: `Task { [weak self] in … }` bên trong gọi hàm có tham số `@Sendable` mà closure đó lại bắt `self?` (biến weak là `var`). Sửa: kiểu `@MainActor` là Sendable, bắt `[self]` mạnh khi việc có hạn và huỷ được.

### CI-11. Trùng tên kiểu

- **Dấu hiệu:** `is ambiguous for type lookup in this context|invalid redeclaration of|ambiguous use of '[A-Z]`
- **Lần gặp:** 9 (31/12 PR 680 `SlideNumberBadge` ở `PageGrid.swift` trùng `SlideNumberCommands.swift`; trước khi đẩy, `grep` tên mọi kiểu mới trong `App`; `TextAlignment`, `VerticalAlignment`, `EdgeInsets` hai lần, lần sau ở PR 455 trong chữ ký hàm App, `TextStyle`, `StageLayout`; 28/12 PR 587 `CutSerialTracker` hai bản giống hệt trong `LayerSlot.swift`).
- **Cách sửa:** trong App ghi `CoreModel.TextStyle`; trong lõi tra `docs/thuat-ngu.md` trước khi đặt tên kiểu mới (bài học TZ.10: dùng `StageLayoutSolver`).
- **Gộp nhánh sinh bản trùng (PR 587):** nhánh lấy gốc là nhánh của một PR còn mở, PR đó merge kiểu squash, rồi gộp `main`: git thấy hai lần thêm cùng một khối ở hai chỗ lân cận và giữ cả hai, không báo xung đột. Gói `TrinhChieuMedia` không build trên Linux nên `--quick` không thấy. Sau khi gộp `main` có PR gốc squash, chạy `git diff origin/main --stat` và soát tệp của PR gốc: chỉ còn phần của mình.

### CI-12. App dùng API không public của gói

- **Dấu hiệu:** `is inaccessible due to '(internal|private|fileprivate)' protection level`
- **Lần gặp:** 2.
- **Cách sửa:** thêm `public` ở gói (kể cả `init` của struct, Swift không tự sinh `init` public). Lỗi này chỉ thấy ở CI macOS vì App không build trên Linux.

### CI-13. Test hiệu năng vượt ngưỡng

- **Dấu hiệu:** `LỖI +Test hiệu năng|✘ Test "[^"]*dưới [0-9,.]+ ?(giây|ms|ns)`
- **Lần gặp:** 38 job (28/11 đến 10/12). Hay gặp nhất: "1 giờ lời nói (9.000 đoạn)" (32), "observe: trung vị dưới 1 ms" (10), "CommandBreadcrumbs record dưới 200 ns" (8), "Chèn 5.000 bài hát" (7).
- **Nguyên nhân:** máy CI dùng chung, số đo dao động 2 lần trong ngày (ví dụ 2,1 đến 4,6 giây cùng mã).
- **17/12:** "35 000 vectơ 512 chiều" (SemanticSearch, từ #314) đo 2,17 s ở bản debug trên MacBook khi kiểm PR 333 (ngưỡng 1,5 s): nới hệ số debug 50 → 100 và lấy vòng tốt nhất trong 3.
- **17/12 (b):** "p95 có đèn không chậm hơn không đèn quá 5%" (`LightActionPerformanceTests`, từ #341) đỏ ổn định trên MacBook `check.sh --full` bản Debug, tỉ lệ 1,10–1,16: test so tỉ lệ nên nhân `timeFactor` không đủ; bản Debug nới ngưỡng tỉ lệ lên 1,25 (`#if DEBUG`), bản tối ưu giữ 1,05.
- **Cách sửa:** từ 10/12 bước hiệu năng **chỉ cảnh báo** (`continue-on-error`), không chặn merge, nhưng vẫn phải đọc. Test mới đo thời gian: đặt tên suite có `PerformanceTests`, đo tối đa 3 vòng lấy vòng tốt nhất. Chỉ coi là thoái lui khi cả 3 vòng đều vượt hoặc số đo tăng hơn 50% so với main.

### CI-14. Test hẹn giờ đỏ dưới Thread Sanitizer hoặc khi máy bận

- **Dấu hiệu:** `PreflightMachineTests\.swift:1[2-9][0-9]|GeminiLiveTranscriberTests\.swift:(1[6-9]|29)[0-9]|CaptionSessionStabilizerTests\.swift:2[0-9][0-9]|await eventually \{|✘ Test "[^"]*(đúng hạn|đúng thời hạn|Đếm nhịp mỗi giây|không treo)`
- **Lần gặp:** khoảng 60 job; riêng "Thời hạn từng tệp" (`PreflightMachineTests`) 14 lần trong ngày 15/12, chỉ ở job tsan trên main. 16/12 PR 259 (chỉ tài liệu): `CaptionSessionStabilizerTests.swift:263` "Sự kiện sửa tới khi câu còn chờ nguồn Kinh Thánh", đạt ở lần chạy đầu cùng job, đỏ ở lần chạy sau (`eventually` hết hạn). 16/12 PR 306 (job core, không đụng LiveCaption): `GeminiLiveTranscriberTests.swift:164` `eventually` hết hạn rồi `connector.sockets[1]` sập "Index out of range" (signal 4) kéo đổ cả bước test; nên đổi chỗ đó sang `#require` trước khi lấy phần tử. 17/12 PR 305 (job core, chỉ đụng đèn): lặp lại đúng chỗ đó; đã đổi mọi `connector.sockets[i]` trong `GeminiLiveTranscriberTests` sang `#require` để hết hạn chỉ làm đỏ một test, không sập cả bước test. Lần sau cùng PR: `CaptionSessionStabilizerTests.swift:263` chạy 23 giây rồi đỏ; nghi các test đèn mới chặn luồng bể hợp tác (`usleep` khi hỏi số máy, `Thread.sleep` khi chờ bộ dò) chạy song song. Đã chuyển hai test đó sang luồng riêng (`offPool` trong `DMXCableTests`), bộ thử ngẫu nhiên phiên đèn mặc định 100 chuỗi. Quy tắc: test mới chờ thật bằng `Thread.sleep`/`usleep` phải chạy trên `Thread` riêng, không trên bể hợp tác. Đã thử đổi `LightingRunnerTests` sang chờ `async`: test phụ đề vẫn 21 đến 22 giây, còn test ENTTEC chờ `Task.sleep` bị trễ tới 16 giây (bể hợp tác bị chặn bởi việc khác, chưa rõ suite nào), nên đã hoàn tác. Còn mở: tìm suite chặn bể hợp tác khoảng 20 giây đầu bước test. 17/12 PR 314 (chỉ tài liệu) gặp lại đúng chỗ `GeminiLiveTranscriberTests.swift:164`. Cùng ngày, test "Gộp theo đồng hồ thật" của `AudienceHubTests` (TI.1) đỏ khi chạy cả bộ: hẹn giờ 150 ms bằng `Task.sleep` trễ hơn 600 ms vì bể hợp tác bận; đã đổi sang chờ có hạn 45 giây tới khi sự kiện cuối tới, số sự kiện chính xác kiểm bằng đồng hồ giả. 17/12 PR 318 (chỉ tài liệu, job core): lặp lại đúng hai test này (`PreflightMachineTests.swift:153` và `GeminiLiveTranscriberTests.swift:164` rồi sập "Index out of range"); lần chạy trước cùng nhánh xanh. Lần chạy kế đỏ tiếp ở `CaptionSessionStabilizerTests` ("Sự kiện sửa tới khi câu còn chờ nguồn Kinh Thánh"). Sửa trong PR 318: job core đặt `TRINHCHIEU_TIME_FACTOR=3` ở bước Kiểm nhanh; `sockets[1]` đứng sau `#require`. 17/12 PR 310 (`CaptionSessionStabilizerTests.swift:263`) và PR 319 (`GeminiLiveTranscriberTests.swift:164`, chỉ tài liệu) lại đỏ ở job core. 18/12 PR 355 và 19/12 PR 375 (job macos, không đụng `AudienceWeb`): "Gộp theo đồng hồ thật" của `AudienceHubTests` chờ đủ 45 giây mà hẹn giờ 150 ms vẫn chưa chạy (bể hợp tác bị chặn cả bước); chuyển test này sang suite `AudienceHubPerformanceTests` (chạy ở bước hiệu năng, tuần tự, chỉ cảnh báo), lấy từ bản sửa của PR 344 còn chưa merge; logic gộp vẫn kiểm bằng đồng hồ giả trong bộ chính.
- **22/12 PR 445, 449 (job macos):** `PreflightMachineTests.swift:184` (449: dòng 173) `(quick → nil) == 42`: test chạy 98 giây vì bể luồng bị chiếm, việc trả 42 ngay mà hạn 90 giây vẫn thắng. Sửa: hạn của việc nhanh nâng lên 60 giây (nhân hệ số); việc xong thì trả ngay nên không tốn thêm.
- **Nguyên nhân:** TSan chậm 5 đến 15 lần; test chặn luồng (`usleep`) chiếm luồng của bể hợp tác, đồng hồ hạn trễ. Job tsan chỉ chạy khi đẩy lên main, nên PR xanh rồi main mới đỏ.
- **Cách sửa:** nhân mọi hạn trong test với `CorpusBudget.timeFactor` (TSan đặt `TRINHCHIEU_TIME_FACTOR=10`). Đã sửa `PreflightMachineTests.deadline` ngày 16/12. 17/12: hạn của `eventually` (LiveCaptionTests) nâng 2 giây lên 10 giây (điều kiện đúng thì trả ngay, nên chỉ tốn thời gian khi test hỏng thật); `GeminiLiveTranscriberTests` lấy phần tử bằng `try #require(connector.sockets.first)` (PR 305) để hết hạn thì dừng test gọn, không sập "Index out of range" kéo đổ cả bước. Test mới chờ rồi lấy phần tử mảng: luôn `#require` trước. Muốn chạy tsan trước khi merge: `gh api -X POST repos/phuoclv235/trinh-chieu/actions/workflows/core.yml/dispatches -f ref=<nhánh>`.

### CI-15. Lỗi đua thật lộ ra khi máy bận

- **Dấu hiệu:** `✘ Test "20 hạt giống khung ngẫu nhiên|✘ Test "Mọi hạt giống chạy hết|✘ Test "300 kịch bản ngẫu nhiên`
- **Lần gặp:** 9.
- **Cách xử lý:** không coi là chập chờn ngay. Chạy `--repeat 3`; xem `docs/so-cach-ly-test.md` mục "Đã sửa" (ví dụ `ZoomCaptionTests.randomized`: lỗi thật ở `DeadlineRequest`).

### CI-16. Giá trị chốt cứng lệch sau khi đổi mô hình hoặc dựng hình

- **Dấu hiệu:** `✘ Test "Dấu vân tay chốt cứng|lệch ảnh chuẩn|✘ Test "Bốn bố cục dựng sẵn|keyNotFound\(Codi`
- **Lần gặp:** 6.
- **Nguyên nhân:** `DraftStore.fingerprint` băm JSON của `Presentation`: thêm trường vào `CoreModel/Document/*` thì dấu vân tay đổi. Ảnh chuẩn (golden) đổi khi đổi cách vẽ. Thêm khoá JSON bắt buộc thì tệp cũ thiếu khoá (`keyNotFound`).
- **Cách sửa:** cập nhật giá trị trong test cùng PR và ghi lý do; ảnh chuẩn dựng lại bằng `scripts/update-golden.sh` trên Mac. Khoá mới phải `decodeIfPresent` kèm giá trị mặc định (quy tắc migration, `CLAUDE.md` mục 3).

### CI-17. Bước caption-replay, SSE, compose-draft đỏ

- **Dấu hiệu:** `LỖI +(Phát lại|Luồng SSE|Gợi ý câu Kinh Thánh trên phiên mẫu|Trợ lý soạn trên tệp mẫu)`
- **Lần gặp:** 17.
- **Nguyên nhân:** gần như luôn là hệ quả của "Build TrinhChieuCore" lỗi trước đó (các bước này gọi `swift run`).
- **Cách xử lý:** sửa lỗi build trước rồi xem lại; chỉ khi build xanh mà vẫn đỏ mới so đầu ra với tệp mẫu trong `Tools/`.

### CI-18. `try!` trong thư viện vỡ vì dữ liệu NULL

- **Dấu hiệu:** `Fatal error: 'try!' expression unexpectedly raised an error`
- **Lần gặp:** 4 (02/12, GRDB `Row` đọc cột NULL của `max(verse)` khi bảng rỗng).
- **Cách sửa:** đọc cột có thể NULL bằng kiểu tuỳ chọn (`row["book"] as String?`); truy vấn gộp trên bảng rỗng luôn trả một hàng NULL.

### CI-19. Lỗi mẫu workflow, cache

- **Dấu hiệu:** `The template is not valid|hashFiles\(.*failed`
- **Lần gặp:** 2 (26/11).
- **Cách sửa:** đã sửa: tính khoá cache bằng `find ... | sha256sum` thay cho `hashFiles` (thư mục `.build` lớn làm `hashFiles` lỗi).

### CI-20. Job macOS bị huỷ hoặc chờ máy lâu

- **Dấu hiệu:** `The job was not started because|The operation was canceled|was not acquired by Runner|Due to capacity constraints`
- **Lần gặp:** nhiều lần 10/12 (hết máy arm64); 16/12 PR 270 ("The job was not acquired by Runner of type hosted even after multiple attempts"). Job bị huỷ kiểu này không có log; `scripts/tra-loi-ci.sh` đọc lời chú thích của GitHub thay cho log.
- **Cách xử lý (Phuoc 2026-12-10):** không chạy lại job bị huỷ vì hết máy; chạy `scripts/check.sh --full` trên Mac Studio qua Remote Control (trước 24/12/2026 là MacBook), core xanh + check local đạt thì merge, ghi kết quả vào PR.

### CI-21. Máy ảo macOS hết bộ nhớ GPU

- **Dấu hiệu:** `MTLCommandBufferErrorDomain Code=8|Insufficient Memory \(00000008`
- **Lần gặp:** 6 (02/12 đến 10/12; `GoldenSceneTests`, "Hoà tan ở t = 0").
- **Nguyên nhân:** máy CI macOS là máy ảo ít bộ nhớ GPU; nhiều test Metal chạy song song.
- **Cách sửa:** đã sửa 10/12: `TRINHCHIEU_SERIAL_GPU=1` trong `macos.yml` cho test dựng hình chạy tuần tự. Test Metal mới phải đi qua cơ chế tuần tự đó (xem `scripts/check.sh`).

### CI-22. Test media có thời hạn trên máy ảo macOS

- **Dấu hiệu:** `CorruptMediaRenderTests\.swift:[0-9]+:[0-9]+: Expectation failed: \(state → \.pending\)|AVFoundationErrorDomain Code=-11800|✘ Test "VideoPlayerPool:`
- **Lần gặp:** 8 (02/12 đến 10/12).
- **Nguyên nhân:** AVFoundation trên máy ảo mở tệp chậm, tệp hỏng chưa kịp chuyển "hỏng" trước hạn của test.
- **Cách sửa:** chờ trạng thái bằng vòng hỏi có hạn nhân `CorpusBudget.timeFactor`, không so ngay sau một khoảng ngủ cố định. Lỗi -11800 khi máy không có thiết bị âm thanh ra: PR 238 (loa vắng thì clip vẫn lên hình).

### CI-23. Đổi chữ ký hàm hoặc thêm case enum mà quên chỗ dùng

- **Dấu hiệu:** `error: (extra argument|missing argument for parameter|switch must be exhaustive|overriding declaration requires an 'override'|cannot find '[A-Za-z_]+' in scope|has no member)`
- **Lần gặp:** khoảng 12, phần lớn ở App (chỉ CI macOS mới thấy).
- **Nguyên nhân:** sửa API ở gói lõi, chỗ gọi trong `App/`, `Extensions/`, `Tests/` không được biên dịch trên Linux.
- **Cách sửa và phòng:** trước khi đẩy, `grep -rn "<tên hàm hoặc kiểu>" App Extensions Packages` và sửa mọi chỗ gọi; thêm case enum thì tìm mọi `switch` trên kiểu đó.

### CI-24. Tệp không phải mã trong thư mục nguồn bị chép trùng vào gói ứng dụng

- **Dấu hiệu:** `error: Multiple commands produce '.*\.app/Contents/Resources/`
- **Lần gặp:** 1 (2026-12-16; PR 259, `CLAUDE.md` của bản đồ mã trong mọi thư mục con của `App/TrinhChieu`).
- **Nguyên nhân:** XcodeGen coi mọi tệp lạ trong `sources` là tài nguyên và chép vào `Contents/Resources` theo tên tệp; nhiều tệp cùng tên ở các thư mục con thì trùng đích.
- **Cách sửa:** thêm mẫu loại trừ vào `excludes` của target trong `App/project.yml` (ví dụ `"**/CLAUDE.md"`).
- **17/12 PR 337 (chỉ tài liệu):** `PreflightMachineTests.swift:153` đo 3,13 giây với hệ số 1 ở bước test (hệ số 3 chỉ đặt ở bước Kiểm nhanh). Gốc: phép đo gồm cả lúc chờ bể luồng hợp tác gọi lại test, không phải hạn bắn trễ; `hung == nil` mới là bằng chứng hạn thắng. Sửa: giữ `#expect(hung == nil)`, nới chặn thời gian thành 30 giây (chỉ bắt treo hẳn).
- **17/12 PR 337, lần chạy sau:** `DeviceIncidentTrackerTests.swift:59` `!text.contains("1234")` sai: chuỗi JSON của bản ghi có mã UUID ngẫu nhiên và mốc thời gian, đôi khi chứa "1234". Không phải test hẹn giờ; sửa: số máy giả "SN-QZXW" (chữ không có trong hex hay số). Quy tắc: test "không lộ khoá" dùng chuỗi không thể sinh ngẫu nhiên.
- **Phòng:** thêm tệp tài liệu hay tệp cùng tên vào thư mục mã của ứng dụng thì sửa `excludes` trong cùng PR.

### CI-25. Bản đồ mã lệch với mã

- **Dấu hiệu:** `Bản đồ mã lệch với mã`
- **Lần gặp:** 1 (2026-12-16; PR 259: gộp main có module mới `CurtainKit` chưa có `CLAUDE.md`).
- **Nguyên nhân:** PR thêm, xoá, đổi tên tệp mã hay module mà chưa sửa bản đồ; CI chạy trên bản gộp với main nên tệp mới của PR khác cũng tính.
- **Cách sửa:** gộp main, chạy `scripts/ban-do.py --sync`, đọc lại mô tả tự sinh; module mới thì điền các mục `TODO` của `CLAUDE.md` và thêm dòng vào `docs/ban-do-ma.md` mục 2. Lỗi kiểu chính hay đường dẫn thì sửa tay theo dòng báo.
- **Phòng:** chạy `scripts/ban-do.py --check` trước khi đẩy (có trong `scripts/check.sh --quick`).

### CI-26. Tệp App thiếu `import SwiftUI`

- **Dấu hiệu:** `error: (cannot find type 'View' in scope|unknown attribute 'Environment'|cannot find '(Button|Text|Divider)' in scope)`
- **Lần gặp:** 1 (15/12, PR 266).
- **Nguyên nhân:** thêm một `struct ...: View` vào tệp App vốn chỉ `import CoreModel` và `Foundation`; Linux không biên dịch App nên chỉ CI macOS thấy.
- **Cách sửa:** thêm `import SwiftUI` (và `import AppKit` nếu dùng `NSEvent`, `NSWorkspace`) ở đầu tệp.
- **Phòng:** thêm View hay dùng kiểu SwiftUI vào tệp App nào thì soát dòng `import` đầu tệp đó trước khi đẩy.

### CI-27. Tiến trình test lõi trên macOS bị bẫy giữa chừng

- **Dấu hiệu:** `error: Exited with unexpected signal code (5|11|13)`
- **Lần gặp:** 3 (2026-12-16; PR 289, bước "Test TrinhChieuCore" của job `macos`; job `core` Ubuntu xanh, test mới của PR đều đạt trước lúc bẫy). 2026-12-23 PR 475 (lõi SceneResolver, test mới thuần, không mạng): signal 13 (SIGPIPE) giữa bước "Test TrinhChieuCore" của job `macos`, ngay sau các test chẩn đoán và luồng HTTP máy con; job `core` Ubuntu xanh, Build và test App đạt. Nghi một test máy chủ HTTP ghi vào ổ cắm bên kia đã đóng mà tiến trình không bỏ qua SIGPIPE; còn mở: đặt `signal(SIGPIPE, SIG_IGN)` hay `SO_NOSIGPIPE` cho ổ cắm trong test và máy chủ. 2026-12-26 PR 535: lại signal 13 ở job `macos`. Tìm ra gốc: ổ cắm của `TestClient` trong `AgentSocketServerTests` không đặt `SO_NOSIGPIPE`, trong khi `AgentSocketServer.writeAll` trên macOS ghi bằng `write` (cờ chống SIGPIPE nằm trên ổ cắm, không trên lời gọi); máy chủ đóng kết nối (mã sai, quá số kết nối) rồi test gửi tiếp thì cả tiến trình test chết. Sửa: `TestClient` đặt `SO_NOSIGPIPE` như ổ của máy chủ.
- **Nguyên nhân:** chưa rõ. `swift test` chạy song song hàng trăm test; một test (không phải của PR) trúng bẫy Swift (signal 5) và kéo cả tiến trình chết, nhật ký không in tên test. Chạy lại một lần thì xanh.
- **Cách sửa:** chạy lại job lỗi đúng một lần (`gh api -X POST repos/<chủ>/<kho>/actions/runs/<run>/rerun-failed-jobs`) và ghi bình luận trên PR. Gặp lần hai thì tìm test gây bẫy: liệt kê test có dòng `started` mà không có `passed` trước dòng lỗi, rồi chạy riêng từng suite trên Mac (`swift test --filter <Suite>`), sửa gốc và ghi vào mục này.
- **Phòng:** không có bước kiểm trước; test mới tránh ép mở, chỉ số ngoài mảng, tràn số nguyên (đều là bẫy signal 5). Ổ cắm mở trong test (cả phía khách) trên macOS phải đặt `SO_NOSIGPIPE`, hoặc gửi bằng `send(..., MSG_NOSIGNAL)` trên Linux.

### CI-28. Vòng gửi đèn đếm khung theo 2 giây danh nghĩa

- **Dấu hiệu:** `LightingRunnerTests\.swift:1[0-9][0-9].*(sACN|Art-Net): [0-9]+ khung`
- **Lần gặp:** 2 (2026-12-17; main 59 khung, PR 310 52 khung; job `macos`).
- **Nguyên nhân:** test "sACN và Art-Net qua 127.0.0.1" (TL.2, #293) đòi 70 đến 90 khung trong 2 giây danh nghĩa; máy macOS của CI dùng chung chỉ cho luồng gửi chạy 50 đến 60 nhịp, vòng gửi bỏ nhịp lỡ đúng thiết kế (`maximumLag`).
- **Cách sửa:** đo theo thời gian thật đã trôi và `runner.tickCount`: mỗi nhịp đúng một khung mỗi đường (lệch tối đa 1), số nhịp không quá số nhịp lý thuyết (không gửi bù dồn) và không dưới một nửa. Sửa ở PR 305.
- **Phòng:** test đo nhịp thật so với số đếm của chính đối tượng, không với số danh nghĩa theo đồng hồ treo tường.
- **Biến thể (2026-12-17, PR 312 job `macos` 153996397396):** `LightingRunnerTests.swift:197` "Quãng mờ 1 giây hoàn tất đúng giờ" lệch 0,121 giây, `LightingControllerRunnerTests.swift:50` "cảnh mờ 1 giây" lệch 0,102 giây so với ngưỡng 0,1. Nhịp tới muộn trên máy dùng chung làm khung đủ sáng ra muộn. Sửa ở PR 320: không cho đủ sáng sớm hơn một nhịp (đó mới là lỗi thật), trễ cho phép `LightingFadeTolerance.late` = 0,3 giây.
- **Biến thể 2 (2026-12-17, coordinator báo còn đỏ):** cùng hai test quãng mờ, ngưỡng 0,3 giây cố định và bước "giữa chừng" đòi mức 100 đến 155 ở 0,5 giây danh nghĩa. Sửa ở TL.5 PR 3: `LightingFadeTolerance.late` nhân `CorpusBudget.timeFactor` (như CI-14); mức giữa chừng so với thời điểm khung thật sự đi ra (`midLevelMatches`, lệch tối đa một nhịp cộng 10 bậc), không so với giờ danh nghĩa.
- **Còn lại (2026-12-17):** "Dừng rồi chạy lại ngay" đòi 30 tới 50 khung trong 1 giây danh nghĩa; đổi sang không quá một khung mỗi nhịp trong quãng giữa khung đầu và khung cuối (PR 320). Lỗi "67 khung, cần 70–90" là bản test cũ trước PR 305: nhánh đó phải gộp main.

### CI-29. Module mới không thấy `Logger(.<mã>, "Tên")`

- **Dấu hiệu:** `missing argument labels 'subsystem:category:' in call|type 'String' has no member '[a-z]+'`
- **Lần gặp:** 1 (2026-12-17, PR 321, module mới `TrinhChieuMedia/Recording`; chỉ thấy khi build trên Mac vì Linux không dựng gói Media).
- **Nguyên nhân:** hàm `Logger(_ module: LogModule, _ name:)` là phần mở rộng `internal` trong từng module (`ModuleLogger.swift`), không nằm ở CoreModel. Module mới chỉ phụ thuộc CoreModel thì không thấy hàm này.
- **Cách sửa:** chép `ModuleLogger.swift` vào thư mục nguồn của module mới (tên tệp này được `scripts/ban-do.py` cho phép gọi `Logger(subsystem:)`).
- **Phòng:** tạo module mới có ghi nhật ký thì thêm `ModuleLogger.swift` ngay từ đầu; chạy `swift format lint` cả thư mục `Tests/` của module mới.

### CI-35. Test đặt `Equatable` cho kiểu `internal` của module khác

- **Dấu hiệu:** `error: method '==' must be declared public because it matches a requirement in public protocol 'Equatable'`
- **Lần gặp:** 1 (2026-12-17, PR 333, `OutputWarpRenderTests.swift` viết `extension WarpParams: Equatable` để so `WarpParams(...) == nil`; chỉ thấy trên macOS vì Linux không dựng gói Media).
- **Nguyên nhân:** test dùng `@testable import`; khi mở rộng kiểu `internal` của module khác cho tuân giao thức `public`, Swift đòi hàm yêu cầu cũng có mức truy cập tương ứng.
- **Cách sửa:** bỏ phần mở rộng; so Optional mà không cần `Equatable`: `#expect(x.map { _ in true } == nil)` hoặc `#expect(x == nil)` chỉ khi kiểu đã `Equatable`.
- **Phòng:** trong test đừng thêm giao thức cho kiểu của module được thử; cần so sánh thì so từng trường.

### CI-31. Lỗi biên dịch App chỉ thấy trên macOS: thiếu `import os`, Optional sai, nhãn subscript, case không có

- **Dấu hiệu:** `error: cannot find 'Logger' in scope|error: initializer for conditional binding must have Optional type|error: extraneous argument label '[a-z]+:' in subscript|error: type '[A-Za-z]+' has no member`
- **Lần gặp:** 3 (2026-12-17; PR 336, job `macos`: `LayerCompositor.swift` (`TrinhChieuMedia`) so `layer.kind == .captions` trong khi `LayerKind` không có `captions` (phụ đề đi ở lớp `message`; `captions` là của `LookComponent`). PR 315, job `macos`: `PresentationTrashCommands.swift` thiếu `import os`; `ZoomCaptionBridge.swift` viết `if let x = CaptionLanguage(rawValue:)` trong khi `CaptionLanguage` là struct có init không trả Optional; `OutputLookEditorWindow.swift` gọi `list[id: x]` trong khi `subscript(id:)` của Swift không có nhãn ngoài).
- **Nguyên nhân:** App chỉ biên dịch trên macOS; container Linux không bắt được. `Logger(.module, "Tên")` nằm trong mở rộng của `os.Logger`, tệp nào dùng cũng phải `import os`.
- **Cách sửa:** thêm `import os`; bỏ `let` khỏi điều kiện, gán thẳng rồi so sánh.
- **Phòng:** trước khi đẩy tệp App mới, `grep -L "^import os" $(grep -l "Logger(" <tệp mới>)` phải rỗng; mã App hay `TrinhChieuMedia` dùng `.case` của kiểu lõi thì grep định nghĩa kiểu đó (tên giống nhau ở hai enum khác nhau); kiểm kiểu của `init(rawValue:)` (enum trả Optional, struct `RawRepresentable` tự viết thường không); `subscript(id: T)` gọi là `x[giá trị]`, chỉ `subscript(id id: T)` mới cần nhãn.

### CI-32. Khối `.commands` của App quá 10 phần tử

- **Dấu hiệu:** `TrinhChieuApp\.swift:[0-9]+:[0-9]+: error: extra argument in call`
- **Lần gặp:** 2 (2026-12-17, PR 334, thêm `LightingCommands` vào `.commands` của `TrinhChieuApp`; 2026-12-18, PR 344, thêm `LibraryWindowCommands` vào `FullModeCommands`: gộp cùng `OutputLookCommands`, `SheetExportCommands` vào `Group`; lần đầu chỉ gộp hai mục nên vẫn 11 vì quên đếm `#if DEBUG`).
- **Nguyên nhân:** `CommandsBuilder` (như `ViewBuilder`) chỉ nhận tối đa 10 phần tử mỗi khối; khối đã có 10 (tính cả `#if DEBUG`), thêm một là lỗi "extra argument".
- **Cách sửa:** gộp các mục cùng chỗ vào `Group { … }` (Group tuân `Commands`); PR 334 gộp `OutputLookCommands` và `LightingCommands`.
- **Phòng:** thêm `Commands` mới vào `TrinhChieuApp` thì đếm phần tử của khối `.commands`; đủ 10 thì gộp vào `Group`.

### CI-33. Ghép chuỗi bằng `+` truyền vào tham số `LocalizedStringKey`

- **Dấu hiệu:** `error: cannot convert value of type 'String' to expected argument type 'LocalizedStringKey'`
- **Lần gặp:** 1 (2026-12-17; PR 345, `check.sh --full` trên MacBook: `DevicesSettingsTab.swift` truyền `"…" + "…"` vào `message:` của `EmptyStateView`).
- **Nguyên nhân:** chuỗi liền là chữ (literal) nên tự thành `LocalizedStringKey`; ghép bằng `+` ra `String`, không tự đổi. Linux không biên dịch App nên không bắt được. `swift format` hay tự bẻ dòng dài thành `+`.
- **Cách sửa:** viết một chuỗi liền (dài thì dùng `"""` nhiều dòng hoặc rút gọn câu), hoặc đổi tham số của thành phần sang `String` và dùng `Text(verbatim:)`.
- **Phòng:** trước khi đẩy, với mọi lời gọi `EmptyStateView(`, `SectionHeader(`, `Label(`, `Text(` (không `verbatim`), `Button(` có chữ dài: không có `+ "` ở dòng sau.

### CI-34. Job core chạm `timeout-minutes` và bị huỷ

- **Dấu hiệu:** `exceeded the maximum execution time`
- **Lần gặp:** 4 lần từ 15:13 UTC 17/12 (PR 348, nhánh tz6jrt và hai nhánh khác); lần xanh cũng mất 13 đến 16 phút.
- **Nguyên nhân (đo trên log 17/12):** ba thứ cộng lại. (1) Test lõi chạy **hai lần**: bước "Kiểm nhanh" build và chạy 2.927 test, bước "Test và độ phủ" build lại toàn bộ với cờ đo độ phủ (200 đến 325 giây) rồi chạy lại cả 2.927 test. (2) Cache `.build` có khoá chỉ theo `Package.resolved`: khoá trúng hẳn nên `actions/cache` không bao giờ lưu bản mới, cache cũ dần và mỗi lần build test mất 140 đến 240 giây. Lần bị huỷ cũng không lưu. (3) Máy CI chậm nhanh khác nhau tới 1,7 lần: cùng mã, "Kiểm nhanh" 318 giây hoặc 557 giây.
- **Cách sửa (PR sửa CI-34):** độ phủ thành job `coverage` riêng chạy song song, cache riêng; khoá cache có `github.run_id`, khôi phục bản mới nhất theo tiền tố, main lưu bản mới sau mỗi lần chạy (kể cả khi có test đỏ); `timeout-minutes` 30 làm lưới an toàn cho cả hai job; job tsan cũng đổi khoá cache cùng cách.
- **Phòng:** không thêm bước chạy lại cả bộ test vào job đã có test; bước nặng mới thì tách job song song. Thời gian bình thường của mỗi job phải dưới nửa `timeout-minutes`; khi một job thường xuyên quá nửa thì tách tiếp, đừng chỉ nâng timeout.

### CI-30. Bộ ghi hình ghi thiếu khung trong test 2 giây

- **Dấu hiệu:** `MovieRecorderTests\.swift:[0-9]+.*framesWritten → [0-9]+\) > 50`
- **Lần gặp:** 3 (2026-12-17, job `macos` trên main và các PR sau PR 321: 46, 47, 50 khung).
- **Nguyên nhân:** test nhồi 60 khung cách nhau 5 ms (nhanh gấp 6 lần nhịp 30 k/g) vào bộ ghi đặt `expectsMediaDataInRealTime`; trên máy CI dùng chung bộ mã hoá chưa kịp `isReadyForMoreMediaData` nên bộ ghi bỏ khung đúng thiết kế (không chặn vòng vẽ).
- **Cách sửa:** đưa khung đúng nhịp thật 33 ms; kiểm mọi khung được đếm (`framesWritten + framesDropped == 60`) và ít nhất 45 khung được ghi. Sửa ở PR 324.
- **Phòng:** test bộ ghi, bộ mã hoá thời gian thực đưa dữ liệu theo nhịp thật; đừng đòi gần đủ khung khi nhồi nhanh hơn thời gian thực.

### CI-35. "database is locked" khi mở lại thư viện trong test

- **Dấu hiệu:** `SQLite error 5: database is locked`
- **Lần gặp:** 19/12 PR 373 (chỉ đổi Kit Cầu nối), job coverage: `GeneratedBackgroundStoreTests.swift:10` "Thêm bộ dựng sẵn…" đỏ sau 40 giây.
- **Nguyên nhân:** test gọi `flush()` rồi mở lại `LibraryStore` cùng thư mục; `flush()` không chờ chỉ mục (SQLite) ghi xong, máy CI bận thì lần mở thứ hai chờ khoá tới hết hạn.
- **Cách sửa:** test mở lại thư viện phải `await store.close()` trước (close chờ chỉ mục xong), như `LibraryStoreTests`. Sửa ở PR 373. 18/12 PR 344 job coverage gặp đúng lỗi này ở test "Tệp .tcbg hỏng…" (`GeneratedBackgroundStoreTests.swift:102`), sửa cùng cách.

### CI-36. Bộ tệp media hỏng vượt trần bộ nhớ khi chạy song song

- **Dấu hiệu:** `peakGrowthBytes <= CorpusBudget\.memoryGrowthBytes|đỉnh bộ nhớ tăng [0-9]{3} MB`
- **Lần gặp:** 19/12 trên Mac mini M4 (`check.sh --full` cả gói Media; main 4b9029f hỏng 1 trong 2 lần chạy): `CorruptMediaImportTests.swift:159` suite "TR.6: media hỏng ở bộ nhập", ảnh hỏng và âm thanh hỏng, đỉnh tăng 212 đến 302 MB > 200 MB. Chạy riêng bằng `--filter` thì đạt.
- **Nguyên nhân:** `CorpusBudget.Stopwatch` đo đỉnh bộ nhớ thường trú của CẢ tiến trình (`ru_maxrss`, `VmHWM`). Không đặt `TRINHCHIEU_SERIAL_GPU=1` (máy Mac chạy tay) thì test Media chạy song song: test dựng ảnh 4K, video chạy cùng lúc đẩy đỉnh lên và bị tính cho tệp hỏng. CI macOS đặt `TRINHCHIEU_SERIAL_GPU=1` nên ít gặp.
- **Cách sửa:** `scripts/check.sh --full` chạy gói Media với `--skip CorruptMedia`, rồi bước riêng `--filter CorruptMedia --no-parallel` (như test hiệu năng). Hai suite `CorruptMediaImportTests`, `CorruptMediaRenderTests` có chú thích giữ tên bắt đầu bằng `CorruptMedia`. Bước TSan của `macos.yml` vốn chạy `--no-parallel` nên không đổi.
- **Phòng:** test mới có kiểm `peakGrowthBytes` hay `isWithin` của `CorpusBudget` phải chạy tuần tự: trong gói Media đặt tên suite bắt đầu bằng `CorruptMedia`; trong gói lõi thêm `.serialized` và báo nếu chập chờn để tách bước tương tự. Đừng nâng trần 200 MB để chữa.

### CI-37. Trình biên dịch Swift sập ở bước SendNonSendable

- **Dấu hiệu:** `SILFunctionTransform "SendNonSendable" on SILFunction|swift::Partition::assignElement`
- **Lần gặp:** 1 (22/12, PR 413, Xcode 16.4): `attach()` của `ZoomAudioCapture` và `RecordingAudioCapture` sau khi chuyển vòng đời `AVAudioEngine` sang hàng đợi riêng; log chỉ có "Command SwiftCompile failed", không có dòng `error:`.
- **Nguyên nhân:** phân tích vùng (region analysis) của Swift 6 sập trên hàm có closure lồng nhau bắt `self` yếu rồi gửi tiếp sang `DispatchQueue` (khối `addObserver { [weak self] in … queue.async { self… } }`), kèm `lock.withLock { … }` đọc thuộc tính không Sendable (`AVAudioEngine`) trong cùng hàm.
- **Cách sửa:** đưa phần gửi sang hàng đợi ra một hàm riêng (`self?.configurationNotified()`, trong đó `queue.async { [weak self] in self?.… }`); đọc thuộc tính dưới khoá bằng `lock.lock()`/`unlock()` gán vào biến thường thay vì `withLock` trong `guard`.
- **Phòng:** tìm stack bằng `grep -n "on SILFunction" <log>` để biết hàm nào; trong App tránh closure lồng closure gửi `self` qua hàng đợi, tách thành phương thức.

### CI-38. Test kết nối tiếng chương trình hết hạn chờ khi máy CI bận

- **Dấu hiệu:** `NodeProgramAudioTests\.swift:[0-9]+.*sink\.text.*hasPrefix`
- **Lần gặp:** 2 (22/12, PR 426 chỉ có tài liệu, job core): test "Đường GET /node/program-audio…" chạy 72 giây, `sink.text` rỗng; 30/12, tsan bấm tay của PR 602: 1.565 giây, gốc là bể luồng bị khoá dưới TSan, xem CI-71).
- **Nguyên nhân:** test chờ `NodeConnection.serve` ghi phần đầu trả lời trong vòng lặp có hạn 20 giây theo đồng hồ thật; máy CI đang chạy song song bộ "Biến thể hỏng của một tệp hợp lệ" (70 giây) nên tác vụ phục vụ chưa được chạy tới.
- **Cách sửa:** hạn chỉ còn là chốt chống treo (180 giây); vòng chờ vẫn thoát ngay khi có dữ liệu nên máy rảnh không chậm đi.
- **Phòng:** test chờ một tác vụ nền thì chờ theo tín hiệu hoặc đặt hạn chống treo thật rộng; đừng dùng hạn đồng hồ thật ngắn làm điều kiện đạt.

### CI-39. Test bộ tách người chờ mặt nạ đầu tiên quá ngắn

- **Dấu hiệu:** `PersonMatteTests\.swift:[0-9]+.*matte.*nil`
- **Lần gặp:** 2 (22/12, PR 446 không đụng tách nền, `check.sh --full` trên MacBook): "Chạy thật: camera giả có khung…" báo `matte → nil`; chạy riêng thì đạt 3/3, khoảng 0,2 giây. Lần 2 (PR 458, sau PR 454): `found.strength → 0.0`.
- **Nguyên nhân:** test chờ mặt nạ đầu tiên tối đa 3 giây (60 × 50 ms); lần đầu Vision phải nạp mô hình, và khi chạy chung cả bộ test, GPU và ANE bận nên lâu hơn 3 giây.
- **Cách sửa:** vòng chờ theo `ContinuousClock` với hạn 30 giây làm chốt chống treo, có mặt nạ là thoát ngay (`Packages/TrinhChieuMedia/Tests/RenderEngineTests/PersonMatteTests.swift`). Lần 2: máy bận làm từng lần tách vượt ngân sách 33 ms, bộ điều tiết về nguyên khung nên mức trộn về 0; test dùng `CutoutTuning` ngân sách rộng (test kiểm đường ống, bộ điều tiết có test riêng ở lõi) và chờ tới khi mức trộn trên 0.
- **Phòng:** như CI-38: test chờ việc nền thì đặt hạn chống treo rộng, đừng dùng hạn ngắn làm điều kiện đạt. Test chạy thật một bộ có điều tiết theo thời gian thì nới tham số điều tiết, đừng để tốc độ máy quyết định kết quả.

### CI-40. Test ổ cắm thật của Kết nối Claude chờ quá hạn khi nhóm luồng Swift bận

- **Dấu hiệu:** `AgentSocketServerTests\.swift:[0-9]+.*(client|third)\.(receive|next)\(\)`
- **Lần gặp:** 2. Lần 1 (23/12, PR 467 sau khi gộp main có TY.1, job macos): "Lời chào đúng: bắt tay MCP qua ổ cắm thật" và "Tối đa 2 kết nối" đỏ sau đúng 300 giây; các bộ test khác cùng đứng tới giây 313. Lần 2 (PR 474, job coverage Linux): sau khi test thôi đọc chặn, hai test vẫn đỏ sau 30 giây.
- **Nguyên nhân:** máy chủ trả lời qua `Task { await session.handle }`, tức cần một luồng của nhóm luồng Swift (rộng bằng số nhân). Lần 1: test đồng bộ gọi `read()` chặn ngay trên nhóm luồng, máy CI macOS 3 nhân cạn luồng, không ai chạy được tới khi hết hạn. Lần 2: test không chặn nữa nhưng các bộ test nặng khác (thử ngẫu nhiên 150 giây) giữ hết nhóm luồng trên máy coverage. Container Linux 4 nhân cục bộ chỉ chậm chứ không cạn hẳn nên kiểm cục bộ vẫn đạt.
- **Cách sửa:** việc `async` của phiên chạy trên `AgentSessionExecutor` (hàng đợi GCD riêng, `Task(executorPreference:)`), không phụ thuộc nhóm luồng Swift; app cũng hưởng lợi khi nhóm luồng bận dựng hình. Test thành `async`, khách thử đọc ở `Thread` riêng (`TestClient.next()`). Test mới "Nhóm luồng Swift bận hết: máy chủ vẫn trả lời ngay" chiếm mọi luồng của nhóm 2,5 giây rồi hỏi: mã cũ trả lời sau 2,2 giây (đỏ), mã mới dưới 1,5 giây.
- **Phòng:** mã phục vụ trên luồng riêng mà phải chờ việc `async` thì cho việc đó một executor riêng, đừng để nó tranh nhóm luồng Swift. Test có đọc ghi chặn thì đọc ở luồng riêng. Nới hạn chờ không sửa được lỗi này.

### CI-41. Thêm phím mặc định mà quên bảng phím cũ của test K2

- **Dấu hiệu:** `KeyBindingParityTests\.swift:[0-9]+.*mismatches\.isEmpty`
- **Lần gặp:** 1 (23/12, PR 484, `check.sh --full` trên MacBook): thêm `C V P B I E` vào `KeyBindingDefaults` thì "Mọi mã phím 0 đến 127…" báo `cũ nil → goToGroup(...)`. Linux không chạy test App nên `check.sh --quick` đạt.
- **Nguyên nhân:** test K2 so bảng phím mặc định với bản sao `legacyKey` viết cứng; phím mới chỉ có ở bảng mới.
- **Cách sửa:** thêm phím mới vào `legacyKey` trong `App/TrinhChieuTests/KeyBindingParityTests.swift` kèm dòng ghi chú "(phím mới)", như `⌃⌘D`, `M`.
- **Phòng:** PR thêm hay đổi dòng ở `KeyBindingDefaults` thì sửa `legacyKey` trong cùng PR.

### CI-42. Test App so chữ tiếng Việt nhưng app chạy tiếng Anh

- **Dấu hiệu:** `✘ Test .*Expectation failed: .*→ "[A-Z][a-z]+[^"]*"\) == "[^"]*[àáảãạăâđèéêìíòóôơùúưỳý]`
- **Lần gặp:** 1 (24/12, PR 491 TQ.1, job macos): 51 test đỏ kiểu `(row.kindLabel → "Hymns") == "Thánh ca"`, `LiveClock.dayText → "Sunday 29/11/2026"`; không có lỗi biên dịch.
- **Nguyên nhân:** từ TQ.1 bảng chuỗi có bản `en`. Máy CI macOS để tiếng Anh nên app chủ của test chọn `en`; lựa chọn mặc định Tiếng Việt ghi ở `TrinhChieuApp.init` thì đã muộn vì thuộc tính `@State` dựng trước và tra chữ trước.
- **Cách sửa:** `scripts/check.sh --full` thêm `-testLanguage vi` cho `xcodebuild test`; điểm vào `TrinhChieuMain` ghi `AppleLanguages` trước mọi lần tra chữ (`App/TrinhChieu/TrinhChieuApp.swift`).
- **Phòng:** test kiểm chữ giao diện thì so bản tiếng Việt và chạy qua `check.sh`; test riêng cho tiếng Anh tra bảng chuỗi trực tiếp, đừng dựa vào ngôn ngữ của máy.

### CI-43. TSan báo tranh luồng nhầm trong trình xử lý hoàn tất của Metal

- **Dấu hiệu:** `SUMMARY: ThreadSanitizer: data race .*(addCompletedHandler|MTLDispatchListApply|FinishedFrames)` (stack có `MTLDispatchListApply`)
- **Lần gặp:** 1 (24/12, PR 487, bước TSan gói Media của job macos; lần chạy TSan cục bộ trên MacBook không báo). Cùng job, lượt trước đỏ ở `LightingSessionTests` "Bộ thử ngẫu nhiên…" (`openTransportCount` còn 1 sau `stop`) và hiệu năng SemanticSearch (CI-13), cả hai không thuộc phần PR sửa, chạy lại thì xanh.
- **Nguyên nhân:** TSan không thấy thứ tự giữa lúc tạo đối tượng ở một luồng và lúc trình xử lý hoàn tất của Metal đọc trường của đối tượng đó: hàng đợi nội bộ của Metal không được TSan theo dõi. Đọc trường `lock` của lớp `FinishedFrames` (tạo ở luồng test) bị báo là tranh với `init`.
- **Cách sửa:** trình xử lý hoàn tất chỉ dùng giá trị chụp trên luồng vẽ (bản sao `struct` bọc `OSAllocatedUnfairLock`), không đọc trường của lớp tạo ở luồng khác. `FinishedFrames` đổi sang `struct` (PR 487). Không thêm mẫu loại trừ cho mã TrinhChieu.
- **Phòng:** closure gắn `addCompletedHandler`, `addScheduledHandler` chỉ chụp giá trị hoặc khoá; chạy `swift test --sanitize=thread --no-parallel --filter RenderStressTests` (đúng lệnh CI) trước khi đẩy thay đổi ở phần đó.

### CI-44. Test lõi văng Signal 11 ở máy mình sau khi thêm trường vào kiểu nằm trong `ShowState`

- **Dấu hiệu:** `Program crashed: Bad pointer dereference|outlined (consume|release) of ShowState`
- **Lần gặp:** 2 (28/12: thêm `RenderScene.cutSerial`, `LibraryStoreTests` văng trong GRDB, dấu hiệu chỉ có `Bad pointer dereference`; build lại các module lõi thì đạt) (24/12, TB.8 PR 2, `check.sh --quick` trong container): thêm `ZoomRibbonStyle.lift` thì `ShowJournalCommandsTests` và "Sổ trạng thái: hiệu năng" văng trong `ShowJournal.flush()`; main đạt.
- **Nguyên nhân:** bản build dở (incremental) của `.build` giữ mã cũ biên dịch theo cỡ `ShowState` cũ. Build sạch (`--build-path` mới) thì 3.810 test đạt. Không phải lỗi mã.
- **Cách sửa:** build lại sạch: `swift build --package-path Packages/TrinhChieuCore --build-path /tmp/b2 --build-tests` rồi `swift test ... --build-path /tmp/b2 --skip-build`. Không sửa `ShowJournal`.
- **Phòng:** đổi cỡ kiểu nằm trong `ShowState` (thêm trường vào `ShowSettings`, kiểu Dải, Cảnh…) mà test văng con trỏ hỏng thì build sạch trước khi tìm lỗi.

### CI-45. "Đồng hồ hệ thống" không đếm được nhịp nào trong 1,5 giây

- **Dấu hiệu:** `ShowControllerTests.swift:541.*counter.count >= 1|Đếm nhịp mỗi giây và dừng được.*failed`
- **Lần gặp:** 1 (24/12, TQ.1 PR 4d, `check.sh --full` lượt đầu trên Mac Studio; lượt hai đạt 25/25, chạy riêng `SystemShowClockTests` 3 lần đều đạt). PR không đụng `ShowClock`.
- **Nguyên nhân (suy đoán, Cần xác nhận):** suite chạy trên `@MainActor`, nhịp đầu của `SystemShowClock` tới sau 1 giây; khi máy bận và nhiều test cùng giữ luồng chính, nhịp trễ quá cửa sổ chờ 1,5 giây.
- **Cách sửa:** chưa sửa mã. Chạy lại `check.sh --full` một lần; đạt thì merge và ghi cả hai lượt vào PR. Đỏ lần hai thì xem `SystemShowClock` có bị chặn nhịp thật không.
- **Phòng:** gặp lại thì nới cửa sổ chờ (chờ tới khi có nhịp, hạn 90 giây) thay vì ngủ cố định 1,5 giây; ghi vào `docs/so-cach-ly-test.md` nếu lặp.

### CI-46. Test đọc ra mẫu chữ chưa điền ("%@: ghi đè %@ bằng %@") vì test khác gắn bộ tra chữ toàn cục

- **Dấu hiệu:** `(ImportPreviewTests|RigTableEditingTests)\.swift.*%@`
- **Lần gặp:** 1 (25/12, PR 508, `check.sh --full` trên Mac Studio, 4 chỗ kiểm đỏ; Linux chạy cùng commit không gặp).
- **Nguyên nhân:** test mới gắn `SettingsTransferUIText.setLookup`, `LightingUIText.setLookup` bằng bộ tra trả nguyên mẫu, không điền tham số. Bộ tra là biến toàn cục, suite khác chạy song song đọc phải. `.serialized` chỉ xếp thứ tự trong suite của nó.
- **Cách sửa:** bộ tra giả trả `fill(key, arguments)`, giống hệt khi chưa gắn, nên suite chạy cạnh không thấy khác.
- **Phòng:** test đổi biến toàn cục phải giữ nguyên kết quả cho mọi nơi gọi khác, chỉ nhận riêng khoá của chính nó.

### CI-47. Trang remote kẹt "Mất kết nối, đang nối lại" mà CI vẫn xanh: JS của trang không được chạy

- **Dấu hiệu:** `kiem-trang-remote\.js|is not a function|app\.js ném lỗi`
- **Lần gặp:** 1 (25/12, PR 501 đã merge; Mac Studio thấy khi ghép điện thoại thật).
- **Nguyên nhân:** trong `render()` của `remote/app.js`, vòng lặp `for (var t = 0; …)` che hàm dịch `t()` (biến `var` nâng lên đầu hàm), nên `t("…")` ném `TypeError: t is not a function` ở lần vẽ đầu. remote-replay chỉ chạy phía máy chủ nên không bắt được.
- **Cách sửa:** đổi tên biến vòng lặp (`ti`); thêm `scripts/kiem-trang-remote.js` chạy thật app.js trong DOM giả dựng từ index.html, cả vi và en (luồng mở, resync, bấm 4 thẻ, lệnh bị 403, rớt luồng; bản en soát không còn chữ Việt). `check.sh` gọi bước này; CI cài `nodejs`.
- **Phòng:** sửa JS của trang web nhúng (remote, hội chúng, phụ đề) phải có test chạy thật JS; không đặt tên biến trùng hàm dùng chung (`t`, `$`, `el`).

### CI-48. Tệp lõi dùng `CGRect` chỉ `import Foundation`: Linux biên dịch được, macOS không

- **Dấu hiệu:** `value of type 'CGRect' has no member '(minX|maxX|minY|maxY|width|height|intersection|union)'|binary operator '==' cannot be applied to two 'CGRect'`
- **Lần gặp:** 1 (25/12, TH.1 PR 2, PR 507, `check.sh --full` trên Mac Studio hỏng từ bước Build TrinhChieuCore; `--quick` trong container đạt).
- **Nguyên nhân:** trên Linux, swift-corelibs-foundation tự khai báo `CGRect` cùng các thuộc tính hình học; trên macOS `Foundation` chỉ mang kiểu `CGRect` còn phần mở rộng (`minX`, `width`, `intersection`, `==`…) nằm ở `CoreGraphics`.
- **Cách sửa:** thêm `#if canImport(CoreGraphics)` / `import CoreGraphics` / `#endif` sau `import Foundation` (như `WebPagePark.swift`).
- **Phòng:** tệp lõi mới dùng `CGRect`, `CGPoint`, `CGSize` thì thêm khối import này ngay; `--quick` trên Linux không bắt được lỗi này (mục 3).

### CI-49. `DispatchSemaphore.wait()` trong hàm test `async`: Linux biên dịch được, macOS không

- **Dấu hiệu:** `instance method 'wait' is unavailable from asynchronous contexts`
- **Lần gặp:** 1 (25/12, sửa lỗi đợt 3, PR 515, `WriteGateTests.swift:21`; `check.sh --full` trên Mac Studio hỏng ở bước build test lõi, `--quick` trong container đạt).
- **Nguyên nhân:** SDK macOS đánh dấu `DispatchSemaphore.wait()` (và `NSLock.lock()`) `@available(*, noasync)`; swift-corelibs-libdispatch trên Linux không có dấu này.
- **Cách sửa:** để hàm test đồng bộ (`func … throws`, không `async`) và chạy phần chặn trên `Thread.detachNewThread`, chờ bằng `wait(timeout:)`; hoặc dùng `withCheckedContinuation` thay semaphore.
- **Phòng:** không gọi `wait()` của semaphore, `lock()` của `NSLock` trực tiếp trong hàm `async`, kể cả test; `--quick` trên Linux không bắt được (mục 3).

### CI-50. Thuộc tính trong `Task` lồng sau `guard let self` thiếu `self.`: Xcode trên Mac Studio biên dịch được, máy CI macOS không

- **Dấu hiệu:** `reference to property '.*' in closure requires explicit use of 'self' to make capture semantics explicit`
- **Lần gặp:** 1 (25/12, `WebPageAudio.swift:154` từ PR 507, lộ ở CI macOS của PR 525 và của `main`; `check.sh --full` trên Mac Studio vẫn đạt).
- **Nguyên nhân:** `Task { [weak self] in … guard let self … }` lồng trong một closure khác: trình biên dịch mới cho bỏ `self.` sau `guard let self`, bản Xcode trên máy CI GitHub cũ hơn thì không cho khi closure lồng nhau.
- **Cách sửa:** viết rõ `self.` cho mọi thuộc tính dùng sau `guard let self` trong closure lồng.
- **Phòng:** trong `Task` lồng, luôn viết `self.`; `--quick` trên Linux và Mac Studio không bắt được (mục 3).

### CI-51. Test đo đồng hồ trong bộ test lõi chạy song song: bể luồng async bị test khác chiếm

- **Dấu hiệu:** `hangingVolumeFinishes.*Expectation failed: \(Date\(\)\.timeIntervalSince\(started\)`
- **Lần gặp:** 3 (25–26/12, `PreflightTests.hangingVolumeFinishes` mã R4, CI core của PR 515 và các PR sau, có PR 530 không đổi `Packages`; 66–95 giây so với ngưỡng 40; chạy riêng thì đạt).
- **Nguyên nhân:** không do mã R4 (đọc ổ chạy trên `Thread` riêng, hạn đo bằng `DispatchQueue`, không giữ luồng của bể). Đo 26/12 với `taskset -c 0,1 swift test`: phép kiểm bắt đầu chạy sau 19 giây và báo cáo ra sau 26 giây, vì các test khác chặn luồng của bể hợp tác (`Thread.sleep`, `usleep`, chờ semaphore trong tác vụ) nên tác vụ của test này phải xếp hàng. Máy CI ít nhân nên chờ lâu hơn.
- **Cách sửa:** không đo đồng hồ; kiểm điều thật cần kiểm (ổ giả chỉ trả lời sau khi đã có báo cáo, đếm số lần hỏi ổ), và nới hạn mỗi phép kiểm của `Preflight` trong test để hạn 5 giây không tạo "chưa kiểm xong" giả.
- **Phòng:** test lõi không so thời gian chạy với ngưỡng giây trừ khi nằm trong suite "PerformanceTests" (chạy riêng, tuần tự); test mô phỏng ổ treo thì chặn bằng semaphore và nhả ở cuối thay vì ngủ cố định.

### CI-52. Test đồng hồ ngủ cố định rồi đòi có nhịp: đỏ khi MainActor bận

- **Dấu hiệu:** `ShowControllerTests.swift:5[0-9]{2}.*counter.count >= 1`
- **Lần gặp:** 2 (26/12, PR 530, `check.sh --full` trên Mac Studio; chạy riêng đạt. 28/12, core Ubuntu của PR 577 chỉ sửa tài liệu, sau bản sửa hạn 90 giây: `counter.count → 0`, test chạy 111 giây, cùng lượt nhiều test vặt chạy 40–90 giây).
- **Nguyên nhân:** `SystemShowClockTests.ticksAndStops` ngủ 1,5 giây chờ nhịp 1 giây; cả bộ test chạy song song, có test khác chặn luồng của bể async (cùng gốc với CI-51), nên nhịp đầu tới muộn.
- **Cách sửa:** vòng chờ tới khi điều kiện đúng, có hạn rộng (90 giây; container 26/12 đo nhịp đầu trễ hơn 60 giây khi bể async bị chặn), thay cho ngủ cố định.
- **Nguyên nhân thật (28/12):** hạn giờ chạy đua với nhịp. Khi MainActor bị chặn lâu hơn hạn, nhịp chờ 50 ms của vòng chờ và nhịp 1 giây của đồng hồ cùng xếp hàng; việc của vòng chờ hết giờ ngủ trước nên chạy trước, thấy đã quá hạn, gọi `stopTicking()` và huỷ luôn nhịp đang xếp hàng, nên đếm 0 dù đồng hồ chạy đúng. Tái hiện bằng một tác vụ chặn MainActor 3 giây với hạn 2 giây: đỏ đúng `counter.count → 0`. Nên tăng hạn không chữa được. Không phải lỗi `SystemShowClock`: MainActor rảnh lại là nhịp tới ngay.
- **Cách sửa lần 2:** bỏ hạn giờ; test chờ nhịp đầu bằng `withCheckedContinuation` mà bộ đếm nhịp trả, kèm `.timeLimit(.minutes(5))` chỉ để không treo nếu đồng hồ hỏng thật. Cùng tác vụ chặn 3 giây, test đạt.
- **Phòng:** test chờ việc hẹn giờ thì chờ chính sự kiện đó (continuation, luồng sự kiện), không dừng việc theo đồng hồ ngoài; nếu buộc phải có hạn thì đừng huỷ việc đang chờ khi hết hạn mà để `timeLimit` của Swift Testing bắt.

### CI-53. Test K14 của Kết nối Claude so thời gian lời `busy` với 1 giây

- **Dấu hiệu:** `busyAnswersFast.*Expectation failed: \(elapsed`
- **Lần gặp:** 1 (26/12, CI macOS của PR 534; 4,9 giây so với ngưỡng 1 giây; PR 534 không đổi `AgentLink`).
- **Nguyên nhân:** test đo đồng hồ từ lúc gửi tới lúc có lời đáp; trên máy CI macOS bận, luồng chờ của `Outbox` và luồng đọc của cầu được xếp lịch chậm, cùng kiểu CI-51. Mã không chậm: lời `busy` là dòng máy chủ gửi ngay khi từ chối.
- **Cách sửa:** bỏ phép đo giờ; kiểm điều thật cần kiểm: có lời đáp lỗi mang đúng chữ `AgentLinkText.busy` (cầu không có hạn chờ riêng, nên có lời đáp là khách không phải chờ hết hạn 30 giây của Claude Code) và máy chủ vẫn chỉ giữ đúng số kết nối trần. Hạn chờ 60 giây chỉ để test không treo.
- **Phòng:** như CI-51: test ổ cắm, cầu, phiên không so thời gian chạy với ngưỡng giây; muốn chứng minh "trả lời ngay" thì kiểm dạng lời đáp (dòng `busy`, mã lỗi) thay vì đo giờ.

### CI-54. Test đòi khoá băm không chứa một dãy số ngắn: muối ngẫu nhiên đôi khi sinh đúng dãy đó

- **Dấu hiệu:** `AudienceInboxTests.swift:1[0-9]{2}.*contains\("192"\)`
- **Lần gặp:** 1 (26/12, PR 538, core Ubuntu; khoá `sc192b24e00536ebe`).
- **Nguyên nhân:** `senderKey` là 16 chữ hex băm với muối ngẫu nhiên mỗi buổi; xác suất chứa "192" khoảng 0,3% mỗi lần chạy, không phải lỗi mã.
- **Cách sửa:** bỏ kiểm "192", kiểm khoá không chứa phần địa chỉ có dấu chấm và không có dấu chấm nào (`AudienceInboxTests.senderKeys`).
- **Phòng:** test về chuỗi ngẫu nhiên hay băm không đòi vắng một dãy ngắn có thể xuất hiện tình cờ; kiểm ký tự không thể có (dấu chấm trong hex).

### CI-55. Test hiệu năng đo một lần, ngưỡng sát: máy CI chậm một nhịp là đỏ

- **Dấu hiệu:** `MediaCleanupTests\.swift:[0-9]+.*elapsed < 1\.5`
- **Lần gặp:** 1 (26/12, PR 535, job `macos`: 1,507 giây so với hạn 1,5 giây).
- **Nguyên nhân:** `MediaCleanupPerformanceTests` đo đúng một lần quét 2 000 bộ, 3 000 media; máy macOS dùng chung của CI có lúc chậm một nhịp, chỉ cần 7 mili giây là vượt ngưỡng đặc tả.
- **Cách sửa:** quét ba lần trên cùng thư viện, lấy lần nhanh nhất so với ngưỡng; điều cần kiểm là thuật toán không chậm theo số tài liệu, không phải độ ổn định của máy CI.
- **Phòng:** test hiệu năng đo thời gian thật thì lấy lần nhanh nhất (hoặc trung vị) của vài lần, không đo một lần với ngưỡng sát.

### CI-57. Chèn kiểu mới giữa thuộc tính `@discardableResult` và hàm cũ: macOS không biên dịch App

- **Dấu hiệu:** `error: '@discardableResult' attribute cannot be applied to this declaration`
- **Lần gặp:** 1 (26/12, PR 544, `check.sh --full` trên Mac Studio; `LivePlacementCommands.swift:194`).
- **Nguyên nhân:** khi đổi hàm trả `Bool` thành trả `enum LookSaveOutcome`, enum mới được chèn ngay dưới chú thích và `@discardableResult` cũ của hàm, nên thuộc tính rơi vào enum. Linux không biên dịch App nên container không bắt được.
- **Cách sửa:** xoá chú thích cũ và `@discardableResult` thừa phía trên enum (hàm đã có thuộc tính riêng).
- **Phòng:** chèn khai báo mới ngay trên một hàm có sẵn thì đọc lại vài dòng phía trên chỗ chèn: chú thích `///` và thuộc tính (`@discardableResult`, `@MainActor`, `@objc`) phải đi liền với đúng khai báo của nó. Soát nhanh: dòng chỉ có thuộc tính mà dòng sau là `///` là dấu hiệu chèn lệch.

### CI-58. Trần đệm của đầu ra bề mặt (M19) mà bên nhận giả trong test giữ mọi đệm: vòng bỏ nhịp, không bao giờ thấy cảnh mới

- **Dấu hiệu:** `SurfaceLoopTests\.swift:[0-9]+.*isClose\(to: SceneKit\.blue\)`
- **Lần gặp:** 2 (26/12, PR 544, `check.sh --full` trên Mac Studio: 6,4 giây rồi 23,2 giây khi cả bộ chạy song song; chạy riêng đạt 0,47 giây; 541, 542, 543, 545 cùng ngày đều đạt vì chưa có M19).
- **Nguyên nhân:** M19 đặt trần số đệm pool cấp cùng lúc (`SurfaceLoop.bufferLimit`, lúc đó 6). Bên nhận giả `Frames` của test giữ mọi đệm đã nhận. Máy tải thì lớp còn chờ dựng lâu hơn (mỗi nhịp dựng đệm mới) và mỗi giây vẫn dựng lại một lần, nên trước khi cảnh xanh tới, test đã giữ đủ 6 đệm; pool từ chối, vòng bỏ mọi nhịp sau. Nới hạn chờ (lần sửa đầu) không chữa được.
- **Cách sửa:** bên nhận giả chỉ giữ vài đệm gần nhất như bên nhận thật (`Frames(keep:)`); thêm test `boundedPoolRecoversWhenReceiverReleases` (giữ hết thì dừng ở trần, nhả thì cảnh mới lên ngay). Trần nâng lên 12 cho đủ chỗ bộ ghi (4 khung chờ cộng khung bộ mã hoá giữ) và camera ảo.
- **Phòng:** test có bên nhận giả của pool hay hàng đợi có trần thì nhả tài nguyên như bên nhận thật; đặt trần mới cho pool thì soát mọi bên nhận (test và mã thật) xem có giữ quá trần không.
- **Lần 3 (26/12, PR 547, `reusesSettledFrame`):** cửa sổ "12 đệm mới nhất" của bên nhận giả trôi; máy tải thì lần đọc tới muộn, cửa sổ vắt qua lần dựng lại mỗi giây nên các khung không còn là cùng một đệm. Sửa: đọc các khung đầu tiên (`Frames(head:)`), tìm khung đứng yên đầu tiên thay vì giả định bỏ đúng hai khung. Vòng vẽ không sai.

### CI-59. Mã App viết ở container: giá trị mặc định thuộc main actor trong hàm `nonisolated`, subscript không có

- **Dấu hiệu:** `main actor-isolated default value in a nonisolated context|extraneous argument label 'id:' in subscript`
- **Lần gặp:** 2 (26/12, PR 547, `check.sh --full` trên Mac Studio: `MediaThumbnails.swift:224`, `SlideActionText.swift:83`; 30/12, PR 638: `Workspaces.swift:426`, `enum LiveTray { static let gap = PaneDivider.gutterThickness }`).
- **Nguyên nhân:** (1) thêm tham số `timeout: Duration = deadline` cho `nonisolated static func withDeadline`, mà `deadline` là `static let` của lớp `@MainActor`; (2) dùng `inputSources[id: id]` như `IdentifiedArray`, nhưng `InputSourceList` chỉ có mảng `sources`. Container không biên dịch App nên không bắt được.
- **Cách sửa:** `nonisolated static let deadline`; `inputSources.sources.first(where: { $0.id == id })`.
- **Phòng:** hằng `static let` của enum/struct thường (không cách ly) không được lấy giá trị từ hằng của kiểu `View` (main actor): ghi số thẳng hoặc đánh dấu `nonisolated`. Hàm `nonisolated` trong kiểu `@MainActor` chỉ dùng hằng `nonisolated` (kể cả ở giá trị mặc định); gọi API của kiểu chưa đọc thì mở định nghĩa của nó trước, không đoán theo kiểu khác.

### CI-60. Test Media viết ở container: `PixelRect` nhận `Double`, truyền biến `Int`

- **Dấu hiệu:** `cannot convert value of type 'Int' to expected argument type 'Double'`
- **Lần gặp:** 1 (26/12, PR 553, `check.sh --full` trên Mac Studio: `TextMotionOutgoingRenderTests.swift:36`).
- **Nguyên nhân:** hàm phụ trợ của test khai `x: Int` rồi truyền vào `PixelRect(x:)`, mà các trường của `PixelRect` là `Double`. Số viết thẳng (`960`) tự thành `Double` nên các test khác không vấp; biến kiểu `Int` thì không. Container không biên dịch TrinhChieuMedia nên không bắt được.
- **Cách sửa:** khai `x: Double`.
- **Phòng:** tham số của hàm phụ trợ đi vào `PixelRect`, `PixelSize`, `CGRect` khai đúng kiểu `Double` hay `CGFloat`; mở định nghĩa kiểu trước khi viết test cho target không biên dịch được trên Linux.

### CI-61. Test tiếng video quay lại cảnh trượt khi máy tải: tiếng về rồi bị tắt vì vai chính "lâu không lấy khung"

- **Dấu hiệu:** `VideoAudioFadePoolTests.swift:83` (`presentKeepsOrRestores`), `pool.isAudible(video.playbackID) == true` sai; chạy riêng thì đạt.
- **Lần gặp:** 1 (26/12, PR 555, `check.sh --full` trên Mac Studio, chỉ khi dựng App cùng lúc làm máy tải nặng).
- **Nguyên nhân:** lỗi thật, có từ trước PR 555. Khi video quay lại cảnh chính, `programSceneDidChange` tính lại tắt hay mở tiếng theo lần cuối vai chính lấy khung (`programGrace` 0,5 giây). Lúc mờ tiếng thì không ai lấy khung, nên quay lại sau hơn 0,5 giây thì tiếng bị tắt tới lượt dọn kế (tới 1 giây im). Trong test, máy tải làm nhịp chờ 20 ms kéo dài quá 0,5 giây nên lộ ra.
- **Cách sửa:** video quay lại cảnh chính thì tính như vai chính vừa lấy khung (`roleLastUse[.program] = now`, chỉ khi vai chính đã từng lấy). Thêm test `restoresAfterIdleGrace` chờ hẳn quá `programGrace` rồi quay lại cảnh, trượt ổn định khi chưa sửa.
- **Phòng:** test phụ thuộc giờ thì viết thêm một bản chờ hẳn quá ngưỡng để lỗi lộ ổn định; không nới thời gian chờ hay chạy lại cho qua.

### CI-62. Test chạy tiến trình con của nhập PPTX: tiến trình xong mà chữ in ra rỗng

- **Dấu hiệu:** `PPTXConverterTests.swift:23` (`finishes`), `result.output.contains("xin chào")` sai, `output` rỗng; lần chạy lại thì đạt.
- **Lần gặp:** 1 (28/12, job macOS trên `main` sau PR 571, `7fb4da2`; PR 571 không đụng phần này).
- **Nguyên nhân:** lỗi thật của `PPTXConverter.run`, không chỉ của test. Đầu ra được đọc bằng `readabilityHandler` trên hàng đợi riêng, còn lúc tiến trình thoát thì `terminationHandler` gỡ bộ đọc, `readToEnd()` rồi trả kết quả ngay. Khi bộ đọc vừa lấy chữ khỏi ống mà chưa kịp gom, `readToEnd()` thấy ống rỗng và kết quả đi ra không có chữ; hai luồng cùng đọc một ống. Khi nhập PPTX thật, lời báo lỗi của Keynote, PowerPoint có thể mất theo cách này.
- **Cách sửa:** một bộ đọc duy nhất chạy nền, đọc bằng `read(2)` trên `fileDescriptor` (có gì trả nấy) tới hết ống; kết quả chỉ trả khi đủ cả hai việc, tiến trình thoát và ống hết (`ProcessJoin` trong `Packages/TrinhChieuMedia/Sources/MediaImport/PPTXConverter.swift`). Hết hạn vẫn dừng tiến trình và trả ngay như cũ. Tiến trình cháu còn giữ đầu ghi (ống không bao giờ hết; bản cũ còn treo hẳn ở `readToEnd()` trong `terminationHandler`): sau khi tiến trình thoát chờ thêm 2 giây (`drainGrace`) rồi trả phần chữ đã đọc, test `grandchildHoldsPipe`. Lần kiểm đầu trên Mac Studio (`71252e5`) trượt `grandchildHoldsPipe`, chữ rỗng: `FileHandle.read(upToCount:)` chờ đủ số byte hoặc hết ống mới trả, nên chữ kẹt trong lần đọc đang chặn; đổi sang `read(2)`. Lưu ý: `Process` của Foundation trên Linux không báo thoát khi tiến trình cháu còn sống, nên test này chỉ có nghĩa trên macOS. Thử 400 lần liền trên Linux bằng bản chép riêng: không lần nào mất chữ.
- **Phòng:** không dùng `FileHandle.read(upToCount:)` để đọc ống đang chạy (nó chờ đủ byte), dùng `read(2)`; đọc ống của tiến trình con bằng đúng một bộ đọc, và chỉ trả kết quả khi đã đọc tới hết ống, không dựa vào lúc tiến trình thoát; không chạy lại cho qua.

### CI-63. Test K14 không nhận được lời `busy` nào sau 60 giây

- **Dấu hiệu:** `Quá trần kết nối.*lines\.first`
- **Lần gặp:** 1 (28/12, job core PR 575; PR không đụng phần này).
- **Nguyên nhân:** lỗi thật của `AgentRelayClient.forward`. Máy chủ từ chối và đóng nhanh hơn lúc cầu ghi yêu cầu vào sổ: luồng đọc đã trả lỗi xong (sổ còn trống), rồi yêu cầu mới vào sổ của lần nối đã chết nên không ai trả lời, khách chờ mãi.
- **Cách sửa:** ghi hỏng hoặc lần nối vừa đóng thì chờ luồng đọc xong rồi trả nốt yêu cầu còn trong sổ; giữ dấu "đã đủ kết nối" để lời đúng. Test `busyBeforeRequestIsRecorded` dựng đúng thứ tự đó, không dựa vào giờ.
- **Phòng:** ghi vào sổ và dọn sổ ở hai luồng thì bên ghi phải kiểm lại sau khi ghi.

### CI-64. Thiếu `import` cho hàm hệ thống ở tệp App viết trên Linux

- **Dấu hiệu:** `cannot find 'CGDisplayCreateUUIDFromDisplayID' in scope`
- **Lần gặp:** 1 (28/12, PR 575, `check.sh --full` trên Mac Studio).
- **Nguyên nhân:** hàm nằm ở ColorSync, không phải CoreGraphics; tệp mới chỉ import CoreGraphics và Foundation.
- **Cách sửa:** `import AppKit` như `OutputRouter.swift`.
- **Phòng:** dùng lại hàm hệ thống từ tệp khác thì chép cả dòng `import` của tệp đó.

### CI-65. Test thử lại của bộ dịch dùng hạn 600 giây thật: dưới TSan hạn hết giữa chừng

- **Dấu hiệu:** `ClaudeTranslatorTests\.swift:[0-9]+:[0-9]+: (Caught error: unavailable\(status: 429\)|Expectation failed: \(transport\.requests\.count → 1\))`
- **Lần gặp:** 1 (2026-12-28, job tsan trên main `84a555c`, lúc phát hành 0.9.41): "429 rồi thành công" (dòng 171) và "500 liên tiếp" (dòng 188) chỉ thấy 1 yêu cầu thay vì 2 và 3.
- **Nguyên nhân:** lỗi của test, không phải của bộ dịch. `makeTranslator` mặc định `timeout: 600` giây theo đồng hồ thật. Dưới Thread Sanitizer cả bộ 4.199 test chạy cùng lúc, các bộ thử ngẫu nhiên nặng (Phát Cảnh đèn 1.009 giây) chiếm bể luồng, nên test bắt đầu 09:23:41 mà tới 09:35:13 (692 giây) mới nhận được lượt trả lời 429 đầu tiên. Lúc đó hạn 600 giây đã qua, `ClaudeTranslator.perform` thấy không còn thời gian cho lần thử lại nên báo `unavailable` ngay, đúng như thiết kế (khi chiếu thật hạn là 3 giây, quá hạn thì bỏ cụm).
- **Cách sửa:** test không thử thời hạn dùng `noDeadline` (86.400 giây) làm mặc định của `makeTranslator`; ba test hàng chờ dùng `timeout: 30` cũng đổi sang `noDeadline`. Test thử thời hạn (0,2 và 0,3 giây) giữ nguyên.
- **Phòng:** test không nhằm thử thời hạn thì không đặt hạn theo đồng hồ thật "đủ lớn" như 30 hay 600 giây: dưới TSan một lần chờ có thể trễ hơn 10 phút. Dùng hạn coi như vô hạn, hoặc đồng hồ giả (`CaptionClock`).

### CI-66. "Bảng chuỗi giao diện" đỏ: câu tiếng Việt mới chưa có bản Anh

- **Dấu hiệu:** `chưa có bản Anh:|chưa qua bảng chuỗi:|lỗi bảng chuỗi \(scripts/ngon-ngu.py\)`
- **Lần gặp:** 0 (bật 28/12, TQ.1 PR 7; Phuoc hỏi "Các chức năng mới có tự động ra bản tiếng Anh ko").
- **Nguyên nhân:** `check.sh` chạy `scripts/ngon-ngu.py --check --strict`. PR thêm chữ tiếng Việt trên giao diện mà chưa thêm bản Anh vào `App/Resources/Localizable.xcstrings`, hoặc thêm câu `"…\(x)…"` tiếng Việt làm tệp vượt mốc `scripts/ngon-ngu-moc-cho-dien.json`.
- **Cách sửa:** thêm bản Anh bằng `scripts/ngon-ngu.py --import tệp.json`; câu có chỗ điền viết `UIText.s("mẫu %@", "\(x)")` rồi thêm bản Anh của mẫu. Câu kiểu `String` ở App bọc `String(localized:)`. Chữ không lên giao diện người điều khiển (LED, màn nhắc, trang hội chúng, dữ liệu, nhật ký nhiều dòng): ghi `// giữ tiếng Việt: <lý do>` ngay trên dòng, hay thêm đường dẫn vào `scripts/ngon-ngu-giu-tieng-viet.txt`. Không nâng mốc bằng tay.
- **Phòng:** chạy `scripts/ngon-ngu.py --check --strict` (vài giây) trước khi đẩy PR có chữ giao diện.

### CI-67. Ảnh chụp cảnh JSON lệch sau khi thêm trường vào `RenderScene`

- **Dấu hiệu:** `(SceneSnapshotTests|InputSnapshotTests|CaptionSnapshotTests|LayerSnapshotTests)\.swift:[0-9]+:[0-9]+: Issue recorded`
- **Lần gặp:** 1 (28/12, PR 587: 62 tệp ở `Packages/TrinhChieuCore/Tests/LibraryStoreTests/Fixtures/scenes/` thiếu khoá `morph` mới của đầu ra chính và cửa sổ phát; lộ ở `check.sh --full` trên Mac Studio, có cả ở `--quick` trên Linux).
- **Nguyên nhân:** trường mới có giá trị mặc định khác `nil` trong mọi cảnh (morph Vừa 0,6 giây) nên mọi ảnh chụp đổi. Không phải lỗi dựng cảnh.
- **Cách sửa:** `UPDATE_SNAPSHOTS=1 swift test --package-path Packages/TrinhChieuCore --filter Snapshot`, rồi soát diff chỉ thêm đúng khoá mới (`git diff -U0 … | grep '^[-+]' | sort | uniq -c`). Lệnh ghi lại bỏ dấu xuống dòng cuối tệp: thêm lại để diff sạch.
- **Phòng:** PR thêm trường vào `RenderScene`, `RenderLayer` mà trường có giá trị trong cảnh thường thì ghi lại ảnh chụp ngay trong PR, chạy `swift test --filter Snapshot` trước khi đẩy.

### CI-68. `lệnh | grep -q` dưới `set -o pipefail` trong script phát hành: dừng dù kết quả đúng

- **Dấu hiệu:** `Màn chắn ký sai: nhóm '[^']+' \(ứng dụng '[^']+'\) hoặc thiếu Hardened Runtime`
- **Lần gặp:** 1 (28/12, phát hành 0.9.42 trên Mac Studio bằng `scripts/phat-hanh.sh`; hai nhóm in ra giống nhau, kiểm tay Màn chắn có `flags=0x10000(runtime)` và đúng Developer ID). Trên máy GitHub chưa gặp.
- **Nguyên nhân:** `! codesign -dv "$curtain" 2>&1 | grep -q 'flags=.*runtime'` chạy dưới `set -euo pipefail`. `grep -q` thoát ngay khi khớp; `codesign` còn ghi tiếp thì nhận SIGPIPE, thoát khác 0, và pipefail coi cả ống lệnh là lỗi. Có xảy ra hay không tuỳ thời điểm, nên máy này dính, máy kia không.
- **Cách sửa:** PR sửa script phát hành: lưu đầu ra vào biến (`curtain_info="$(codesign -dv … 2>&1)"`) rồi `grep -q … <<<"$curtain_info"`. Các chỗ `… | head -1` trong `phat-hanh.sh`, `cai-khoa-phat-hanh.sh`, `release-local.sh` đổi thành `| sed -n 1p` hay `awk 'NR == 1 {…}'`, vì hai lệnh này đọc hết đầu vào.
- **Phòng:** trong script có `pipefail`, không để lệnh đọc dừng sớm (`grep -q`, `grep -m`, `head`) ở cuối ống lệnh mà lệnh trước còn ghi. Đọc vào biến trước, hoặc dùng lệnh đọc hết đầu vào. Soát nhanh: `grep -nE '\| *(head|grep -[a-zA-Z]*[qm])' scripts/*.sh`.

### CI-69. Biểu thức số học dài gán cho `CGFloat`: trình biên dịch macOS hết giờ suy kiểu

- **Dấu hiệu:** `error: the compiler is unable to type-check this expression in reasonable time`
- **Lần gặp:** 2 (28/12, CI macOS của PR 588 trên main sau #584, `App/TrinhChieu/Live/MonitorBand.swift:606`; Mac Studio dựng qua được nên lỗi tuỳ máy. 31/12, PR 696 `CoreModel/Editing/SongOrderFit.swift`: `8.0 + 16 + 14 + 4 + 8 + (editable ? 18 + 30 : 0)` hỏng trên Mac Studio, Linux qua).
- **Nguyên nhân:** `var reserved: CGFloat = 24 + 24 + 8 * 3 + (hasRows ? 24 * 2 + 1 + 8 * 2 : 0)`: nhiều hằng số nguyên, toán tử và `?:` trên một dòng, mỗi hằng có thể là nhiều kiểu số, nên số cách suy kiểu tăng vọt. Mã App không biên dịch trên Linux nên `--quick` không bắt.
- **Cách sửa:** tách thành vài `let` có ghi kiểu (`let baseRows: CGFloat = …`, `let controlRows: CGFloat = hasRows ? … : 0`) rồi cộng lại.
- **Phòng:** trong mã App, phép tính cỡ giao diện có trên ba toán tử hay có `?:` thì tách ra từng `let` có kiểu `CGFloat`.

### CI-70. Test cắm lại dây đèn chờ 2 giây, mà dây tự mở lại mỗi 1 giây: dưới TSan hết hạn trước khi gửi tiếp

- **Dấu hiệu:** `LightingSessionTests\.swift:[0-9]+:[0-9]+: Expectation failed: await waitFor\(2, tick: session\)`
- **Lần gặp:** 1 (29/12, job tsan trên main `20be0c3`; test "Dây thật qua cổng giả… cắm lại thì gửi tiếp" chạy 12 giây, suite phiên đèn 1.429 giây, cả bộ 1.831 giây).
- **Nguyên nhân:** lỗi của test, không phải của phiên đèn. Dây cắm lại vẫn cùng số máy nên vẫn là `EnttecProTransport` cũ, và đường gửi này chỉ thử mở lại cổng mỗi `reopenInterval` (1 giây) để khỏi dò liên tục khi dây rời. Đo trên container lúc máy rảnh (29/12): từ lúc cắm lại tới `.sending` mất 0,98 đến 1,02 giây, nên hạn 2 giây chỉ dư khoảng 1 giây cho nhịp dò dây, nhịp `tick` và vòng gửi. Dưới TSan, cả bộ test chạy cùng lúc nên các nhịp này tới muộn nhiều giây. Cùng kiểu với CI-51 và CI-65.
- **Cách sửa:** ba bước chờ không phải tiêu chí thời gian (dây được nhận, bắt đầu gửi, cắm lại gửi tiếp) dùng hạn `stepDeadline` 60 giây; vòng chờ trả về ngay khi đúng nên test không chậm hơn. Bước "báo rớt trong 2 giây" là tiêu chí của TL.5 nên giữ hạn 2 giây.
- **Phòng:** hạn chờ trong test phải lớn hơn hẳn nhịp cố định của mã (ở đây là mở lại mỗi 1 giây), không chỉ lớn hơn thời gian đo lúc máy rảnh; chỉ bước nào là tiêu chí đã duyệt mới giữ hạn sát.

### CI-71. Job tsan quá 40 phút: dưới TSan runtime Swift khoá mọi `swift_once`, một bộ thử nặng làm cả bể luồng async đứng chờ

- **Dấu hiệu:** `The job has exceeded the maximum execution time of 40m0s`
- **Lần gặp:** 2 (29/12, job tsan trên main `20be0c3` chạy 39 phút, bước test 1.831 giây; 30/12, tsan bấm tay của PR 602 bị huỷ ở phút 40, kèm `NodeProgramAudioTests.swift:398` đỏ sau 1.565 giây dù hạn chống treo là 180 giây).
- **Cách nhận ra:** trong log, suốt hơn 1.500 giây chỉ khoảng 60 test báo xong (gần hết là test đồng bộ của Gợi ý câu Kinh Thánh), rồi hơn 3.000 test báo xong cùng lúc; test nhẹ báo "after 1.560 seconds". Thời gian in trong log GitHub đến theo khối nên không dùng được, phải xem số giây của từng test.
- **Nguyên nhân:** chạy cả bộ dưới TSan trên container (30/12) thì tải CPU chỉ khoảng 1 trên 4 nhân. `gdb` chụp ngăn xếp cho thấy cả 4 luồng của bể async đứng ở `swift::threading_impl::once_slow` (khoá futex) trong `swift_getTupleTypeMetadata`. Dưới TSan, runtime Swift trên Linux không bao giờ đánh dấu `swift_once` là xong cho đường nhanh, nên lần gọi nào cũng phải lấy khoá. Bản debug không chuyên biệt hoá hàm generic, nên mỗi vòng `Dictionary`, `map` hay `Range` đều tra metadata tuple và lấy cùng một khoá; mọi luồng phải xếp hàng sau test đang chạy vòng lặp nóng. Thủ phạm lớn nhất là bộ thử ngẫu nhiên "Phát Cảnh đèn" (`LightingPlaybackTests.fuzz`, 150 chuỗi × 200 lệnh, mỗi khung dựng một máy đèn mới). Chạy riêng dưới TSan nó mất 632 giây, ở bản debug thường 145 giây, và nó có mặt trong mọi lần chụp ngăn xếp. Lỗi nằm ở test: app chỉ dựng lại máy đèn khi cảnh đổi, và mã máy đèn không đổi từ 16/12.
- **Cách sửa:** bộ thử đó theo `TRINHCHIEU_FUZZ_LIMIT` như các bộ thử khác: dưới TSan chạy 5×N chuỗi (10 chuỗi với N = 2). Chạy cả bộ dưới TSan trên container sau khi sửa: 4.259 test đạt trong 1.392 giây (lúc đó máy còn đang build song song), trước khi sửa thì chưa xong sau 32 phút. Hạn job giữ 40 phút.
- **Cách sửa lần 2 (30/12, sau PR 609 job vẫn 37 phút):** thêm `CorpusBudget.rounds(full, tsan:)` (gói `CorruptCorpus`): chạy thường thì đủ `full` vòng, có `TRINHCHIEU_FUZZ_LIMIT` (chỉ `check.sh --tsan` đặt) thì chạy `tsan` vòng. Đã áp cho "1.000 kịch bản ngẫu nhiên" (hai test) và "10.000 bản nháp" của Chốt sớm bản nháp, hai test 20 hạt giống của `NodeFarBudgetTests`, `CaptureSupervisorTests.fuzz` (5.000 bước) và bộ thử Phát Cảnh đèn. Sửa chính là `check.sh --tsan` chạy tuần tự (`--no-parallel`): trên container 4 nhân, cả bộ dưới TSan mất 763 giây khi chạy tuần tự, so với 1.392 giây khi chạy song song, vì các test song song chỉ xếp hàng chờ cùng một khoá. Chạy tuần tự thì 4.277 test đều đạt, kể cả test hẹn giờ.
- **Phòng:** bộ thử ngẫu nhiên hay vòng lặp nặng mới trong test dùng `CorpusBudget.rounds` để chạy ít vòng hơn dưới TSan, CI thường vẫn chạy đủ. Không bỏ `--no-parallel` ở `check.sh --tsan`. Muốn biết test nào đang giữ khoá: chạy `swift test --sanitize=thread` rồi `gdb -p <pid> -batch -ex "thread apply all bt 40"` và đếm tên test trong ngăn xếp. Muốn biết test nào nặng thật: chạy tuần tự (`--no-parallel`) rồi xếp các test theo số giây; chạy song song thì số giây chủ yếu là thời gian chờ khoá. Lượt 30/12, các test tốn nhất là "20 kịch bản hạt giống…" (83 giây), "Đường tụt còn 3 Mb/s…" (53 giây), "Kịch bản buổi nhóm phòng phụ hai giờ" (52 giây). Hướng đã thử nhưng chưa dùng: build TSan có tối ưu (`-c release -Xswiftc -enable-testing`) chạy test trong 192 giây, nhưng build mất 15 phút thay vì 6, ba test hẹn giờ đỏ và TSan báo 6 cảnh báo ở `RecordingTransport` của test đèn.

### CI-73. TSan báo "Swift access race" ở `withLock` của `Mutex` tĩnh trong test: bước tsan đỏ dù mọi test đạt

- **Dấu hiệu:** `WARNING: ThreadSanitizer: Swift access race`
- **Lần gặp:** 1 (30/12, container, `check.sh --tsan` chạy tuần tự: `ImportLimitTests.CountingImporter` (`static let running = Mutex(0)`), ba cảnh báo, `swift test` thoát mã 1 dù "4277 tests passed". Lỗi tuỳ nhịp chạy: lượt song song trước đó không báo).
- **Nguyên nhân:** bộ nhập giả của test được gọi từ nhiều luồng cùng lúc (đúng ý test: đếm số lượt chạy song song), và TSan của Swift 6.1 trên Linux coi lần gọi `withLock` lên `Mutex` khai bằng `static let` là ghi vào biến (modifying access). Theo thiết kế, `Mutex` tự khoá nên đây nhiều khả năng là báo nhầm, nhưng chưa kiểm chứng: mã app cũng có `static let … = Mutex(…)` (`UIText`, `TextMotion`, `BilingualLyrics`, `LightingUIText`, `KeychainSecrets`…), và chưa test nào gọi chúng từ nhiều luồng dưới TSan.
- **Cách sửa:** bộ đếm của test đổi sang lớp nhỏ dùng `NSLock` (`LockedCount`); chạy riêng ba lần dưới TSan đều sạch, thoát mã 0.
- **Phòng:** bước tsan đỏ mà mọi test đạt thì tìm `WARNING: ThreadSanitizer` trong log: TSan tìm thấy lỗi nào là `swift test` thoát mã khác 0. Biến tĩnh của test bị nhiều luồng gọi thì dùng `NSLock` hoặc `Atomic`, không dùng `Mutex` tĩnh.

### CI-72. Nạp rãnh AVFoundation trong hàm `@MainActor`: Xcode mới đạt, Xcode 16.4 của GitHub báo kết quả không Sendable

- **Dấu hiệu:** `non-sendable result type '\[AVAssetTrack\]' cannot be sent from nonisolated context|main actor-isolated initializer 'init\(asset:\)' cannot be called`
- **Lần gặp:** 1 (30/12, PR 608 `VideoPlayerPool.audioOffsetItem`, lộ ở job macos của main sau khi merge; `check.sh --full` trên Mac Studio đạt vì Xcode mới hơn).
- **Nguyên nhân:** `asset.loadTracks(withMediaType:)` là hàm async nonisolated trả `[AVAssetTrack]` (không Sendable). Gọi từ hàm `@MainActor` thì kết quả phải qua ranh giới cách ly; Swift 6.1 (Xcode 16.4) chặn, trình biên dịch mới hơn chấp nhận.
- **Cách sửa:** tách hai hàm. `nonisolated static func audioOffsetComposition(…) async -> sending AVMutableComposition?` nạp rãnh và dựng composition ở cùng một nơi; hàm `@MainActor audioOffsetItem` chờ composition rồi mới gọi `AVPlayerItem(asset:)`. Lần sửa đầu (PR 611 @11b22ef) tạo cả `AVPlayerItem` trong hàm nonisolated thì Xcode 16.4 đạt nhưng SDK mới trên Mac Studio (Swift 6.4) báo `main actor-isolated initializer 'init(asset:)' cannot be called from outside of the actor`.
- **Phòng:** mã gọi `load`/`loadTracks` của AVFoundation để ở hàm nonisolated, không đặt trong `@MainActor`. `AVPlayerItem`, `AVPlayer` tạo trên main. Mac Studio chạy Xcode mới hơn runner GitHub (16.4), nên PR đụng async AVFoundation phải biên dịch được ở cả hai: chờ cả job macos của GitHub lẫn `check.sh --full` local.

### CI-74. Lớp con `NSCollectionViewLayoutAttributes` thêm thuộc tính: `isEqual`/`hash` không đọc được trên Xcode 16.4

- **Dấu hiệu:** `main actor-isolated property '[A-Za-z]+' can not be referenced from a nonisolated context`
- **Lần gặp:** 1 (30/12, PR 624 `SlideGridLayoutAttributes` trong `App/TrinhChieu/Live/SlideGrid.swift`, lộ ở job macos của main sau khi merge; `check.sh --full` trên Mac Studio đạt vì Xcode mới hơn).
- **Nguyên nhân:** lớp cha (AppKit) bị suy là `@MainActor` nên thuộc tính lưu thêm ở lớp con cũng thuộc main actor, còn `isEqual(_:)`, `hash`, `copy(with:)` kế thừa từ NSObject là nonisolated. Swift 6.1 (Xcode 16.4) chặn đọc chéo; trình biên dịch mới hơn cho qua. Cùng họ CI-72: Mac Studio và runner GitHub khác bản Xcode.
- **Cách sửa:** khai báo `nonisolated(unsafe) var` cho các thuộc tính thêm (giá trị Sendable, chỉ dùng trên luồng chính trong bố cục), kèm chú thích lý do.
- **Phòng:** ghi đè `isEqual`/`hash`/`copy` ở lớp con kiểu AppKit có thuộc tính lưu thì đánh dấu `nonisolated(unsafe)` (hay để thuộc tính `let` Sendable) ngay từ đầu; PR đụng lớp con AppKit chờ cả job macos của GitHub lẫn `check.sh --full` local.

### CI-75. Kiểu lồng tên `Body` trong `ButtonStyle` (hay `View`): trùng associatedtype `Body`, kiểu không còn khớp giao thức

- **Dấu hiệu:** `does not conform to protocol 'ButtonStyle'|struct 'Body' must be as accessible as its enclosing type`
- **Lần gặp:** 1 (30/12, PR 639 `SeekUndoButtonStyle` trong `App/TrinhChieu/Live/ClipTransportStrip.swift`; lộ ở `check.sh --full` trên Mac Studio, Linux không build app).
- **Nguyên nhân:** `private struct Body: View` lồng trong kiểu theo `ButtonStyle` bị Swift lấy làm associatedtype `Body` của giao thức, nên `makeBody` trả `some View` không khớp và `Body` riêng tư thấp hơn kiểu bọc.
- **Cách sửa:** đổi tên kiểu lồng (`StyledLabel`), không dùng `Body`.
- **Phòng:** không đặt tên kiểu lồng trùng associatedtype của giao thức đang theo (`Body`, `Content`, `Configuration`, `Label`); mã App không kiểm được trên Linux (mục 3).

### CI-76. Bộ thử ngẫu nhiên phiên đèn đỏ chập chờn khi `stop`: còn một đường gửi mở, đóng thiếu gói kết thúc

- **Dấu hiệu:** `LightingSessionTests\.swift:[0-9]+:[0-9]+: .*chuỗi [0-9]+: (đóng có gói kết thúc|còn đường gửi mở)`
- **Lần gặp:** 2 (24/12, PR 487 job macos: `openTransportCount` còn 1 sau `stop`, ghi kèm CI-43; 30/12, PR 639 trên Mac Studio `check.sh --full`: dòng 511 và 515, chuỗi 18). Cả hai PR không đụng phần đèn; chạy riêng lại đạt (30/12: 5 lần, rồi lặp 34/34 lần), lượt `--full` kế tiếp đạt 25/25.
- **Nguyên nhân:** chưa rõ. Có thể do test (lần `tick` hay lần mở đường gửi chạy song song với `stop` mà test chỉ đợi `pause(0.03)`) hoặc lỗi thật của `LightingSession.stop`: một đường gửi đang mở dở lúc tắt không được đóng kèm gói kết thúc. Cần đọc `stop` và nơi mở đường gửi để phân biệt.
- **Cách sửa:** chưa sửa. Khi gặp lại: ghi số chuỗi và hạt giống, chạy `swift test --package-path Packages/TrinhChieuCore --filter LightingSessionTests` lặp với hạt giống đó; nếu tái hiện thì sửa `stop` cho chờ mọi đường gửi đang mở xong rồi đóng, không nới test.
- **Phòng:** PR không đụng phần đèn mà đỏ ở dấu hiệu này thì chạy lại một lượt và ghi thêm lần gặp vào đây; không cách ly test khi chưa rõ nguyên nhân.
### CI-77. `NSEvent` đưa vào `MainActor.assumeIsolated`: NSEvent không Sendable

- **Dấu hiệu:** `conformance of 'NSEvent' to 'Sendable' is unavailable`
- **Lần gặp:** 1 (30/12, PR 643 `HorizontalWheelProbe` trong `App/TrinhChieu/Design/Components.swift`; lộ ở `check.sh --full` trên Mac Studio, Swift 6.4; Linux không build app).
- **Nguyên nhân:** closure của `NSEvent.addLocalMonitorForEvents` gọi `MainActor.assumeIsolated { … event … }` và trả lại `NSEvent` từ trong đó; closure của `assumeIsolated` phải trả kiểu Sendable.
- **Cách sửa:** lấy các số cần (delta, vị trí, `windowNumber`) ra một struct Sendable trước, trong `assumeIsolated` chỉ trả `Bool`, ngoài đó mới trả `nil` hay `event`.
- **Phòng:** không cho `NSEvent`, `NSView`, `NSWindow` đi qua ranh giới `assumeIsolated` hay `Task`; mã App không kiểm được trên Linux (mục 3).
- **Cùng PR, lỗi kèm:** `cannot access property 'observer' with a non-Sendable type '(any NSObjectProtocol)?' from nonisolated deinit` (`OverlayScrollerProbe`): token `addObserver(forName:…)` gỡ trong `deinit`. Sửa: đăng ký kiểu `addObserver(self, selector:…)` (tự gỡ), token event monitor gỡ ở `viewDidMoveToWindow`/`removeFromSuperview`; không đụng thuộc tính non-Sendable trong `deinit` của view.

### CI-78. `RenderEngineTests` sập SIGBUS (signal 10) trong hàng đợi đọc đĩa của CoreMedia

- **Dấu hiệu:** `RenderEngineTests.*(signal 10|SIGBUS)|EXC_ARM_DA_ALIGN|figSchedIOFRS_Callback`
- **Lần gặp:** 1 (30/12, PR 654 ở bước Test TrinhChieuMedia của `check.sh --full` trên Mac Studio; PR chỉ sửa `App/TrinhChieu/Live/SlideStage.swift`, không đụng gói media). Chạy lại đúng bước đó 2 lượt đều đạt 227 test, tái hiện 0/2.
- **Nguyên nhân:** chưa rõ. Khung sập là `figSchedIOFRS_Callback` trên luồng `com.apple.coremedia.readscheduler.BSD`, `EXC_ARM_DA_ALIGN`. Nghi một `AVAsset`, `AVAssetReader` hay player bị huỷ khi lệnh đọc đĩa của nó còn chờ trong hàng đợi CoreMedia.
- **Cách sửa:** chưa sửa gốc. Chạy lại riêng bước Test TrinhChieuMedia một lần; đạt thì ghi vào PR đúng như vậy (lần sập, khung, kết quả chạy lại) rồi mới merge. Sập lại lần nữa thì tìm test tạo asset hay reader trong `RenderEngineTests` mà kết thúc khi việc đọc chưa xong (thiếu `cancelReading()`, thiếu chờ `status`), rồi giữ asset sống tới khi lệnh đọc trả về.
- **Phòng:** test media huỷ reader hay player phải `cancelReading()` / dừng và chờ xong trước khi thả tham chiếu. Gặp lại thì tăng số lần gặp và ghi vào `docs/so-cach-ly-test.md`.

### CI-79. Hằng `static let` của View dùng trong closure `onGeometryChange`: main actor trong closure Sendable

- **Dấu hiệu:** `main actor-isolated static property '\w+' can not be referenced from a (Sendable closure|nonisolated autoclosure)`
- **Lần gặp:** 1 (30/12, PR 643 `CompactLibrary.swift:796` `narrowWidth`, `SlideStage.swift:192` `compactWidth`, `MonitorBand.swift` `narrowWidth`; lộ ở CI macOS trên GitHub, `check.sh --full` trên Mac Studio Swift 6.4 lại đạt; sửa trong PR 652). Gặp lại 30/12 dạng khác: `LayerBar.swift` `LiveVideoThumb.staleAfter` (PR 645) đọc trong hàm `nonisolated static func shows` (toán tử `<=` dùng autoclosure nonisolated); Mac Studio chỉ cảnh báo, sửa trước khi lên máy phát hành. Gặp lần 3 ngày 31/12: `MainToolbar.swift:38` `narrowBelow` (PR 670), lộ ở job macos của PR 681; sửa trong PR 681.
- **Nguyên nhân:** closure đầu của `.onGeometryChange(for:of:action:)` là `@Sendable`, nên không đọc được `Self.narrowWidth` (hằng của View thuộc main actor). Trình biên dịch của máy CI chặt hơn bản trên Mac Studio.
- **Cách sửa:** khai báo `nonisolated static let narrowWidth: CGFloat = …` (hằng giá trị Sendable).
- **Phòng:** hằng của View dùng trong `onGeometryChange`, `GeometryReader` chạy nền, `Task.detached` hay hàm `nonisolated` thì ghi `nonisolated static let`; cảnh báo kiểu này trên Mac Studio cũng phải sửa; Mac Studio đạt chưa chắc CI macOS đạt (mục 3).

### CI-80. Test "hai lần sửa liền nhau không đè nhau" mất thẻ khi máy bận: một `Task.yield()` không đủ cho `async let`

- **Dấu hiệu:** `MediaTests.swift:2[0-9]{2}.*Giáng Sinh`
- **Lần gặp:** 1 (30/12, `check.sh --full` của PR 664 trên Mac Studio lúc máy đang dựng bản khác; chạy riêng 8 lần đạt; PR không đụng `LibraryStore`).
- **Nguyên nhân:** test dựng lần sửa thứ hai từ `store.media` sau đúng một `await Task.yield()`, coi như lần đầu (`async let`) đã đổi bộ nhớ. `async let` chạy ở bể chung rồi mới nhảy lên main actor; máy bận thì chưa tới, lần sửa hai dựng từ bản cũ không thẻ nên ghi đè. `LibraryStore.addMediaInfo` vẫn đúng: bộ nhớ đổi đồng bộ trước khi chờ ghi đĩa, nên lời gọi trên main đọc `media` sau khi lần đầu đã chạy luôn thấy bản mới.
- **Cách sửa:** lần đầu chạy bằng `Task { @MainActor in … }`, chờ có hạn (tối đa 10 000 lần `Task.yield()`) tới khi `store.media` có thẻ rồi mới dựng lần sửa hai.
- **Phòng:** test "đang chạy dở" không giả định số lần `yield`; chờ tới đúng trạng thái cần (có hạn) rồi mới bước tiếp.

### CI-81. `await` trong vế phải của `||`, `&&`, `??`: autoclosure không nhận concurrency

- **Dấu hiệu:** `'async' call in an autoclosure that does not support concurrency`
- **Lần gặp:** 1 (30/12, nhánh sửa quyền Ghi màn hình, `ZoomSourceController.swift:148` `CGRequestScreenCaptureAccess() || (await ScreenCaptureAccess.confirm(…))`; lộ ở build trên Mac Studio, `--quick` trên Linux đạt vì mã App không build trên Linux).
- **Nguyên nhân:** vế phải của `||`, `&&`, `??` là `@autoclosure` đồng bộ, nên không chứa được `await`, kể cả khi có ngoặc.
- **Cách sửa:** tách ra biến: `var ok = a(); if !ok { ok = await b() }`.
- **Phòng:** không viết `x || await y`, `x && await y`, `x ?? await y`; `grep -rn '|| await\||| (await\|&& await\|?? await' App Packages` trước khi đẩy.

### CI-82. `MTAudioProcessingTapCreate` đổi kiểu tham số ra giữa SDK macOS 15 và SDK mới

- **Dấu hiệu:** `cannot convert value of type 'UnsafeMutablePointer<MTAudioProcessingTap\?>' to expected argument type 'UnsafeMutablePointer<Unmanaged<MTAudioProcessingTap>\?>'`
- **Lần gặp:** 1 (30/12, PR 645 `App/TrinhChieu/Live/AudioLevelTap.swift`, lộ ở job macos của main và PR 677; `check.sh --full` trên Mac Studio và phát hành 0.9.50–0.9.52 đạt vì Xcode mới hơn).
- **Nguyên nhân:** SDK macOS 15.5 (Xcode 16.4 của runner GitHub) khai báo tham số ra `tapOut` là `UnsafeMutablePointer<Unmanaged<MTAudioProcessingTap>?>` (đối tượng trả về đã giữ +1); SDK mới đánh dấu lại để Swift quản lý nên nhận thẳng `MTAudioProcessingTap?`. Cùng họ CI-72, CI-74: Mac Studio và runner GitHub khác bản Xcode.
- **Cách sửa:** `#if compiler(>=6.2)` dùng `var tap: MTAudioProcessingTap?`; nhánh `#else` dùng `var unmanagedTap: Unmanaged<MTAudioProcessingTap>?` rồi `takeRetainedValue()` (không `takeUnretainedValue`, kẻo rò một tap mỗi lần mở tệp).
- **Phòng:** API C của MediaToolbox, CoreMedia, AudioToolbox có tham số ra kiểu đối tượng CF có thể đổi giữa hai SDK; PR đụng chúng phải chờ cả job macos của GitHub lẫn `check.sh --full` local.

### CI-83. Modifier `Animatable` tự viết: conformance chạm vào main actor

- **Dấu hiệu:** `conformance of '\w+' to protocol 'Animatable' crosses into main actor-isolated code`
- **Lần gặp:** 1 (31/12, PR 693 `LayerBar.swift` `SweepEdge`; `check.sh --full` trên Mac Studio báo lỗi build; sửa trong cùng PR).
- **Nguyên nhân:** struct theo `ViewModifier` (hay `View`) được suy ra thuộc main actor, nên `animatableData` cũng thuộc main actor; `Animatable` là giao thức không cô lập nên conformance vượt ranh giới. Linux không có SwiftUI nên `check.sh --quick` không bắt được.
- **Cách sửa:** khai báo `nonisolated var animatableData` (chỉ đọc, ghi thuộc tính lưu kiểu giá trị Sendable).
- **Phòng:** mọi `Animatable` tự viết trong app ghi `nonisolated var animatableData` ngay từ đầu.

### CI-56. `Self.` trong giá trị đầu của thuộc tính lưu ở lớp không `final`: Linux không biên dịch tới, macOS báo lỗi

- **Dấu hiệu:** `covariant 'Self' type cannot be referenced from a stored property initializer`
- **Lần gặp:** 1 (26/12, PR 541, `CameraCaptureSupervisor.swift:36` gói `TrinhChieuMedia`; lộ ở `check.sh --full` trên Mac Studio, `--quick` trên Linux đạt vì gói Media không build trên Linux).
- **Nguyên nhân:** `private var core = X(a: Self.hang)` trong `public class` không `final`: `Self` là kiểu động (lớp con), không dùng được khi khởi tạo thuộc tính lưu.
- **Cách sửa:** ghi tên lớp (`CameraCaptureSupervisor.plugSettleSeconds`) thay `Self.`, hoặc đánh dấu lớp `final`.
- **Phòng:** trong lớp không `final`, giá trị đầu của thuộc tính lưu không dùng `Self.`; mã gói Media và App không kiểm được trên Linux (mục 3).

### CI-84. `TextFieldStyle._body` chuyển closure sang View: closure không Sendable

- **Dấu hiệu:** `sending value of non-Sendable type '\(\) -> some View' risks causing data races`
- **Lần gặp:** 1 (31/12, PR 680 `EditorControls.swift`, `check.sh --full` trên Mac Studio).
- **Nguyên nhân:** `_body(configuration:)` của `TextFieldStyle` không gắn main actor (khác `ButtonStyle.makeBody`), còn `init` của View con thì có; closure bắt `configuration` nên không chuyển sang được.
- **Cách sửa:** đổi kiểu riêng của ô nhập thành `ViewModifier` và một hàm mở rộng của `View` (`.editorField()`).
- **Phòng:** không viết `TextFieldStyle` riêng; kiểu ô nhập mới làm bằng `ViewModifier`.

### CI-85. Đổi kiểu trả về (bộ nhiều giá trị) ở hàm chỉ build trên Mac: nơi nhận còn kiểu cũ

- **Dấu hiệu:** `binary operator '\?\?' cannot be applied to operands of type '\(.*\)\?\?'|value of tuple type '\(.*\)' has no member`
- **Lần gặp:** 1 (02/01/2027, PR 726 `QuickPressedImages.swift`, build trên Mac Studio).
- **Nguyên nhân:** `press()` đổi từ bộ 2 sang bộ 3 giá trị, còn tham số `made` của `finish` viết tay kiểu bộ 2; tệp app nên container Linux không biên dịch tới.
- **Cách sửa:** đặt một `typealias` có nhãn (`QuickPressedImages.Made`) dùng chung cho hàm trả và hàm nhận, đọc theo nhãn thay vì `.0`, `.1`.
- **Phòng:** trước khi đẩy thay đổi kiểu trong mã app, `grep` mọi chỗ viết lại kiểu đó (kiểu bộ viết tay); kiểu bộ dùng ở hai chỗ trở lên thì đặt `typealias`.

### CI-86. Tệp App thiếu `import CoreModel` khi mới dùng kiểu của lõi

- **Dấu hiệu:** `error: cannot find '(UIText|QuickBoard[A-Za-z]*|ShowCommand|LayerKind)' in scope`
- **Lần gặp:** 1 (02/01/2027, PR 727 `Views/Workspaces.swift`, build trên Mac Studio).
- **Nguyên nhân:** tệp App trước đó chỉ dùng kiểu của App (`AppKit`, `SwiftUI`), PR thêm `UIText.s(…)` của CoreModel; Linux không biên dịch App nên chỉ Mac thấy. Cùng họ với CI-26.
- **Cách sửa:** thêm `import CoreModel` ở đầu tệp.
- **Phòng:** trước khi đẩy, với mọi tệp App đã đổi, tệp có `UIText.`, `ShowCommand`, `LayerKind`, `Quick…` của lõi phải có `import CoreModel` (kể cả dạng thụt trong `#if DEBUG`): `for f in $(git diff --name-only origin/main -- App); do grep -q 'UIText\.' $f && ! grep -q 'import CoreModel' $f && echo $f; done`.

### CI-87. Hằng tĩnh `nonisolated` giữ kiểu không Sendable (CIContext)

- **Dấu hiệu:** `error: static property '.*' is not concurrency-safe because non-'Sendable' type '(CIContext|.*)' may have shared mutable state` kèm `'nonisolated' can not be applied to variable with non-'Sendable' type`
- **Lần gặp:** 1 (02/01/2027, job macos của PR 727/728 chạy trên main sau PR 726, `QuickPressedImages.swift`; Mac Studio build đạt).
- **Nguyên nhân:** `nonisolated private static let context = CIContext(...)` để dùng ngoài luồng chính; trình biên dịch mới hơn trên máy CI GitHub (máy phát hành) bắt kiểu không Sendable, Swift trên Mac Studio không bắt. Cùng họ với CI-79.
- **Cách sửa:** kiểu an toàn luồng theo tài liệu Apple (`CIContext`) thì `nonisolated(unsafe) static let` kèm chú thích lý do; kiểu không an toàn thì tạo mới trong hàm hay giữ trong actor.
- **Phòng:** hằng tĩnh dùng ngoài luồng chính phải là kiểu Sendable, hoặc `nonisolated(unsafe)` có chú thích; PR đụng đồng thời phía App chờ cả job macos của GitHub, không chỉ `--full` local.

### CI-88. Biểu thức bộ ba trong closure `map` quá thời hạn suy kiểu

- **Dấu hiệu:** `error: the compiler is unable to type-check this expression in reasonable time`
- **Lần gặp:** 1 (02/01/2027, PR 728, `QuickPressedImages.swift` `samples`: `stride(...).map { (Double(p[i]) / 255, …) }` trả bộ ba có nhãn; Mac Studio build đạt, job macos GitHub lỗi).
- **Nguyên nhân:** closure một biểu thức trả bộ ba gồm ba phép chia `Double(UInt8) / 255`, kết quả phải khớp kiểu bộ có nhãn: trình biên dịch trên máy CI thử quá nhiều cách nạp chồng.
- **Cách sửa:** tách thành vòng `for`, mỗi kênh một `let` có kiểu `Double`, rồi `append((red: …, green: …, blue: …))`.
- **Phòng:** phép số có ép kiểu và literal trong closure một biểu thức (nhất là trả bộ nhiều giá trị) thì tách biến có kiểu rõ ngay từ đầu; Linux không build App nên chỉ job macos thấy.

## 5. Mẫu thêm mục mới

```
### CI-NN. Tên ngắn của lỗi

- **Dấu hiệu:** `biểu thức grep -E khớp dòng log đặc trưng`
- **Lần gặp:** số lần (ngày đầu đến ngày gần nhất; PR).
- **Nguyên nhân:** một hai câu.
- **Cách sửa:** việc cụ thể, có tên tệp hoặc lệnh.
- **Phòng:** điều gì phải làm trước khi đẩy để không gặp lại (thêm vào mục 3 nếu đáng).
```

Số mục tăng dần, không dùng lại số đã xoá. Dấu hiệu phải đủ hẹp để không khớp dòng test đạt (dùng `✘ Test` thay vì chỉ tên test).
