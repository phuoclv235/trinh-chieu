# TD.7 bổ sung: ô Gói và ô Lối tắt (đặc tả ngắn, chờ Phuoc duyệt mẫu)

Yêu cầu của Phuoc, 02/01 19:03 giờ VN: "Bảng bấm nhanh phân loại là một gói luôn, hiện tại thì nếu đang có lớp chiếu, mà bảng bấm nhanh chỉ có lớp nền thì khi bấm lớp chiếu không mất đi. Phân loại theo kiểu package và short cut."

Mẫu: https://claude.ai/artifact/Cx284mFE2EKQbiRJ8VpaU1 (tệp `design/quick-package.html`).

## 1. Khái niệm

Gói là **cách bấm** của một ô. Đây không phải loại nội dung mới.

- `QuickItem.kind: QuickKind?` có hai giá trị là `.shortcut` và `.package`.
  - `nil` nghĩa là Lối tắt.
  - Đây là trường cộng thêm, đọc lỏng. Tệp cũ mở như thường, nên không cần bước chuyển đổi và không cần `.bak`.
- Gói nhiều lớp dùng lại Thao tác nhanh (`Macro`). Bảng "Lưu đang chiếu thành ô…" (`MacroCapture`) chỉ cần thêm phần chọn loại ô. Loại Gói thay cho tuỳ chọn "Xoá lớp đang trống" cũ, vì Gói gỡ được cả Trang chiếu, còn tuỳ chọn cũ chỉ gỡ Clip, Lớp phủ và nhạc.
- Cảnh đầu ra không đổi nghĩa. Một gói có thể chứa bước `setLook`.
- Thuật ngữ mới cần thêm vào `docs/thuat-ngu.md`:

| Tên giao diện | Tên trong code | Bản Anh |
| --- | --- | --- |
| Gói | `QuickKind.package` | Package |
| Lối tắt | `QuickKind.shortcut` | Shortcut |
| Loại ô | | Cell type |

## 2. Cách chạy (`QuickBoardResolver.commands`)

- **Lớp hình gói gỡ được:** Trang chiếu, Nền (về theo trang), Clip, Lớp phủ.
- **Ô Gói có một nội dung** (media, trang, bài):
  1. Gỡ các lớp hình đang lên mà ô không dùng. Dùng lệnh có sẵn `clearLayer(.slide)`, `setLayerMedia(.background, nil)`, `clearLayer(.clip)`, `clearLayer(.overlay)`.
  2. Sau đó mới đưa nội dung của ô lên, như ô Lối tắt.
- **Ô Gói là Thao tác nhanh:** chạy các bước như thường. Lớp hình nào không có trong các bước thì gỡ theo cách trên.
- **Âm thanh (Phuoc 02/01 19:13: "Bấm gói thì nhạc theo gói luôn"):** gói có nhạc thì phát nhạc của gói; gói không có nhạc thì dừng nhạc đang phát, nhỏ dần theo cài đặt "Mờ khi dừng nhạc" (`stopAudio(fade: audioFadeDuration)`, như `MacroCapture`).
- **Các phần không đụng tới, trừ khi gói có chứa:** Zoom, Dải Zoom, phụ đề, Màn chắn, đếm ngược LED, lời nhắn màn nhắc, Cảnh.
  - Khi Màn chắn đang bật, gói vẫn đổi các lớp bên dưới.
- **Bấm lại gói đang lên:** làm theo "Bấm lần nữa" (PR 722). Mặc định là Giữ.
  - Với ô Gói, "đang lên" nghĩa là nội dung chính của ô đang lên.
  - Với Gói là Thao tác nhanh, xem như chưa lên: bấm lại thì chạy lại các bước (như bây giờ).
- **Đang khoá:** bấm vẫn chạy. Chỉ phần sửa và đổi loại bị khoá.
- **Không cần đổi `ShowCommand` hay `ShowState`.** Các lệnh dọn lớp đã có sẵn.
  - Thứ tự chạy là dọn trước, lên sau, trong cùng một lượt gửi. Nhờ vậy màn không chớp đen.
  - Đợt code phải kiểm lại: lệnh dọn rồi lệnh lên trong cùng một lượt thì có được dựng thành một khung không.


## 2b. Mỗi lúc chỉ một ô (Phuoc chọn 02/01 19:24 VN: "Mỗi lúc chỉ một ô")

- Bấm ô mới thì ô đang chạy tắt, kể cả nhạc (nhỏ dần theo "Mờ khi dừng nhạc"). Áp cho Lối tắt và Gói, mọi trang, `⌃1`–`⌃9`, remote, OSC/MIDI.
- Ô mới lên trước, rồi mới gỡ lớp của ô cũ, để màn không chớp trống (cùng một lô lệnh).
- Lối tắt chỉ gỡ đúng lớp ô cũ đã đưa lên; không đụng thứ đưa lên từ Chương trình, Media, trang chiếu. Gói thì dọn theo mục 2.
- Sổ "ô đang chạy" (`QuickRun` trong lõi, không lưu tệp): mã ô + từng lớp ô đã đưa lên kèm dấu của lớp lúc đó (media, tệp nhạc đang phát: bản lặp đổi `playbackID` mỗi vòng nên dấu theo tệp, nguồn vào). Lúc gỡ, lớp nào không còn khớp dấu (đã bị thay từ nơi khác, đã phát hết và tự gỡ) thì bỏ qua.
- Ca:
  - Khác lớp: ô 1 Nền, ô 2 Lớp phủ → bấm ô 2: Lớp phủ lên, Nền của ô 1 gỡ.
  - Cùng lớp: ô mới thay luôn, không gỡ thêm.
  - Lớp của ô cũ đã bị thay từ nơi khác: không gỡ.
  - Ô cũ đã phát hết (lớp đã tự gỡ hay đang giữ khung cuối của chính nó): khung cuối của nó được gỡ; lớp đã trống thì thôi.
  - Bấm lại chính ô đang chạy: theo "Bấm lần nữa" (Giữ / Tắt lớp / Phát lại); Tắt lớp thì sổ xoá ô đó.
  - Ô không đưa lớp nào lên (Thao tác nhanh chỉ đổi Cảnh, đếm ngược LED, Dải Zoom): coi là một lần chạy bình thường, vẫn gỡ lớp của ô cũ; đếm ngược LED và Dải Zoom của ô đó ghi vào sổ như một lớp (gỡ khi ô khác lên). Cần xác nhận với Phuoc nếu khác ý.

## 3. Giao diện (Phuoc 02/01 19:13: "thiết kế ô gói thì theo ngôn ngữ thiết kế của app")

- **Trên ô, cách 1 (đề xuất, chờ Phuoc chọn):** ô biểu tượng nhỏ ở góc phải đã có sẵn cho ảnh, video, âm thanh, trang. Ô Gói dùng đúng ô đó, đổi sang biểu tượng chồng lớp (`square.3.layers.3d`).
  - Nền ô biểu tượng là xám sáng (#4A4D57, một tầng trên `bgPressed`), biểu tượng màu `text`. Không dùng cam, vì cam là màu "đang lên".
  - Không viền, không bóng, không đổi cỡ ô.
- **Cách 2:** một phiến `bgHover` lộ ra 3 điểm phía sau mép trên của ô.
- **Cách 3:** một vạch `text3` cao 3 điểm ở chân ô.
- **Sửa ô:**
  - Thêm dòng "Loại ô" (Lối tắt | Gói) dưới dòng "Nội dung".
  - Chọn Gói thì hiện khối "GÓI GỒM" với các dòng Nền, Trang, Clip, Lớp phủ, Nhạc.
  - Lớp gói không có thì ghi "gỡ", chữ màu `text3`.
  - Gói không có nhạc thì dòng Nhạc ghi "dừng nhạc đang phát", chữ màu `accent`.
  - Không thêm dòng giải thích.
- **Thêm ô:** dòng "Loại ô" nằm trên ô tìm. Mặc định là Lối tắt.
- **Lưu đang chiếu thành ô…:**
  - Có dòng "Loại ô". Mặc định là Gói.
  - Danh sách phần luôn có dòng Nhạc. Bỏ tích thì dòng đổi thành "dừng nhạc đang phát".
  - Chọn Gói thì ẩn "Xoá lớp đang trống".
- **Bản Anh:** Cell type, Shortcut, Package, Package contents, removed, stops current music.

## 4. Việc code (một PR, lõi + Mac)

1. **Lõi:**
   - Thêm `QuickKind`, `QuickItem.kind`.
   - Resolver: thêm bước dọn lớp cho ô Gói.
   - `MacroCapture.steps(…, package:)`.
   - Test cho mọi ca ở mục 2, gồm cả tệp cũ và giá trị lạ.
2. **Mac:**
   - Nhãn trên ô.
   - Dòng Loại ô ở Sửa ô, Thêm ô và Lưu đang chiếu.
   - Bản Anh.
   - Cập nhật `docs/ban-do-ma.md`.
3. **Thử tay:** các ca trong bảng "Cách chạy" của mẫu, ở 1180 và 1920.

## 5. Đã làm (PR Gói / Lối tắt, 2027-01-02)

- Lõi: `QuickKind`, `QuickItem.kind` (chỉ ghi khi là Gói); `QuickRun` và `QuickBoardResolver.press` (mỗi lúc chỉ một ô, dấu theo `LivePosition`, `LayerState`, tệp nhạc, đếm ngược LED, Dải Zoom; ô nhận lấy thứ đã lên sẵn; ô sáng theo sổ `isLit`); `packageCleanup`, `packageUses` (Thao tác nhanh đọc bước, lồng một tầng).
- Sổ ghi bằng so trạng thái trước và sau lệnh của ô, nên mọi loại ô (kể cả Thao tác nhanh và hành động theo trang) dùng chung một đường.
- Giả định đã báo coordinator: ô chỉ đổi Cảnh vẫn gỡ lớp của ô cũ; đếm ngược LED, Dải Zoom do ô bật tính như một lớp.
- Chưa làm: dòng Nhạc luôn có trong bảng Lưu đang chiếu (bỏ tích thì ghi "dừng nhạc đang phát"); hiện bảng Gói gồm dùng cho Sửa ô.
