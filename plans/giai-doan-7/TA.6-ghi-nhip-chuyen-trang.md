# TA.6 Ghi nhịp chuyển trang (ĐC17, "Nhịp trang")

**Model:** Opus 5.5 · **Nguồn:** ĐC17 ở `docs/doi-chieu-tinh-nang.md` ("Bấm theo một bản nhạc thu sẵn một lần, lần sau Hệ thống tự chuyển đúng nhịp"); N12; Phuoc 2026-12-17 · **Phụ thuộc:** lớp Âm thanh T1.18, tự sang trang TD.4 (đã merge) · **Ước lượng:** PR 1 Linux 1,5 ngày; PR 2 Linux 1 ngày; mẫu M5; PR 3 Mac 2 ngày.

## 1. Mục tiêu

Bài hát đặc biệt có nhạc thu sẵn (bài tôn vinh phát từ tệp, video nhạc nền, bài của ban thiếu nhi): người soạn phát nhạc và bấm sang trang đúng lúc **một lần**; Hệ thống ghi lại. Trong buổi nhóm, phát bản nhạc đó thì trang tự chuyển đúng nhịp, không cần bấm.

Nguyên tắc:

1. **Chạy theo đồng hồ của bản nhạc**, không theo đồng hồ treo tường: tạm dừng, tua, phát lại đều đúng.
2. **Người trực luôn thắng:** bấm tay sang trang khác thì tự chuyển tạm dừng, có chỉ báo, bấm một nút để theo lại.
3. **Bài bị sửa sau khi ghi không gây chuyện:** mốc trỏ tới trang đã xoá bị bỏ qua và báo "Nhịp trang cần ghi lại".
4. Không đổi tệp bộ trình chiếu (tệp nguy hiểm). Nhịp là tệp riêng.

## 2. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Trạng thái lớp Âm thanh có mốc tính vị trí | `AudioLayerState` (`mediaID`, `playbackID`, `startedAt`, `offset`, `isPaused`, `loop`) trong `ShowState.swift` |
| Vị trí video ghim trên lớp, tạm dừng, tua | T1.22, T1.24 (`layerPause`, `layerSeek`; trạng thái lớp trong `ShowState`) |
| Tự sang trang theo giờ, tạm dừng bởi người trực, khôi phục sau crash | `ShowState.autoAdvance` (`AutoAdvanceState`), `setAutoAdvancePaused`, `cancelAutoAdvance` trong `ShowController` |
| Thứ tự trang theo thứ tự hát | `SlideSequence` |
| Nhạc của mục chương trình tự phát | `PlanItemAudio` (`autoPlay`) |

## 3. PR 1 (Linux): mô hình, bộ ghi, bộ phát thuần, lưu tệp

### 3.1 Mô hình (tệp mới `CoreModel/Show/PageTiming.swift`)

```swift
/// Nhịp trang của một bộ trình chiếu theo một bản nhạc. Tệp `timings/<id>.json` trong thư viện.
public struct PageTimingTrack: Sendable, Hashable, Codable, Identifiable {
    public struct Cue: Sendable, Hashable, Codable {
        public var at: Double            // giây từ đầu bản nhạc
        public var slideID: UUID
        public var occurrence: Int       // lần thứ mấy trang này xuất hiện trong thứ tự hát (0, 1, …): điệp khúc lặp
    }
    public var schemaVersion: Int
    public var id: UUID
    public var presentationID: UUID
    public var arrangementID: UUID?
    public var mediaID: MediaID
    public var mediaDuration: Double?
    public var cues: [Cue]               // tăng dần theo `at`
    public var recordedAt: Date
    public var name: String?
}
```

Giải mã khoan dung: mốc `at` âm hoặc không phải số bị bỏ; mốc không tăng dần được sắp lại ổn định; trên 2 000 mốc thì cắt.

### 3.2 Bộ ghi

```swift
public struct PageTimingRecorder: Sendable {
    public var tapLatency = 0.15         // người bấm thường trễ; trừ đi khi lưu
    public var minimumGap = 0.3          // hai lần bấm gần hơn mức này: lần sau thay lần trước
    public init(presentationID: UUID, arrangementID: UUID?, mediaID: MediaID)
    /// Ghi lúc một trang lên màn trong khi bản nhạc ở `position`. Vị trí lùi (người soạn tua lại): xoá mọi mốc từ vị trí đó.
    public mutating func slideWentLive(_ slideID: UUID, occurrence: Int, position: Double)
    public mutating func undoLast()
    public var cues: [PageTimingTrack.Cue] { get }
    public func finish(mediaDuration: Double?, now: Date, name: String?) -> PageTimingTrack?   // nil khi chưa có mốc nào
}
```

### 3.3 Bộ phát

```swift
public struct PageTimingPlayer: Sendable, Hashable, Codable {
    public enum Status: String, Sendable, Codable { case following, pausedByUser, finished, stale }
    public struct Step: Sendable, Hashable { public var slideID: UUID; public var occurrence: Int }

    public var lead = 0.25               // chữ lên trước tiếng hát chừng này
    public private(set) var status: Status
    public private(set) var staleCues: Int               // mốc trỏ tới trang không còn

    /// `validSlides`: các trang (và số lần xuất hiện) hiện có trong thứ tự hát.
    public init(track: PageTimingTrack, validSlides: [Step])
    /// Gọi mỗi nhịp với vị trí hiện tại của bản nhạc. Trả trang cần lên màn, nil khi không đổi.
    /// Đi tới bình thường: trả mốc mới nhất có `at - lead <= position`. Vị trí nhảy (tua, lặp lại từ đầu): trả mốc
    /// phủ vị trí mới, kể cả lùi. Không bao giờ trả cùng một mốc hai lần liên tiếp.
    public mutating func update(position: Double, isPlaying: Bool) -> Step?
    /// Người trực tự đưa trang lên. Trùng trang bộ phát vừa trả: bỏ qua. Khác: sang `pausedByUser`.
    public mutating func noteManual(_ step: Step)
    /// Theo lại: lần `update` kế trả mốc phủ vị trí hiện tại.
    public mutating func resume()
}

extension AudioLayerState {
    /// Vị trí (giây từ đầu bản) tại `now`; đang tạm dừng thì là `offset`. Chưa có hàm tương đương thì thêm; có rồi thì dùng lại.
    public func position(at now: Date) -> Double
}
```

- Hơn một nửa số mốc trỏ tới trang không còn: `status = .stale`, không tự chuyển gì.
- Hết mốc cuối: `finished`; bản nhạc lặp (`loop`) thì vị trí quay về đầu được coi là nhảy, theo lại từ mốc đầu.
- `isPlaying == false`: không trả gì, không đổi trạng thái.

### 3.4 Lưu trong thư viện

- `LibraryLayout`: thêm thư mục `timings` (tệp `LibraryFiles.swift` là tệp nguy hiểm của module: chỉ thêm hằng số và hàm đường dẫn).
- `LibraryDocumentKind`: thêm loại `pageTiming` nếu cách làm hiện tại cho phép thêm loại mà không đổi tệp cũ (thread code xem `LibraryModels.swift`, `LibraryLoader`, `DocumentKey`); nhờ đó được ghi nguyên tử, theo dõi thay đổi, thùng rác, giữ tệp xung đột như tài liệu khác. `LibraryStore` thêm `pageTimings: [UUID: PageTimingTrack]`, `save(_ track:)`, `pageTimings(for presentationID:)`.
- Không đưa vào chỉ mục tìm kiếm.
- Gói mang đi: `exportBundle` kèm nhịp của các bộ trong gói và bản nhạc của nhịp; `importBundle` nhận. Gói cũ không có thư mục này vẫn nhập như trước; bản app cũ mở gói mới bỏ qua thư mục lạ (kiểm bằng test đọc gói có mục thừa).
- `docs/dinh-dang-tep.md`: mục mới "Nhịp trang (`timings/*.json`)". Đây là **thêm loại tệp mới**, không đổi tệp đã có nên không cần migration; `schemaVersion` bắt đầu ở phiên bản hiện hành.
- Dọn media (TS.3): `mediaID` của nhịp tính là đang dùng; xoá bộ trình chiếu thì nhịp của nó vào thùng rác cùng.

## 4. PR 2 (Linux): nối vào `ShowController`

Đụng `ShowState.swift`, `ShowCommand.swift` (tệp nguy hiểm). Thay đổi **cộng thêm**, trường mới tuỳ chọn; coordinator xem trước khi merge.

- `ShowState.pageTiming: PageTimingRun?` với `PageTimingRun { trackID, playbackID, player: PageTimingPlayer }`; vào ảnh chụp `ShowSnapshot` để khôi phục sau crash (khôi phục ở trạng thái `pausedByUser`, như tự sang trang).
- Lệnh mới: `ShowCommand.setPageTiming(trackID: UUID?)` (bật cho bộ đang lên màn, `nil` là tắt), `resumePageTiming`. Bấm tay khi đang theo gọi `noteManual`.
- Tự bật: khi bản nhạc của một nhịp bắt đầu phát ở lớp Âm thanh (hoặc video ghim của nhịp) **và** bộ trình chiếu của nhịp đang lên màn, và cài đặt `ShowSettings.followPageTiming` bật (mặc định bật). Bài chưa lên màn thì không tự đưa lên.
- Nhịp chạy trong vòng `tick` sẵn có của bộ điều khiển (chỗ đang xét `autoAdvance`), dùng `state.audio?.position(at:)` hoặc vị trí video ghim. Trang lên bằng đúng đường `goLive` (có `fromSlide: true` trong Nhật ký buổi nhóm), hành động theo trang vẫn chạy.
- Tắt tự động khi: bản nhạc dừng hoặc đổi (`playbackID` khác), bộ khác lên màn, Xoá tất cả. Đóng băng: không đổi trang, bỏ Đóng băng thì theo lại theo vị trí hiện tại.
- Trang có `autoAdvance` riêng trong khi nhịp đang theo: nhịp thắng, hẹn giờ của trang bị bỏ qua (ghi vào chú thích mã và tài liệu).
- `ControlAction`: thêm hành động "Theo lại nhịp trang" (chưa gán phím), để remote web và phím gán dùng được.

## 5. Độ bền

- Tệp nhịp hỏng: bỏ qua tệp đó, báo trong `loadProblems` như tài liệu khác; bài vẫn chiếu tay được.
- Bản nhạc của nhịp không còn: nhịp hiện "Thiếu bản nhạc", không tự bật.
- Không có lời gọi nào chặn luồng chính; bộ phát là phép tính thuần mỗi nhịp, dưới 10 micro giây.
- Đồng hồ máy nhảy: không ảnh hưởng vì vị trí tính từ `AudioLayerState` (đã có chống nhảy đồng hồ; nếu chưa, kẹp vị trí trong `0...mediaDuration`).

## 6. Test bắt buộc

PR 1:

1. Bộ ghi: bấm 5 trang ở 0, 12, 25, 40, 58 giây: mốc trừ `tapLatency`, mốc đầu không âm.
2. Hai lần bấm cách 0,1 giây: giữ lần sau. Tua lại 20 giây rồi bấm: mốc sau 20 giây bị thay.
3. Bộ phát đi tới mỗi 0,1 giây: mỗi mốc trả đúng một lần, đúng lúc `at - lead`.
4. Tua tới, tua lùi, lặp từ đầu: trả mốc phủ vị trí mới.
5. Bấm tay trang khác: `pausedByUser`, không trả gì cho tới `resume`; bấm tay đúng trang bộ phát vừa trả: vẫn `following`.
6. Điệp khúc lặp ba lần: `occurrence` phân biệt đúng.
7. Xoá hai trên năm trang: bỏ qua hai mốc, `staleCues == 2`; xoá ba: `.stale`.
8. Tệp nhịp hỏng (`CorruptCorpus`), mốc âm, 10 000 mốc, thiếu trường: không sập.
9. Lưu, nạp lại, thùng rác, khôi phục; gói mang đi có nhịp nhập vào thư viện trống.
10. Hiệu năng (chỉ cảnh báo): 2 000 mốc, 10 000 lần `update` dưới 20 ms.

PR 2 (trong `CoreModelTests`, dùng đồng hồ giả sẵn có của test `ShowController`):

11. Phát nhạc khi bài đang lên màn: trang tự chuyển đúng mốc; Nhật ký buổi nhóm có `fromSlide`.
12. Tạm dừng nhạc 30 giây: không đổi trang; phát tiếp: tiếp tục đúng.
13. Bấm tay rồi `resumePageTiming`: về đúng trang theo vị trí.
14. Dừng nhạc, đổi bài, Xoá tất cả: `state.pageTiming == nil`.
15. Ảnh chụp và khôi phục: khôi phục ở `pausedByUser`.
16. Test ngẫu nhiên có hạt giống của `ShowController` (fuzz sẵn có) thêm hai lệnh mới: không sập, bất biến cũ giữ.

## 7. PR 3 (Mac), gọn

Sau mẫu M5:

- Trình soạn bài hát: mục "Nhịp trang": chọn bản nhạc, nút "Ghi nhịp" (phát nhạc ở lớp Âm thanh trong chế độ tập dượt, bấm phím sang trang như thường), dải thời gian hiện các mốc, kéo mốc để chỉnh, nghe lại, "Ghi lại", "Xoá nhịp".
- Màn Trực tiếp: khi nhịp đang theo, chỉ báo "Tự chuyển theo nhịp" trên khung Trang chiếu; khi tạm dừng bởi bấm tay: nút "Theo lại nhịp". Bài có nhịp có biểu tượng nhỏ trong chương trình.
- Cài đặt › Trực tiếp: công tắc "Tự chuyển trang theo nhịp đã ghi".

### Danh sách thử tay

1. Ghi nhịp một bài 8 trang theo tệp nhạc 3 phút; nghe lại: trang chuyển đúng chỗ đã bấm.
2. Kéo một mốc sớm 1 giây: phát lại thấy sớm hơn.
3. Trong buổi thử: đưa bài lên, phát nhạc của mục: trang tự chuyển trên LED và ô xem trước.
4. Tạm dừng nhạc, phát tiếp, tua tới giữa bài: trang theo đúng.
5. Bấm tay về trang 1 giữa chừng: chỉ báo đổi thành tạm dừng; bấm "Theo lại nhịp": nhảy về đúng trang.
6. Sửa bài, xoá một trang đã có mốc: lần phát sau bỏ qua mốc đó, có nhắc ghi lại.
7. Buộc thoát app khi đang theo nhịp, mở lại: bài còn trên màn, nhịp ở trạng thái tạm dừng.
8. Xuất gói mang đi, nhập ở thư viện khác: nhịp còn.

## 8. Tiêu chí xong

PR 1, PR 2: `scripts/check.sh --quick` xanh, test đạt, `docs/dinh-dang-tep.md`, `docs/thuat-ngu.md` ("Nhịp trang"), bản đồ mã, `.changes/`. PR 3: tám bước thử tay.

## 9. Không làm

Nhịp theo từng dòng (karaoke tô chữ); nhịp theo mã thời gian ngoài (LTC, MIDI); tự dò nhịp từ tiếng nhạc.
