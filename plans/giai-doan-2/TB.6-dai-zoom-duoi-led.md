# TB.6 Dải Zoom dưới màn LED

Người dự Zoom hiện thành một hàng khung nhỏ ngay trên phần khuất của Màn LED trong khi trang chiếu vẫn là chính, chạy Trôi hoặc Tĩnh. Dải là một **kiểu hiện của lớp Zoom đang có**, không phải lớp mới.

## 1. Yêu cầu (Phuoc 2026-12-20, giờ VN)

| Giờ | Nguyên văn |
| --- | --- |
| 15:45 | "Cho thêm layout các màn hình user Zoom trôi nhẹ ở phần dưới màn LED trong khi chiếu Slide chính" |
| 15:45 | "Có thể trôi hoặc tĩnh" |
| 15:51 | "Lớp riêng, dùng chung lớp Zoom hiện tại. Có thể tràn xuống vùng khuất (tuỳ chọn)" (chọn phương án A trên mẫu) |
| 15:51 | "Cho phép điều chỉnh độ to nhỏ của khung hình" |

Mẫu: `design/zoom-ribbon.html` (artifact https://claude.ai/artifact/Bd26NvgcZk4ofegmnSL9wx). Phuoc chọn A: lớp riêng bật tắt, chữ nhường chỗ. Bảng điều khiển trong mẫu (nút lên LED, Trôi/Tĩnh, tốc độ, ẩn người tắt camera, viền người nói) là mẫu đã duyệt cho PR 2; thêm hai điều Phuoc nói sau mẫu: thanh "Cỡ khung" và công tắc "Tràn xuống phần khuất".

## 2. Hành vi

| Tình huống | Hệ thống làm gì |
| --- | --- |
| Bật dải (nút, `⌃⌘U`) | Lớp Zoom đang có luồng Zoom qua Cầu nối thì giữ, không thì ghim Sân khấu Zoom; Cảnh Màn LED không đổi (Cảnh khi bật Zoom đã đổi thì trả lại); nền và chữ không mờ |
| Chữ | Vùng xem chính cho chữ, phụ đề, đếm ngược co lên trên dải (`ZoomRibbonPlacement.textArea`) |
| Tràn xuống phần khuất | Dải đặt sát đáy màn (lề 2%); dải gọn trong phần khuất thì chữ giữ nguyên cỡ |
| Cỡ khung | 8 đến 25% chiều cao đầu ra, mặc định 13,5% |
| Đủ chỗ | Đứng yên, canh giữa, kể cả khi chọn Trôi |
| Trôi, đông hơn chỗ | Vòng lặp liền sang trái; Chậm / Vừa / Nhanh = 1,2 / 2 / 3,2% bề rộng mỗi giây; khung chạm mép mờ dần |
| Tĩnh, đông hơn chỗ | Từng trang, 8 giây (4 đến 30) đổi trang, mờ chéo 0,6 s |
| Người vào, rời | Người mới mờ rõ dần 0,45 s; khung còn lại trượt êm, trôi không giật |
| Bật Zoom toàn màn (F4, F5, hàng Zoom) | Thôi dải (cùng lớp Zoom) |
| Gỡ lớp Zoom, F1 | Thôi dải, chữ về cỡ cũ |
| Chưa vào phòng bằng Cầu nối | Lệnh bị bỏ qua (`.ignored(.notFound)`), nút mờ kèm chú thích |
| Hình gửi Zoom (Cửa sổ phát, Cầu nối gửi) | Không có dải (đầu ra gửi đi vốn bỏ nguồn vào), chữ không co |
| Màn hình nhắc | Không đổi; ⌃⌘Z vẫn dùng Sân khấu Zoom |
| Mở lại sau crash | Vẫn là dải (`ShowSnapshot.zoomRibbon`) |
| Oneway Studio, camera Hội Thánh | Không vào dải (bộ lọc `ownIDs` của kế hoạch nhận) |

## 3. PR 1 lõi (Linux, xong)

- `CoreModel/Stage/ZoomRibbon.swift`: `ZoomRibbonMotion` (Trôi, Tĩnh), `ZoomRibbonSpeed`, `ZoomRibbonStyle` (giải mã khoan dung, kẹp), `ZoomRibbonPlacement.make(canvas:area:style:)`, `ZoomRibbonReel` (hàm thuần của thời gian: `update(tiles:speaker:at:)`, `setStyle`, `resize`, `visuals(at:) -> [StageVisual]`, `isAnimating(at:)`, `capacity`, `fits`).
- `ZoomFeed.ribbon` (`zoom-ribbon`, không có trong `ZoomFeed.all` nên không hiện ở bảng chọn nguồn; `ZoomFeed.known` cho tra mã).
- Tệp nguy hiểm: `ShowState.zoomRibbon`, `ShowSettings.zoomRibbonStyle`, `ShowCommand.setZoomRibbon(Bool)` (JSON `{"type":"setZoomRibbon","enabled":true}`).
- `ShowController.setZoomRibbon`; `setInputLive`, `clearLayer(.zoom)`, `clearAll` đặt lại cờ.
- `SceneResolver.effectiveArea(for:look:state:provider:)`, `ribbonPlacement(state:canvas:area:)`, `placeZoomRibbon`: lớp Zoom thành `.input(zoom-ribbon, frame: band, fit: .fill)`; không phông Zoom khi có dải; `captionPlacement` dùng vùng đã co.
- `ZoomDemandInputs.ribbon` + nhánh `.ribbon` của `ZoomSubscriptionPlanner`: tối đa 16 người, tới 8 người 360p, đông hơn 180p, vị trí `.grid`.
- Test: `ZoomRibbonTests.swift` (16 test), `ShowFuzzTests` thêm loại lệnh.

## 4. PR 2 Mac (Opus 5.5)

**Đã code (gộp vào PR 385 cùng PR 1).** Lệch so với kế hoạch dưới đây: bộ dựng chạy nhịp 60 Hz nhưng chỉ vẽ khi `isAnimating` hoặc có gì đổi; danh sách người lấy `StageState.visibleTiles` của Sân khấu (đã loại chính Hệ thống qua `excluded`), bỏ màn chia sẻ; người nói là `ActiveSpeakerTracker.current` khi có trong dải; ⌘K có hai dòng "Dải Zoom lên LED" và "Gỡ Dải Zoom khỏi LED"; ghim Bảng bấm nhanh bằng chuột phải nút "Dải lên LED". Kiểu dải ở Cài đặt máy `AppSettings.zoomRibbon`.

1. **Nguồn dựng `ZoomRibbonSource`** (`App/TrinhChieu/Zoom/`), cùng khuôn `ZoomStageSource`: `InputFrameSource` mã `zoom-ribbon`, mặt dựng đúng cỡ `band` của Màn LED (đọc `ZoomRibbonPlacement` từ khung vẽ và vùng xem chính của đầu ra chính; đổi thì `resize`), bể 3 IOSurface, hàng đợi riêng `qos: .userInteractive`, **60 Hz khi `isAnimating` (trôi mượt trên LED), không thì chỉ dựng khi danh sách đổi**, dừng sau 2 s không ai hỏi khung. Vẽ bằng `StageRenderer.encode` với `visuals(at:)` lấy mẫu theo `targetPresentationTimestamp`, cắt theo mặt dựng. GPU lỗi: trả `nil`, giữ khung cuối (độ bền mục 5).
2. **`ZoomMeetingController`**: giữ `ZoomRibbonReel`; danh sách người = `StageState.visibleTiles` của Sân khấu bỏ màn chia sẻ, bỏ người tắt camera khi `hidesNoVideo`, bỏ `ZoomOwnParticipants`; người nói từ `ActiveSpeakerTracker`; `ZoomDemandInputs.ribbon` khi `.ribbon` có trong luồng đang dùng. Tên dưới khung như Sân khấu.
3. **Điều khiển** theo mẫu: hàng "Dải Zoom" ở ô Zoom (nút "Dải lên LED" bật tắt, bánh răng mở bảng: Trôi/Tĩnh, Tốc độ, Cỡ khung 8–25%, Tràn xuống phần khuất, Ẩn người tắt camera, Viền người nói, Giây mỗi trang khi Tĩnh). Đổi kiểu ghi `ShowSettings.zoomRibbonStyle` qua `updateSettings`, lưu `AppSettings` + `.tccfg` (`app.zoomRibbonStyle`).
4. **Phím** `ControlAction.toggleZoomRibbon` mặc định `⌃⌘U` (kiểm `KeyBindingConflicts`, cập nhật `KeyBindingDefaults` + `KeyBindingParityTests`), ⌘K "Dải Zoom lên LED / Gỡ dải", ô Bảng bấm nhanh, remote web quyền đầy đủ.
5. Bản đồ mã: dòng tra "Dải Zoom dưới LED không hiện, giật, sai chỗ".

### Thử tay trên Mac (PR 2)

1. Vào phòng Zoom bằng Cầu nối, chiếu một bài hát, bấm `⌃⌘U`: dải hiện trên phần khuất, chữ co lên, nền không mờ, xem trước giống hệt LED.
2. 4 người: dải đứng yên giữa, hình người dự vẫn chuyển động (Phuoc chốt 26/12, Z5: dải đứng yên vẫn vẽ lại 30 lần mỗi giây). 12 người: dải trôi mượt, không giật ở 60 Hz, hai mép mờ.
3. Chọn Tĩnh: đổi trang mỗi 8 giây bằng mờ chéo.
4. Kéo Cỡ khung 8% → 25%: dải và chữ đổi theo ngay.
5. Bật Tràn xuống phần khuất với cỡ 12%: dải nằm trong phần khuất, chữ về cỡ cũ.
6. Một người vào, một người rời giữa lúc trôi: không giật.
7. Bấm F5 (Zoom toàn màn): dải tắt, Zoom toàn màn lên; bấm `⌃⌘U` lại: về dải.
8. Hình gửi Zoom không có dải; màn hình nhắc không đổi.
9. Rút Cầu nối (thoát phòng): dải biến mất êm, chữ về cỡ cũ, app không treo.
10. Thoát app khi đang có dải, mở lại: vẫn là dải.
