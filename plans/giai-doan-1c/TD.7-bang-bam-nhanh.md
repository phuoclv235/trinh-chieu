# TD.7 Bảng bấm nhanh

**Model:** Opus 5.5 · **Nguồn:** ĐC2 (`docs/doi-chieu-tinh-nang.md` mục 4.1); `plans/giai-doan-1b/T1.17-khung-media-song-song.md` (hàng "Hay dùng", phím `⌃1` đến `⌃9`) · **Phụ thuộc:** T1.17 PR 1 (`QuickMedia`, đã merge), TD.4 PR 1b (`runMacro`), TD.5 PR 1 · **Ước lượng:** PR 1 lõi 1 ngày rưỡi, PR 2 Mac 1 ngày rưỡi · **Chạy:** PR 1 Linux, PR 2 Mac · **Chia PR:** hai PR. Thêm một loại tài liệu mới trong thư viện (`CoreModel/Document/*`, tệp nguy hiểm): chạy nối tiếp.

Những thứ hay cần mà nằm ngoài chương trình: logo Hội Thánh, trang "Xin tắt chuông điện thoại", đếm ngược 5 phút, một bài hát hay hát bất chợt. Một lần bấm hoặc một phím là lên, không phải tìm.

## 1. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Một lưới riêng (cửa sổ hoặc khung mới) như QLab | Nhiều ô, tự do sắp | Màn điều khiển đã chật; thêm một lưới thứ ba cạnh lưới trang và khung Media; trùng phím với hàng "Hay dùng" |
| **B. Mở rộng hàng "Hay dùng" của khung Media thành Bảng bấm nhanh: mỗi ô có thể là media, một trang chiếu, một bài, một Thao tác nhanh; 9 ô đầu giữ phím `⌃1` đến `⌃9`** | Không thêm vùng giao diện; người trực đã quen chỗ và phím; ghim tay đi trước, phần còn trống tự lấp bằng media của chương trình như hiện nay | Một hàng chỉ thấy 9 ô; nhiều hơn phải mở rộng hàng (tối đa 27 ô, ba hàng) |
| C. Chỉ dùng Bảng lệnh `⌘K` | Đã có | Phải gõ; không dùng được cho Stream Deck và remote sau này |

**Chọn B** (đúng đề xuất đã ghi ở T1.17 và CHECKLIST). Bảng này cũng là nguồn nút cho Stream Deck và remote web ở giai đoạn 5.

## 2. Hành vi

1. **Ô ghim** do người dùng đặt, có thứ tự cố định; **ô tự lấp** là media của chương trình hôm nay (hành vi `QuickMedia` hiện có), chỉ chiếm các ô còn trống sau ô ghim. Ô ghim không bao giờ bị ô tự lấp đẩy đi: phím `⌃3` hôm nay và tuần sau là cùng một thứ.
2. **Loại ô:**
   - Media lên một lớp cố định (nền, lớp phủ, hoặc lớp Âm thanh): logo lên Lớp phủ, nhạc nền lên lớp Âm thanh.
   - Một trang của một bộ trình chiếu hoặc bài hát (ví dụ trang "Xin tắt chuông điện thoại"): lên như bấm trang đó.
   - Một bài hoặc bộ trình chiếu: lên trang đầu, lưới trang chuyển sang bài đó để bấm tiếp.
   - Một Thao tác nhanh (TD.4): ví dụ "Đếm ngược 5 phút" là thao tác đặt và chạy đồng hồ của TD.5.
3. **Bấm lần hai vào ô media đang lên Lớp phủ hoặc đang phát nhạc thì tắt nó** (bật tắt); ô trang chiếu và ô bài thì bấm lần hai không làm gì. Ô đang lên có dấu sáng.
4. **Không làm xáo chương trình:** bấm một ô trang chiếu không đổi mục đang chọn của chương trình; phím sang trang kế tiếp theo sau đó đi theo quy tắc sẵn có khi chiếu ngoài chương trình (kiểm hiện trạng ở `ShowController`; nếu chưa có quy tắc thì: `next` trở về mục đang chọn của chương trình, đúng trang đang dở).
5. **Đích không còn** (media, bài, thao tác đã xoá): ô mờ kèm dấu cảnh báo, bấm không làm gì ngoài một cảnh báo nhẹ; không sập, không tự gỡ ô (để người dùng thấy và sửa).
6. **Khoá khi đang nhóm** (TD.2): bấm ô vẫn chạy; ghim, gỡ, sắp lại bị chặn.
7. **Tập dượt, Đóng băng:** như lệnh bấm tay tương ứng.

## 3. PR 1 (Linux): lõi

```swift
// Tài liệu mới: quick-board.json ở gốc thư viện, DocumentKind.quickBoard, schemaVersion 1 (tệp mới, không cần migration)
public struct QuickBoard: Sendable, Hashable, Codable {
    public var schemaVersion: Int
    public var pinned: [QuickItem]                 // tối đa 27; thừa bị bỏ khi đọc, có cảnh báo
}

public struct QuickItem: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var title: String?                      // nil: lấy tên của đích
    public var target: QuickTarget
}

public enum QuickTarget: Sendable, Hashable, Codable {
    case media(MediaID, layer: LayerKind)          // nền, lớp phủ, âm thanh
    case slide(document: UUID, slideID: UUID)
    case document(UUID)                            // bài hát hoặc bộ trình chiếu
    case macro(UUID)
}

public enum QuickBoardResolver {
    public struct Slot: Sendable, Hashable {
        public var index: Int                      // 0 là ⌃1
        public var item: QuickItem
        public var isPinned: Bool
        public var isAvailable: Bool               // đích còn tồn tại
        public var isActive: Bool                  // đang lên (theo ShowState)
    }
    @MainActor public static func slots(board: QuickBoard, plan: ServicePlan?, provider: any ShowContentProvider,
                                        state: ShowState, limit: Int = 9) -> [Slot]
    @MainActor public static func commands(for slot: Slot, state: ShowState, provider: any ShowContentProvider) -> [ShowCommand]
}
```

- `commands(for:)` chỉ trả **lệnh đã có** (`goLive`, `setLayerMedia`, `clearLayer`, lệnh nhạc của T1.18, `runMacro`); không thêm case vào `ShowCommand`. Ô không khả dụng trả mảng rỗng.
- `QuickMedia.items` hiện có trở thành phần "tự lấp" của `slots`; giữ hàm cũ làm vỏ gọi sang để không gãy chỗ đang dùng, đánh dấu sẽ gỡ sau PR 2.
- Danh sách gắn sao hiện lưu ở thiết lập giao diện: lần đầu đọc thư viện chưa có `quick-board.json` thì chuyển các media gắn sao thành ô ghim theo đúng thứ tự (bước chuyển một lần, giữ bản cũ của thiết lập theo quy ước `.bak`), có test.
- Giải mã khoan dung: `QuickTarget` loại lạ bị bỏ từng ô; tệp hỏng, cụt, 0 byte thì bảng rỗng kèm cảnh báo, tệp hỏng được giữ lại dưới tên `.bak` chứ không bị ghi đè im lặng.
- `LibraryStore`: đọc, ghi nguyên tử, theo dõi thay đổi cho `quick-board.json`; có trong gói mang đi.
- Test: thứ tự ô ghim và tự lấp; bỏ trùng giữa ghim và tự lấp; đích mất; bật tắt lớp phủ và nhạc; ô trang chiếu không đổi mục chọn của chương trình; trần 27; khứ hồi; chuyển từ gắn sao; toàn bộ biến thể `CorruptCorpus`; thêm bấm ô ngẫu nhiên vào bộ thử lệnh của TR.1 (qua `commands(for:)`). Độ phủ phần mới không dưới 90.
- `docs/dinh-dang-tep.md` mục "Bảng bấm nhanh"; `docs/thuat-ngu.md`: "Bảng bấm nhanh | `QuickBoard`" (thay tên "Hay dùng" trên giao diện ở PR 2). `.changes/td7-loi-bang-bam-nhanh.md` (`minor`).

## 4. PR 2 (Mac): giao diện (mẫu đã được Phuoc duyệt 2026-12-02, "Đồng ý 5")

**Quyết định của Phuoc khi duyệt mẫu:** tên trên giao diện là "Bảng bấm nhanh" (thay hẳn "Hay dùng", kể cả chip bộ lọc ở bố trí B); ô ghim phân biệt với ô tự lấp chỉ bằng biểu tượng ghim nhỏ cạnh tên; mở rộng bằng nút "Mở rộng · N ô" ở đầu khung (tối đa 27 ô, từ ô 10 có dải phân cách "chưa có phím"). Mẫu: `design/live.html`, ảnh `live-bam-nhanh-*`.

Mẫu cần có trước khi code (bổ sung vào `design/live.html`, Sonnet 5.5): hàng Bảng bấm nhanh với bốn loại ô, ô đang lên, ô mất đích, trạng thái mở rộng ba hàng, trình đơn chuột phải "Ghim vào Bảng bấm nhanh".

- Ghim từ mọi nơi có đích hợp lệ: thẻ media, thẻ trang, bài trong thư viện, Thao tác nhanh. Kéo để sắp lại; chuột phải để đổi tên, đổi lớp đích, gỡ.
- Phím `⌃1` đến `⌃9` cho 9 ô đầu (giữ nguyên phím của T1.17); mọi ô có trong Bảng lệnh `⌘K`.
- Ô media dùng ảnh thu nhỏ sẵn có; ô trang chiếu dùng ảnh xem trước của trang; ô thao tác dùng biểu tượng và tên.
- Ảnh thu nhỏ nạp ở nền; ô chưa có ảnh hiện tên, không chặn bấm.

### Danh sách thử tay trên Mac

1. Ghim logo vào Lớp phủ, bấm `⌃1`: logo lên trên bài hát đang chiếu; bấm lần nữa: logo tắt.
2. Ghim trang "Xin tắt chuông điện thoại": bấm ô thì trang lên; bấm phím sang trang: trở về đúng trang đang dở của chương trình.
3. Ghim Thao tác nhanh "Đếm ngược 5 phút": bấm thì đồng hồ chạy.
4. Ghim một bài hát: bấm thì trang đầu lên và lưới trang chuyển sang bài đó.
5. Xoá media của một ô ghim khỏi thư viện: ô mờ có dấu cảnh báo, bấm không sập.
6. Mở chương trình khác: ô ghim giữ nguyên vị trí và phím, ô tự lấp đổi theo chương trình.
7. Bật Khoá khi đang nhóm: bấm ô vẫn chạy, không kéo sắp lại được.
8. Thư viện cũ đang có media gắn sao: mở bằng bản mới thì chúng thành ô ghim đúng thứ tự.

## 5. Không làm trong task này

Lưới riêng nhiều trang, phím gán tuỳ ý cho từng ô (ĐC13, giai đoạn 5), nút Stream Deck và remote web (giai đoạn 5, sẽ đọc từ `QuickBoard`), màu và biểu tượng tuỳ chọn cho ô, ô gõ nhanh một lời nhắn tự do (thuộc "lời nhắn" của giai đoạn 2).
