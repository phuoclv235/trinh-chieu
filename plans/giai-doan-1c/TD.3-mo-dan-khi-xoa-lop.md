# TD.3 Mờ dần khi xoá lớp

**Model:** Opus 5.5 · **Nguồn:** ĐC7 (`docs/doi-chieu-tinh-nang.md` mục 4.1) · **Phụ thuộc:** T1.15 PR 1 (đã merge); chạy nối tiếp sau T1.18 PR 1 và TB.3 PR 2 vì cùng sửa `ShowCommand.swift`, `ShowState.swift` · **Ước lượng:** 2 ngày · **Chạy:** PR 1 Linux, PR 2 Mac (đợt Mac 2) · **Chia PR:** hai PR.

Xoá một lớp giữa buổi nhóm hiện là cắt tức thì: chữ biến mất cụt, tiếng video tắt đột ngột. Task này cho lớp bị xoá mờ dần, còn F1 (xoá tất cả) vẫn cắt ngay vì đó là phím cứu nguy.

## 1. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Dùng lại chuyển cảnh mờ chéo sẵn có của `RenderScene.transition`, thêm thời lượng mờ vào lệnh xoá** | Không sửa `RenderScene.swift` và lõi dựng hình; một cơ chế cho chuyển trang và xoá lớp; ít rủi ro | Mờ cả cảnh theo một đường cong chung: không đặt được kiểu mờ riêng cho từng lớp |
| B. Thêm độ mờ theo thời gian cho từng lớp trong `RenderLayer` | Mỗi lớp một đường mờ riêng, chồng nhau được | Sửa hợp đồng lõi dựng hình (tệp nguy hiểm) và `LayerCompositor`; 4 đến 5 ngày; chưa có nhu cầu thật |
| C. Giữ cắt tức thì, chỉ hạ âm lượng | 1 ngày | Hình vẫn cụt, không đạt ĐC7 |

**Khuyến nghị: A.** Khi TB.3 PR 2 đã thêm `RenderLayer.effects`, phương án B có thể làm sau mà không đổi lệnh của task này.

## 2. Quyết định thiết kế

| Câu hỏi | Chọn | Vì sao |
| --- | --- | --- |
| Thời lượng mặc định | 0,5 giây cho lớp hình; đặt được trong Cài đặt từ 0 đến 3 giây, 0 là cắt như cũ | Đủ mềm, không làm người trực thấy máy chậm |
| Phím | Các phím xoá từng lớp (`F2` trang chiếu, `F3` nền, `F6` lớp phủ, và phím xoá thông báo đang dùng) mờ dần. Giữ `⇧` cùng phím: cắt ngay. `F1`: luôn cắt ngay | Đồng bộ với `F4` và `⇧F4` của lớp Âm thanh (T1.18) |
| Tiếng của video trên lớp bị xoá | Hạ âm lượng theo cùng thời lượng rồi mới dừng bộ phát | Không có tiếng cụt |
| Bấm lệnh khác khi đang mờ | Lệnh mới thắng ngay: `goLive` lên trang mới thì chuyển cảnh của trang mới bắt đầu từ hình đang hiện. Bấm xoá lần hai trên cùng lớp: cắt ngay | Người trực không bao giờ phải chờ hiệu ứng |
| Trạng thái | Lớp trống **ngay** trong `ShowState` khi lệnh được nhận; mờ dần chỉ là chuyển cảnh của lần dựng đó | Màn điều khiển, Remote và Nhật ký không có trạng thái "đang mờ" phải theo dõi |
| Đóng băng, Tập dượt | Như lệnh xoá hiện tại | Không thêm ngoại lệ |
| Phụ đề (lớp thông báo) | Mờ dần như các lớp khác | Nhất quán |

## 3. PR 1 (Linux): lõi

```swift
// ShowCommand (tệp nguy hiểm). Thêm trường tuỳ chọn, JSON cũ không có "fade" vẫn đọc được.
case clearLayer(LayerKind, fade: Double? = nil)   // nil: theo Cài đặt; 0: cắt ngay
// {"type":"clearLayer","layer":"slide","fade":0}

// ShowSettings
public var clearFadeDuration: Double = 0.5        // giây, kẹp trong 0...3
```

- `ShowController.clearLayer`: tính thời lượng hiệu lực (`fade ?? settings.clearFadeDuration`, kẹp 0 đến 3). Lần dựng cảnh ngay sau lệnh mang `transition = TransitionSpec(kind: .dissolve, duration:)`; thời lượng 0 thì `.cut`. Các lần dựng sau trở lại quy tắc cũ.
- `clearAll` không đổi: luôn `.cut`.
- Bấm xoá lần hai trên lớp đã trống trong lúc đang mờ: trả `.ignored(.nothingLive)` như cũ, nhưng lần dựng kế tiếp là `.cut` (tầng App gửi `clearLayer(_, fade: 0)` khi phát hiện bấm lặp trong thời lượng mờ; lõi cung cấp hàm thuần `ShowState.isFadingOut(at:)` dựa trên mốc thời gian lần xoá cuối).
- `ShowSettings` thêm trường: giải mã thiếu trường thì lấy mặc định; ghi `docs/dinh-dang-tep.md` nếu `ShowSettings` có trong tệp lưu.
- Nhật ký buổi nhóm ghi như cũ, không ghi thời lượng mờ.
- Test: JSON cũ không có `fade` giải mã được; khứ hồi JSON có `fade`; cảnh sau `clearLayer` mang mờ chéo đúng thời lượng; `fade: 0` và `clearAll` là cắt; cảnh kế tiếp trở lại bình thường; kẹp giá trị ngoài 0 đến 3; ảnh chụp cảnh hiện có không đổi.

## 4. PR 2 (Mac): tiếng và giao diện

- Bộ phát video của lớp rời cảnh hạ âm lượng tuyến tính theo thời lượng chuyển cảnh rồi mới dừng (hiện dừng ngay khi lớp biến mất). Áp cho mọi chuyển cảnh mờ chéo có video rời cảnh, không riêng lệnh xoá.
- `⇧` cùng phím xoá từng lớp (`⇧F2`, `⇧F3`, `⇧F6`, và phím xoá thông báo) gửi `fade: 0`. Nút xoá lớp trên dải lớp (T1.17): bấm là mờ dần, `⇧` bấm là cắt; chú giải phím ghi cả hai.
- Cài đặt, mục Trình chiếu: "Mờ dần khi xoá lớp" kèm thanh trượt 0 đến 3 giây, bước 0,1; ghi chú "F1 luôn cắt ngay". Đây là một dòng thêm vào bảng Cài đặt đã có, theo `docs/ui-rules.md`, không cần mẫu riêng.
- Đo: khung rớt trong lúc mờ dưới tải chuẩn không vượt tiêu chí chuyển trang hiện có.

### Danh sách thử tay trên Mac

1. Chiếu một bài hát, bấm `F2`: chữ mờ dần khoảng nửa giây, nền giữ nguyên.
2. Bấm `⇧F2` khi chữ đang lên: chữ mất ngay.
3. Phát video nền có tiếng, bấm `F3`: hình và tiếng cùng mờ, không có tiếng cụt.
4. Bấm `F2` rồi bấm ngay một thẻ trang khác: trang mới lên ngay, không chờ.
5. Bấm `F1` khi mọi lớp đang có nội dung: tất cả cắt ngay.
6. Đặt thanh trượt về 0 trong Cài đặt: `F2` cắt ngay như trước.
7. Bật Đóng băng rồi bấm `F2`: đầu ra không đổi, như hành vi cũ.

## 5. Không làm trong task này

Kiểu mờ riêng cho từng lớp, mờ dần khi **đưa lên** lớp (đã có chuyển cảnh của mẫu), mờ về đen rồi lên lại. Lớp Âm thanh có đường mờ riêng ở T1.18.
