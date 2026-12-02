# TR.2 Sổ trạng thái buổi nhóm và khôi phục sau crash

**Model:** Opus 5.5 · **Nguồn:** `plans/do-ben/README.md` mục 2 (phần A, chung cho cả phương án A + C và B) · **Phụ thuộc:** TR.1 (bộ thử lệnh dùng lại để kiểm khứ hồi) · **Ước lượng:** PR 1 lõi 2 ngày, PR 2 Mac 1 đến 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 2) · **Chia PR:** hai PR. Không thêm thư viện.

Hệ thống crash, bị buộc thoát hoặc máy mất điện giữa buổi nhóm: mở lại là về đúng chương trình, đúng mục, đúng trang, các lớp, nhạc đang phát, không phải tìm lại bằng tay.

## 1. Quyết định thiết kế

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Lưu cái gì | Một **ảnh chụp trạng thái** (`ShowSnapshot`) viết đè mỗi lần đổi, không lưu chuỗi lệnh để phát lại | Phát lại lệnh phụ thuộc thư viện tại thời điểm đó và chậm dần theo buổi; ảnh chụp thì mở là có, dung lượng vài KB. Phương án phát lại lệnh: ưu là có lịch sử, khuyết là dễ lệch khi thư viện đổi; lịch sử đã có ở Nhật ký buổi nhóm |
| Kiểu dữ liệu | Kiểu riêng `ShowSnapshot: Codable` có số phiên bản, ánh xạ tường minh từ và sang `ShowState`. **Không** cho `ShowState` tự `Codable` | `ShowState` là tệp nguy hiểm và có trường không nên sống qua lần khởi động; kiểu riêng buộc người thêm trường phải quyết có khôi phục hay không |
| Trường nào khôi phục | Chương trình đang chạy, mục đang chọn, vị trí đang chiếu, các lớp (nền, trang, lớp phủ, media ghim, nguồn vào ghim), Cảnh đầu ra từng đầu ra, cài đặt phụ đề (nơi hiện, ngôn ngữ, kiểu), Khoá khi đang nhóm, tắt tiếng media, lớp Âm thanh và hàng chờ | Đây là thứ hội chúng và người trực đang thấy |
| Trường nào **không** khôi phục | Đóng băng (về tắt), Tập dượt (về tắt), chữ phụ đề đang hiện (về trống), phiên dịch đang chạy (về tắt, người trực bật lại) | Đóng băng còn lại sau khi mở lại sẽ làm người trực tưởng máy treo; phiên dịch tốn tiền và cần micro, không tự bật |
| Nhạc đang phát | Khôi phục đúng bản, đúng vị trí tính tới lúc crash, ở trạng thái **tạm dừng** kèm lời mời "Phát tiếp" | Tiếng tự bật lại giữa lời cầu nguyện tệ hơn im lặng |
| Video nền | Phát lại từ đầu vòng lặp | Vị trí chính xác không quan trọng với nền |
| Khi nào khôi phục | Chỉ khi lần trước **thoát không sạch** và ảnh chụp mới hơn 12 giờ. Thoát bình thường thì mở ra màn trống như hiện nay | Buổi nhóm tuần trước không tự hiện lại |
| Nội dung đã bị xoá khỏi thư viện | Lớp nào trỏ tới thứ không còn thì lớp đó trống, phần còn lại vẫn khôi phục; ghi một cảnh báo | Cô lập lỗi (quy tắc 0) |
| Chế độ an toàn | Sau 2 lần thoát không sạch trong 60 giây: mở mà **không** khôi phục lớp nào, không tự bắt hình, phụ đề tắt; màn điều khiển hiện "Hệ thống mở ở chế độ an toàn" kèm nút "Khôi phục buổi nhóm" để người trực tự quyết | Tránh vòng lặp crash do chính thứ đang chiếu gây ra |

## 2. PR 1 (Linux): lõi

### 2.1 `ShowSnapshot` (tệp mới `CoreModel/Show/ShowSnapshot.swift`, không sửa tệp nguy hiểm)

```swift
public struct ShowSnapshot: Sendable, Equatable, Codable {
    public static let currentVersion = 1
    public var version: Int
    public var savedAt: Date
    public var appBuild: String
    // các trường khôi phục được, theo bảng ở mục 1

    public init(state: ShowState, savedAt: Date, appBuild: String)
    /// Trạng thái để mở lại: áp các quy tắc "không khôi phục", đối chiếu thư viện, bỏ lớp trỏ tới thứ không còn.
    public func restoredState(provider: any ShowContentProvider, now: Date) -> (state: ShowState, dropped: [DroppedItem])
}
```

- Ánh xạ `init(state:)` dùng **`switch` vét cạn hoặc khởi tạo từng trường có tên** sao cho thêm trường vào `ShowState` mà quên quyết định thì test `ShowSnapshotCoverageTests` đỏ: test dùng `Mirror` liệt kê tên trường của `ShowState` và so với hai danh sách cố định "khôi phục" và "cố ý không khôi phục".
- Giải mã khoan dung: trường lạ bỏ qua, trường thiếu lấy mặc định, `version` lớn hơn bản hiện tại thì trả `nil` (không đoán). Byte hỏng, tệp cụt, 0 byte: trả `nil`, không ném, không sập.
- `restoredState`: vị trí đang chiếu được dựng lại qua đúng đường `goLive` của `ShowController` (không chép thẳng `slideID`), để trang đã bị sửa hoặc xoá được xử lý như khi bấm tay.

### 2.2 `ShowJournal` (target `LibraryStore` hoặc `CoreModel`, tuỳ nơi đã có ghi tệp nguyên tử)

```swift
public actor ShowJournal {
    public init(directory: URL, clock: ..., appBuild: String)
    public nonisolated func record(_ state: ShowState)     // gọi từ @MainActor, trả về ngay
    public func flush() async
    public func loadForRecovery(now: Date) -> RecoveryDecision
    public func markCleanExit()
    public func markLaunched(now: Date)
}

public enum RecoveryDecision: Sendable, Equatable {
    case none                         // thoát sạch, hoặc không có ảnh chụp, hoặc quá 12 giờ
    case restore(ShowSnapshot)
    case safeMode(ShowSnapshot?)      // 2 lần thoát không sạch trong 60 giây
}
```

- `record` không chạm đĩa trên luồng gọi: đẩy ảnh chụp mới nhất vào một ô (ghi đè ô cũ), actor gộp 100 ms rồi ghi. Trạng thái không đổi so với lần ghi trước thì không ghi.
- Ghi nguyên tử: ghi tệp tạm cùng thư mục, `fsync`, đổi tên đè `show.json`; giữ bản trước ở `show.prev.json`. Đọc: `show.json` hỏng thì thử `show.prev.json`.
- Dấu thoát: tệp `session.json` ghi `launchedAt`, `cleanExit`, và danh sách tối đa 5 mốc thoát không sạch gần nhất. `markLaunched` đặt `cleanExit = false`; `markCleanExit` đặt `true`.
- Ghi lỗi (đĩa đầy, mất quyền): nuốt lỗi, báo một lần qua một `AsyncStream` cảnh báo để tầng App đưa vào `WarningCenter`; không bao giờ làm chậm hay chặn `ShowController`.
- `ShowController`: thêm tham số khởi tạo tuỳ chọn `journal: (any ShowJournaling)? = nil`, gọi `record(state)` sau mỗi lệnh `applied` và sau `tick` có đổi trạng thái. Đây là thay đổi cộng thêm ở `ShowController.swift`, không sửa `ShowCommand.swift` hay `ShowState.swift`.

### 2.3 Test

- Khứ hồi: với 20 hạt giống của bộ thử lệnh TR.1, sau mỗi 100 lệnh: `ShowSnapshot(state)` mã hoá, giải mã, `restoredState` rồi so với trạng thái gốc đã áp quy tắc "không khôi phục". Thêm bất biến này vào `ShowFuzzTests`.
- Tệp hỏng (cắt cụt ở mọi vị trí byte của một ảnh chụp mẫu, đảo byte ngẫu nhiên có hạt giống, 0 byte, JSON đúng nhưng sai kiểu): luôn `nil` hoặc ảnh chụp hợp lệ, không sập. `show.json` hỏng thì lấy `show.prev.json`.
- Nội dung bị xoá: xoá bài đang chiếu, xoá media đang ghim, xoá chương trình: lớp tương ứng trống, phần còn lại đúng, `dropped` liệt kê đủ.
- `RecoveryDecision`: thoát sạch; thoát không sạch 5 phút trước; 13 giờ trước; hai lần trong 60 giây; đồng hồ lùi.
- Hiệu năng (chạy riêng): `record` trả về dưới 50 micro giây ở p99 với trạng thái có hàng chờ 50 bản; 1.000 lần `record` liên tiếp chỉ ra không quá 3 lần ghi đĩa mỗi giây.
- Giả lập đĩa lỗi (thư mục chỉ đọc): `ShowController.send` vẫn `applied`, có đúng một cảnh báo.
- Sạch dưới Thread Sanitizer.

### 2.4 Tiêu chí nghiệm thu PR 1

1. Các test trên xanh; `scripts/check.sh --quick` tăng không quá 15 giây.
2. Thêm một trường giả vào `ShowState` trên máy: `ShowSnapshotCoverageTests` đỏ với thông báo nêu tên trường.
3. `docs/dinh-dang-tep.md` thêm mục "Sổ trạng thái buổi nhóm" (hai tệp, số phiên bản, trường); `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ thêm dòng): "Sổ trạng thái | `ShowJournal`", "Chế độ an toàn | `RecoveryDecision.safeMode`".
4. `plans/CHECKLIST.md`, `.changes/tr2-so-trang-thai.md` (`minor`).

## 3. PR 2 (Mac): ghép vào ứng dụng

- Khởi động: `loadForRecovery` chạy **trước** khi mở cửa sổ đầu ra; có `restore` thì `ShowController` được tạo với trạng thái khôi phục và xuất cảnh ngay lần dựng đầu, không qua màn trống. Thư mục: `Application Support/TrinhChieu/Journal/`.
- Thoát bình thường (`applicationWillTerminate`, `⌘Q`): `flush` rồi `markCleanExit`.
- Màn điều khiển sau khi khôi phục: một dải báo "Hệ thống đã khôi phục buổi nhóm sau khi thoát đột ngột lúc 10:42" kèm nút "Phát tiếp nhạc" (nếu có) và "Bỏ, bắt đầu trống". Dải báo dùng thành phần cảnh báo sẵn có ở `docs/ui-rules.md`; không thêm màn mới. Chế độ an toàn dùng cùng dải báo với lời ở mục 1.
- Đo trên MacBook, rồi Mac mini M4 ở đợt hội trường: từ lúc tiến trình bắt đầu tới lúc hình đúng trang lên màn LED **dưới 3 giây**; ghi số vào mô tả PR. Nếu vượt: liệt kê việc nào đang chặn khởi động (nạp thư viện, chỉ mục) và dời nó ra sau lần dựng đầu.
- Tự mở lại sau crash thuộc TR.3 (Màn chắn); ở task này người trực mở lại bằng tay.

### Danh sách thử tay trên Mac

1. Chiếu trang 3 của một bài hát, ghim một video nền, phát một bản nhạc. Buộc thoát bằng `kill -9`. Mở lại: đúng bài, trang 3, nền đang ghim; nhạc ở trạng thái tạm dừng đúng vị trí, có nút "Phát tiếp".
2. Lặp lại bước 1 với Khoá khi đang nhóm đang bật và Cảnh đầu ra khác mặc định: cả hai được giữ.
3. Bật Đóng băng rồi buộc thoát, mở lại: Đóng băng tắt.
4. Thoát bằng `⌘Q` khi đang chiếu, mở lại: màn trống, không có dải báo.
5. Buộc thoát, xoá bài đang chiếu khỏi thư mục thư viện bằng Finder, mở lại: lớp chữ trống, nền còn, có cảnh báo.
6. Buộc thoát hai lần trong một phút: lần mở thứ ba vào chế độ an toàn; bấm "Khôi phục buổi nhóm" thì trở lại đúng trang.
7. Ghi đè `show.json` bằng một tệp rỗng rồi mở: Hệ thống mở bình thường, không sập.
8. Bấm sang trang liên tục 30 giây khi video nền đang phát: khung rớt không xấu hơn trước task này (so với số đo T1.12).

## 4. Không làm trong task này

Màn chắn và tự mở lại (TR.3), khôi phục phiên dịch đang chạy, đồng bộ trạng thái sang máy khác (giai đoạn 2b dùng lại `ShowSnapshot`).
