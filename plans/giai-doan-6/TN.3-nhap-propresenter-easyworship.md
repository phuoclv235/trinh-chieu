# TN.3 Nhập ProPresenter và EasyWorship (làm gọn, nhãn "Thử nghiệm")

**Model:** Opus 5.5 · **Nguồn:** giai đoạn 6 của kế hoạch gốc; N14 ở `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` ("Thấp, trừ khi Hội Thánh có kho bài cũ… Cần tệp mẫu thật"); Phuoc 2026-12-17 · **Phụ thuộc:** TN.2 (thứ tự đăng ký bộ nhập) · **Ước lượng:** PR 1 Linux 1,5 ngày; PR 2 Linux 2,5 ngày; PR 3 Mac nửa ngày · **Trạng thái:** PR 1 code ngay; **PR 2 hoãn nếu Phuoc trả lời không có kho bài cũ** (README giai đoạn 7 mục 6 câu 1).

## 1. Đánh giá thẳng

- **Giá trị thấp** với Hội Thánh chưa từng dùng hai phần mềm này. Chỉ đáng làm trọn khi có kho bài cũ cần chuyển.
- **Rủi ro cao:** cả hai không có tài liệu định dạng chính thức. ProPresenter 7 lưu protobuf; EasyWorship lưu SQLite với lược đồ đổi theo bản. Mọi mô tả dưới đây là theo hiểu biết chung của cộng đồng mã mở, **chưa kiểm với tệp thật trong repo này**. Vì vậy kết quả nhập mang nhãn "Thử nghiệm" trong hộp Nhập tới khi kiểm với ít nhất 5 tệp thật mỗi loại.
- **Chỉ lấy lời.** Kết quả là bài hát sửa được (nhóm, trang, chữ) theo mẫu trình bày mặc định. Không giữ bố cục, phông, nền, media, hiệu ứng, hành động.
- Không chép mã của dự án khác (OpenLP là GPL); chỉ dùng hiểu biết về định dạng.

## 2. Quyết định về ProPresenter 7

`swift-protobuf` đã có trong danh sách thư viện duyệt (`docs/kien-truc.md` mục 6), nhưng tôi đề nghị **không dùng**:

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. `swift-protobuf` + lược đồ `.proto` dò ngược của cộng đồng | Đọc đúng cấu trúc: nhóm, thứ tự, tên | Thêm một phụ thuộc và hàng chục nghìn dòng mã sinh; lược đồ không chính thức, mỗi bản ProPresenter đổi là phải sinh lại |
| **B. Bộ đọc dây protobuf tự viết + quét tìm khối RTF** | Không phụ thuộc; khoảng 150 dòng; chịu được lược đồ đổi vì không dựa số trường cụ thể | Tên nhóm và ranh giới trang là suy đoán; có thể lẫn chữ không phải lời (ghi chú) |

**Chọn B.** Nếu sau này cần giữ cấu trúc đầy đủ thì mới xét A, có tệp thật để đối chiếu.

## 3. PR 1 (Linux): bóc chữ RTF và ProPresenter 6

### 3.1 Bóc chữ RTF (dùng chung)

Tệp mới `Importers/RTFPlainText.swift`:

```swift
public enum RTFPlainText {
    public struct Limits: Sendable { public var maxBytes = 2_000_000; public var maxDepth = 64; public var maxOutputCharacters = 200_000 }
    /// Chữ thuần của một tài liệu RTF. Không ném: RTF hỏng trả phần đọc được. Không phải RTF (thiếu "{\rtf") trả nil.
    public static func text(from data: Data, limits: Limits = .init()) -> String?
}
```

Phải xử lý:

- `\par`, `\line`, `\sect` thành xuống dòng; `\tab` thành dấu cách.
- `\uN?` (Unicode thập phân có dấu, số âm cộng 65536; theo sau là ký tự thay thế bị bỏ theo `\ucN`, mặc định 1); cặp thay thế UTF-16.
- `\'hh` theo bảng mã đang hiệu lực: `\ansicpgN` (hỗ trợ 1252, 1258, 65001; lạ thì 1252). Dùng `Windows1258` sẵn có ở `VietText`.
- Bỏ nhóm đích: `\fonttbl`, `\colortbl`, `\stylesheet`, `\info`, `\pict`, `\object`, và mọi nhóm mở đầu bằng `\*`.
- Ký tự thoát `\\`, `\{`, `\}`; `\~` thành dấu cách không ngắt, `\-` bỏ, `\_` thành gạch nối.
- Độ sâu ngoặc vượt `maxDepth`, đầu vào vượt `maxBytes`: dừng, trả phần đã đọc.
- Kết quả chuẩn hoá NFC, cắt khoảng trắng cuối dòng, gộp quá hai dòng trống liên tiếp.

### 3.2 ProPresenter 6 (`.pro6`, XML)

Tệp mới `Importers/ProPresenter/ProPresenter6Importer.swift`. Dùng `XMLTreeBuilder` sẵn có (`XMLTree.swift`).

- `canImport`: XML có phần tử gốc `RVPresentationDocument`.
- Tên bài: thuộc tính `CCLISongTitle` của gốc, trống thì tên tệp. `CCLIAuthor`/`CCLIArtistCredits` vào tác giả, `CCLISongNumber` vào `ccli`, `CCLICopyrightYear` + `CCLIPublisher` vào `copyright`.
- Mỗi `RVSlideGrouping` là một nhóm: thuộc tính `name` qua `LyricsText.knownLabel` (không nhận thì nhãn tuỳ ý với tên đó; tên rỗng thì "Câu n").
- Mỗi `RVDisplaySlide` có `enabled` khác `false` là một trang. Chữ: trong mọi `RVTextElement`, lấy `NSString` có `rvXMLIvarName="RTFData"` (base64 của RTF) rồi `RTFPlainText`; không có thì `PlainText` (base64 UTF-8). Nhiều khối chữ trong một trang nối bằng xuống dòng, theo thứ tự trong tệp.
- Trang không có chữ (trang ảnh, trang trống): bỏ, đếm vào một cảnh báo "Đã bỏ N trang không có chữ".
- Thứ tự hát (`arrangements`): nếu đọc được danh sách mã nhóm thì dựng `Arrangement`; không thì bỏ qua, không cảnh báo.

Đăng ký vào `ImportRegistry.standard` sau `OpenLyricsImporter` (cùng là XML, dấu hiệu gốc khác nhau).

## 4. PR 2 (Linux): ProPresenter 7 và EasyWorship

### 4.1 Bộ đọc dây protobuf

Tệp mới `Importers/ProPresenter/ProtobufWire.swift`:

```swift
public enum ProtobufWire {
    public enum Value: Sendable { case varint(UInt64); case fixed64(UInt64); case fixed32(UInt32); case bytes(Data) }
    public struct Field: Sendable { public var number: Int; public var value: Value }
    /// Các trường của một thông điệp. Dữ liệu không hợp lệ (thẻ 0, kiểu dây 3, 4, 6, 7, độ dài vượt bộ đệm, varint quá
    /// 10 byte) trả nil: bên gọi coi khối đó là chuỗi thô.
    public static func fields(in data: Data, maxFields: Int = 100_000) -> [Field]?
}
```

### 4.2 ProPresenter 7 (`.pro`, nhị phân)

`Importers/ProPresenter/ProPresenter7Importer.swift`:

- `canImport`: không phải văn bản (`PastedText.looksBinary`), đuôi `.pro`, `ProtobufWire.fields` đọc được lớp ngoài, và trong 4 MB đầu có chuỗi byte `{\rtf`.
- Duyệt cây theo chiều sâu (giới hạn độ sâu 24, tổng 500 000 nút): mỗi trường `bytes` thử đọc như thông điệp con; nếu không được hoặc nếu bắt đầu bằng `{\rtf` thì coi là lá.
- Mỗi lá RTF là **một khối chữ**, theo thứ tự gặp. Các khối RTF cùng nằm dưới một thông điệp tổ tiên gần nhất chứa đúng một lần "cue" (suy ra: tổ tiên ở độ sâu cố định mà số con RTF dao động 1 đến vài) thuộc cùng một trang. Vì không dựa số trường, quy tắc thực dụng: **nhóm các khối RTF theo tổ tiên ở độ sâu d**, với d là độ sâu nông nhất mà số nhóm không nhỏ hơn 60% số khối RTF. Ghi rõ trong mã đây là suy đoán; có tệp thật thì chỉnh.
- Tên nhóm: không suy ra ở bản đầu. Mọi trang vào một nhóm "Câu 1"; nếu chữ của trang bắt đầu bằng một dòng là nhãn đã biết thì tách nhóm ở đó. Cảnh báo cố định: "Bản nhập thử nghiệm: hãy kiểm tra lại cách chia đoạn."
- Tên bài: tên tệp không đuôi.
- Khối chữ trùng nhau liền kề (ProPresenter lưu thêm bản cho màn nhắc) được gộp.

### 4.3 EasyWorship 6, 7

`Importers/EasyWorship/EasyWorshipImporter.swift`. Thêm phụ thuộc GRDB vào target `Importers` (thư viện đã duyệt, đã dùng ở `Scripture`, `LibraryIndex`).

- Đầu vào là **thư mục** hoặc cặp tệp: `Songs.db` (bảng `song`: `rowid`, `title`, `author`, `copyright`, `reference_number` là số CCLI…) và `SongWords.db` (bảng `word`: `song_id`, `words` là RTF). Vì `DocumentImporter` nhận một `Data`, bộ này có API riêng:

```swift
public struct EasyWorshipImporter: Sendable {
    public static let displayName = "EasyWorship 6, 7 (thử nghiệm)"
    /// `folder` chứa Songs.db và SongWords.db (thường là …/Databases/Data). Mở chỉ đọc, không sửa tệp gốc.
    public func importSongs(from folder: URL, limit: Int = 20_000) throws -> ImportOutcome
}
```

- Mở bằng `DatabaseQueue` cấu hình `readonly`; trước khi đọc, dò lược đồ bằng `PRAGMA table_info`: thiếu bảng hay cột cần thì `ImportError.invalidContent` với câu "Hệ thống chưa hỗ trợ bản EasyWorship này". Cột tuỳ chọn thiếu thì bỏ qua.
- Lời: `RTFPlainText`. Chia đoạn theo dòng trống; dòng đầu đoạn là nhãn nếu `LyricsText.knownLabel` nhận (EasyWorship cho người dùng gõ "Verse 1", "Chorus" thành dòng riêng).
- Bài có lời rỗng: bỏ, đếm vào cảnh báo. Mỗi bài lỗi thành một cảnh báo, không chặn bài khác.
- Tệp lịch `.ewsx`, EasyWorship 2009 (Paradox `.DB`/`.MB`): không làm.

## 5. Lỗi và độ bền

- Mọi bộ đọc có trần: cỡ tệp (64 MB cho `.pro`, `.pro6`; SQLite không đọc cả tệp vào bộ nhớ), độ sâu, số nút, số bài.
- Tệp hỏng không bao giờ làm sập hay treo: mọi vòng lặp có điều kiện dừng theo số byte đã tiêu thụ.
- SQLite hỏng, bị khoá, đang được EasyWorship mở: bắt lỗi GRDB, đổi thành `ImportError.unreadable`.
- Nhập chạy ở nền (`ImportRegistry.importFiles` đã vậy); EasyWorship có tiến độ theo số bài và huỷ được.

## 6. Test bắt buộc

Mẫu test **dựng trong mã test** (không có tệp thật trong repo; lời là câu bịa):

1. RTF: bảng 30 mẫu (tiếng Việt qua `\uN?`, qua `\'hh` với `\ansicpg1258`, cặp thay thế, `\par`, nhóm `\fonttbl` và `\*` bị bỏ, ngoặc không đóng, lồng sâu 1 000 tầng, 3 MB, rỗng, không phải RTF).
2. RTF hỏng (`CorruptCorpus`, 300 biến thể): không sập, không treo quá 1 giây mỗi mẫu.
3. Pro6: tệp dựng có 3 nhóm, 5 trang, một trang tắt, một trang chỉ có ảnh; kết quả đúng nhóm, trang, cảnh báo.
4. Pro6 thiếu `RTFData` dùng `PlainText`; cả hai thiếu thì trang bị bỏ.
5. `ProtobufWire`: mã hoá tay các trường đủ bốn kiểu dây; varint 10 byte; độ dài vượt bộ đệm; thẻ 0.
6. Pro7: dựng thông điệp lồng 4 tầng chứa 6 khối RTF trong 3 "trang": ra 3 trang đúng chữ; khối trùng liền kề được gộp.
7. Pro7 hỏng: cắt cụt ở mọi vị trí của mẫu chuẩn (vòng lặp trên độ dài): không sập.
8. `canImport` phân biệt đúng: ChordPro `.pro` (văn bản), Pro7 `.pro` (nhị phân có RTF), tệp nhị phân ngẫu nhiên.
9. EasyWorship: tạo hai tệp SQLite tạm trong test với lược đồ ở mục 4.3: 3 bài, một bài rỗng; kết quả 2 bài, 1 cảnh báo.
10. EasyWorship thiếu bảng `word`, thiếu cột `author`, tệp không phải SQLite: lỗi tiếng Việt đúng loại, không sập.
11. Hiệu năng (chỉ cảnh báo): 1 000 bài EasyWorship dưới 2 giây; Pro7 5 MB dưới 500 ms.

## 7. PR 3 (Mac), gọn

- Hộp Nhập: thêm `.pro6`, `.pro`; mục "Nhập từ EasyWorship…" mở hộp chọn thư mục. Tên định dạng kèm "(thử nghiệm)".
- Bảng kết quả nhập hiện cảnh báo của lõi; nút "Mở bài đầu tiên để kiểm tra".

### Danh sách thử tay (cần tệp thật do Phuoc cấp, không đưa vào repo)

1. Nhập 5 tệp `.pro6`: đúng tên, đúng số nhóm so với ProPresenter.
2. Nhập 5 tệp `.pro` (bản 7): chữ đủ, không lẫn ký tự lạ; ghi lại bài nào chia trang sai để chỉnh quy tắc nhóm.
3. Nhập thư mục EasyWorship: số bài khớp, tiếng Việt đúng dấu.
4. Nhập một tệp `.pro` hỏng (đổi vài byte): báo lỗi có tên tệp, app không treo.
5. Nhập khi đang chiếu: đầu ra không giật.

## 8. Tiêu chí xong

PR 1, PR 2: `scripts/check.sh --quick` xanh, test tương ứng đạt, bản đồ mã, `.changes/`. Bỏ nhãn "Thử nghiệm" là một PR riêng sau khi 5 tệp thật mỗi loại nhập đúng.

## 9. Không làm

Giữ bố cục và định dạng chữ; nhập media, nền, hành động; danh sách phát (`.proPlaylist`), gói `.proBundle`; EasyWorship 2009; MediaShout, OpenSong, SongBeamer (thêm sau nếu có người cần, cùng khuôn này).
