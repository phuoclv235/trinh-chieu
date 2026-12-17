# N8. Kéo góc và mặt nạ cho đầu ra

Lập bằng Fable 5.2 ngày 2026-12-17 theo lời Phuoc "Làm hết, nhanh". Thứ tự tổng và câu hỏi gom ở [README-led-nang-cao-dieu-khien-ngoai.md](README-led-nang-cao-dieu-khien-ngoai.md). Nguồn: giai đoạn 2 của kế hoạch gốc; `plans/doi-chieu-ke-hoach-goc-2026-12-16.md` dòng N8.

**Nhận định ưu tiên: thấp, làm sau cùng trong bốn mảng.** Màn LED của Hội Thánh đi qua bộ xử lý HDMI nên hình luôn vuông; máy chiếu phụ đang lặp màn LED qua bộ chia HDMI nên không có đầu ra riêng để kéo. Mảng này chỉ có ích khi: máy chiếu đặt lệch và được cắm thành một đầu ra riêng, màn LED lắp thiếu tấm ở mép, hoặc bộ xử lý cắt mất vài điểm ảnh mà không chỉnh được ở bộ xử lý. Vì vậy phạm vi giữ thật gọn.

## 1. Việc người trực cần

- Máy chiếu đặt lệch làm hình thành hình thang: kéo bốn góc cho hình vuông lại, ngay trong Hệ thống, không phải bò lên chỉnh máy chiếu.
- Che phần hình chiếu tràn ra ngoài màn hoặc phần LED bị khuất, hỏng: che mép (trên, dưới, trái, phải) hoặc che vài ô chữ nhật.
- Chỉnh khi nhìn ảnh thử Lưới (N6) trên đúng đầu ra đó; chỉnh xong Hệ thống nhớ theo từng màn; rút màn rồi cắm lại vẫn giữ.
- Một nút "Tắt kéo góc" để so trước, sau và để gỡ khi đổi địa điểm.

Không làm trong đợt này: lưới cong nhiều điểm, hoà mép hai máy chiếu, chiếu lên vật thể, mặt nạ vẽ tự do, mặt nạ từ ảnh.

## 2. Thiết kế

### 2.1 Mô hình (`CoreModel/Render/OutputWarp.swift`, Linux; không sửa `RenderScene.swift`)

```swift
public struct OutputWarp: Sendable, Hashable, Codable {
    public var enabled: Bool
    public var corners: Corners              // bốn điểm UnitPoint (trên trái, trên phải, dưới phải, dưới trái), mặc định là bốn góc khung
    public var edgeMask: EdgeInsets          // che mép, mỗi cạnh 0...0,45 của khung (trước khi kéo góc)
    public var blocks: [UnitRect]            // ô che chữ nhật, tối đa 8
    public var feather: Double               // 0...0,05 làm mềm mép che, mặc định 0
    public static let identity: OutputWarp
    public var isIdentity: Bool
    public func repaired() -> OutputWarp     // kẹp biên; tứ giác lõm, tự cắt hoặc diện tích dưới 5% khung thì trả về bốn góc mặc định
    public var homography: Matrix3x3         // thuần: ma trận chiếu từ khung vuông sang tứ giác
    public func nudged(_ corner: Corner, dx: Double, dy: Double) -> OutputWarp   // dịch bằng phím mũi tên, 1 hoặc 10 điểm ảnh
}
```

Kéo góc là thuộc tính của **một màn vật lý ở một địa điểm**, phụ thuộc máy, nên theo quy ước của hợp đồng dựng hình ("không chứa giá trị phụ thuộc máy") nó không nằm trong `RenderScene` và không nằm trong thư viện. Lưu trong cài đặt máy, khoá theo định danh bền của màn (UUID màn mà `OutputPlanner` đang dùng) trong `OutputAssignment`, đi theo `.tccfg`. Giải mã khoan dung; tệp cài đặt cũ đọc được, không cần chuyển đổi.

### 2.2 Lõi dựng hình (`RenderEngine`, Mac)

- Một lượt vẽ cuối cho mỗi cửa sổ đầu ra có `OutputWarp` khác mặc định: cảnh được trộn như thường vào texture trung gian cỡ khung vẽ, rồi vẽ texture đó lên màn bằng một ô có ma trận chiếu (nội suy đúng phối cảnh trong shader, không phải chia hai tam giác thường), nhân với mặt nạ (che mép, ô che, mép mềm) tính ngay trong shader. Phần ngoài tứ giác là đen.
- Đầu ra không kéo góc (`isIdentity`): **không** có lượt vẽ thêm, đường vẽ y như hiện nay. Đây là tiêu chí nghiệm thu, vì LED chính không được chậm đi vì một tính năng nó không dùng.
- Chỉ áp cho đầu ra là màn hình thật (Đầu ra chính, Màn hình nhắc). Cửa sổ phát, camera ảo, hình gửi Zoom, bản ghi không bao giờ bị kéo góc.
- Lớp phủ Core Animation ngoài vòng Metal (phụ đề hiệu ứng) trên một đầu ra đang kéo góc: lớp chứa của cửa sổ đó nhận cùng phép biến đổi (`CATransform3D` dựng từ `homography`) và cùng mặt nạ, để chữ phụ đề khớp với hình. Nếu không làm được đúng trong PR, đầu ra đang kéo góc phải tự lùi về phụ đề kiểu Khối (vẽ trong cảnh) và hiện một dòng báo ở Cài đặt.
- Màn chắn (TR.3) chụp khung **sau** khi kéo góc (đúng thứ đang trên màn), để khi Hệ thống sập hình không nhảy về hình thang.
- Ảnh thử (N6): bật kéo góc trong lúc Ảnh thử Lưới đang lên là cách chỉnh chính; ảnh thử cũng đi qua lượt kéo góc.

### 2.3 Xem trước

Kéo góc bù cho hình học của máy chiếu, nên thứ người xem thấy trên màn chiếu là hình **vuông**. Bản xem trước vì thế hiện hình chưa kéo (đúng thứ người xem thấy), kèm nhãn nhỏ "Kéo góc" ở góc ô xem trước, và vẫn vẽ mặt nạ (phần bị che hiện tối). Đây là cách hiểu đúng tinh thần quy tắc "xem trước = LED", nhưng khác câu chữ, nên có câu hỏi ở mục 9.

### 2.4 Giao diện (Mac, cần mẫu)

Cài đặt › Đầu ra, mỗi màn có nút "Kéo góc và mặt nạ…" mở bảng chỉnh: hình thu nhỏ của đầu ra với bốn tay nắm góc kéo được (phím mũi tên dịch 1 điểm ảnh, giữ `⇧` dịch 10), bốn ô số che mép, danh sách ô che, thanh Mép mềm, công tắc "Hiện ảnh thử Lưới trên màn này khi đang chỉnh" (mặc định bật), nút "Về mặc định", công tắc tổng "Bật kéo góc". Mọi thay đổi lên màn thật ngay. Đang Live với nội dung chương trình trên màn đó thì hỏi lại trước khi bật ảnh thử (như N6).

## 3. Phương án, ưu và khuyết

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Lượt vẽ cuối theo từng màn, cài đặt theo máy, chỉ bốn góc, che mép và ô che (khuyến nghị)** | Không sửa hợp đồng dựng hình hay định dạng thư viện; màn không dùng thì không tốn gì; đủ cho máy chiếu đặt lệch và LED thiếu tấm; 4,5 ngày | Hình bị lấy mẫu lại nên chữ mềm đi một chút trên màn đang kéo; không cong được |
| B. Đưa mặt nạ vào cảnh bằng `LayerKind.mask` (đã để dành trong `RenderScene`) và kéo góc bằng trường mới của `RenderScene` | Đồng bộ nhiều máy tự mang theo; xem trước tự có mặt nạ | Sửa tệp nguy hiểm; đưa giá trị phụ thuộc máy vào hợp đồng (trái quy ước); máy trình chiếu khác có màn khác nên mang theo là sai |
| C. Lưới cong nhiều điểm và hoà mép | Chiếu lên màn cong, ghép hai máy chiếu | 10 ngày trở lên, cần thiết bị thật để thử; Hội Thánh không có nhu cầu |
| D. Không làm, chỉnh ở máy chiếu hoặc bộ xử lý LED | Không tốn công; hình nét nhất vì thiết bị tự xử lý | Phải với tới máy chiếu; bộ chia HDMI không cho chỉnh riêng |

Chọn A, và làm sau cùng. Nếu bạn xác nhận không có máy chiếu nào cắm thành đầu ra riêng, đề nghị chỉ làm N8.1 (lõi, 1 ngày) và che mép (rẻ, có ích cho bộ xử lý LED cắt mép), để phần kéo bốn góc lại.

## 4. Độ bền (theo `plans/do-ben/README.md` mục 5)

- Giá trị hỏng trong cài đặt (`NaN`, tứ giác lõm, tự cắt, quá nhỏ): `repaired()` đưa về mặc định, màn vẫn lên hình; không bao giờ cho ra ma trận suy biến làm màn đen.
- Lối thoát khi lỡ kéo hỏng làm không thấy gì trên màn: bảng chỉnh nằm ở màn điều khiển (không nằm trên màn đang kéo), có "Về mặc định"; thêm lệnh `⌘K` "Tắt kéo góc mọi đầu ra".
- Rút màn rồi cắm lại: kéo góc gắn theo UUID màn nên về đúng màn; cắm một màn khác vào cùng cổng thì không áp nhầm.
- Tạo texture trung gian thất bại: bỏ kéo góc cho màn đó, vẽ thẳng như thường, cảnh báo nhẹ; không `fatalError`.
- Không thêm lệnh hay trường `ShowState`: không cần Sổ trạng thái (cài đặt máy đã lưu riêng).
- Số đo bắt buộc trong PR N8.2: màn 4K60 đang kéo góc, 30 phút, thời gian GPU thêm mỗi khung dưới 0,5 ms, 0 khung rớt thêm; màn không kéo góc: số lượt vẽ mỗi khung không đổi so với trước PR.

## 5. Chia PR

| PR | Nội dung | Chạy | Cần mẫu | Phụ thuộc | Ngày |
| --- | --- | --- | --- | --- | --- |
| **N8.1** Lõi | `OutputWarp`, `Matrix3x3`, `repaired`, `nudged`, mã hoá; thuật ngữ "Kéo góc", "Mặt nạ đầu ra", "Che mép" | Linux | Không | Không | 1 |
| **N8.2** Lượt vẽ | Lượt vẽ cuối, mặt nạ trong shader, lớp phủ Core Animation, Màn chắn chụp sau kéo góc, `OutputAssignment.warp`, lệnh `⌘K` "Tắt kéo góc mọi đầu ra", số đo; chưa có giao diện (đặt giá trị bằng cài đặt gỡ lỗi) | Mac | Không | N8.1; N6 PR 2 (ảnh thử gắn vào `OutputRouter`) nên xong trước; TR.3 PR 2 Màn chắn đã merge | 1,5 |
| **N8.3** Giao diện | Bảng "Kéo góc và mặt nạ" theo mẫu, nhãn trên ô xem trước | Mac | **Có** | N8.2, mẫu duyệt | 2 |

## 6. Mẫu giao diện cần duyệt

`design/settings-outputs.html` (bổ sung; 1280, 1512, 1920; tối): nút "Kéo góc và mặt nạ…" trên dòng mỗi màn (có chấm khi đang bật); bảng chỉnh ở các trạng thái: mặc định, đang kéo một góc (hiện toạ độ), có che mép và hai ô che, giá trị không hợp lệ vừa được sửa lại, hộp hỏi khi màn đang chiếu chương trình; ô xem trước ở màn Trực tiếp có nhãn "Kéo góc".

## 7. Test

- N8.1: `homography` của bốn góc mặc định là ma trận đơn vị; bốn góc của khung vuông ánh xạ đúng vào bốn điểm đã cho (sai số dưới 1e-9) với 1.000 tứ giác lồi ngẫu nhiên; điểm giữa khung ánh xạ vào giao hai đường chéo; `repaired` với tứ giác lõm, tự cắt, ba điểm thẳng hàng, `NaN`, diện tích quá nhỏ; `nudged` kẹp trong biên; mã hoá khứ hồi; giải mã khoan dung; quá 8 ô che thì cắt.
- N8.2 (macOS): ảnh chuẩn Ảnh thử Lưới qua một phép kéo góc cố định (đường thẳng vẫn thẳng, đúng phối cảnh); che mép và ô che đúng vị trí; mép mềm; đầu ra `isIdentity` cho ảnh giống hệt từng điểm ảnh so với trước PR; đếm lượt vẽ.

## 8. Danh sách thử tay (N8.3)

1. Cắm một màn phụ làm Đầu ra chính, mở "Kéo góc và mặt nạ…": màn đó hiện Ảnh thử Lưới; kéo góc trên phải vào trong: lưới trên màn đổi theo ngay, đường lưới vẫn thẳng.
2. Dùng phím mũi tên dịch một góc từng điểm ảnh; giữ `⇧` dịch 10.
3. Che mép dưới 5%: dải dưới của màn thành đen, ô xem trước cũng tối phần đó.
4. Thêm một ô che ở góc: đúng vị trí trên màn.
5. Đóng bảng, chiếu một bài hát có phụ đề hiệu ứng: chữ và phụ đề khớp với hình đã kéo; ô xem trước hiện hình vuông có nhãn "Kéo góc".
6. Rút màn, cắm lại: kéo góc còn nguyên. Cắm một màn khác: không bị áp nhầm.
7. Giết tiến trình khi đang chiếu: Màn chắn giữ khung đã kéo góc, không nhảy hình; mở lại vẫn kéo góc.
8. `⌘K` "Tắt kéo góc mọi đầu ra": màn về hình đầy đủ ngay.
9. Kiểm Màn LED chính (không kéo góc): chỉ báo khung hình và độ nét chữ không đổi so với trước.

## 9. Câu cần hỏi Phuoc

1. Có máy chiếu nào đặt lệch và cắm thành đầu ra riêng của Mac không (không qua bộ chia HDMI lặp màn LED)? Mặc định: coi là chưa có, N8 xếp cuối; nếu bạn trả lời "không có" thì chỉ làm che mép và để kéo bốn góc lại.
2. Bản xem trước của màn đang kéo góc hiện hình vuông (thứ người xem thấy) kèm nhãn "Kéo góc", không hiện hình đã bóp méo. Được không? Mặc định: có.
3. Có cần lưới cong hay hoà mép hai máy chiếu không? Mặc định: không.
