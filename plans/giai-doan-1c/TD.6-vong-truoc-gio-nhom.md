# TD.6 Vòng trước giờ nhóm

**Model:** Opus 5.5 · **Nguồn:** ĐC3 (`docs/doi-chieu-tinh-nang.md` mục 4.1) · **Phụ thuộc:** TD.4 PR 1b (tự sang trang, lặp), TD.5 PR 1 (đếm ngược), T1.18 PR 1 (nhạc của mục) · **Ước lượng:** PR 1 lõi 1 ngày rưỡi, PR 2 Mac 1 ngày rưỡi · **Chạy:** PR 1 Linux, PR 2 Mac · **Chia PR:** hai PR. PR 1 thêm một trường tuỳ chọn vào `CoreModel/Document/ServicePlan.swift` (tệp nguy hiểm): chạy nối tiếp, không song song với task khác đang sửa `Document/*`.

Trước giờ nhóm, màn LED tự lặp các ảnh và video thông báo, có nhạc nền và đồng hồ đếm ngược tới giờ bắt đầu. Hiện người trực phải canh và bấm tay.

## 1. Phương án

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| A. Loại mục mới trong chương trình (`ServicePlanItem.preService`) với bộ phát riêng | Mô hình "đúng nghĩa", sau này dễ thêm hẹn lịch | Thêm một `case` vào kiểu tệp: bản Hệ thống cũ không đọc được chương trình mới; thêm một bộ phát thứ hai song song với hành động theo trang; 4 đến 5 ngày |
| **B. Không thêm loại mục. Vòng là một bộ trình chiếu thường, mỗi trang mang "Tự sang trang" (TD.4), mục có nhạc (T1.18) và chữ đếm ngược (TD.5). Thêm: một bộ dựng tự tạo bộ trình chiếu đó từ danh sách media, và một trường tuỳ chọn "khi tới giờ bắt đầu thì làm gì"** | Dùng lại ba cơ chế đã có test và đã qua bộ thử lệnh ngẫu nhiên; tệp cũ không đổi; người trực sửa vòng như sửa một bài bình thường | Vòng trông như một bộ trình chiếu trong thư viện: cần dấu riêng để dễ nhận |
| C. Chỉ viết bài hướng dẫn cách tự làm bằng TD.4 | 0 ngày | Mỗi tuần phải gắn tay "tự sang trang" cho từng trang; không có "tới giờ thì dừng" |

**Chọn B.**

## 2. Hành vi

1. **Tạo vòng:** chọn nhiều ảnh, video trong thư viện rồi "Tạo Vòng trước giờ nhóm". Hệ thống dựng một bộ trình chiếu: mỗi media một trang, media làm nền của trang, trang không có chữ (trừ đồng hồ nếu bật). Ảnh đứng N giây (mặc định 8, đặt 3 đến 120). Video đứng đúng thời lượng của nó (kẹp 3 giây đến 10 phút; không đọc được thời lượng thì dùng N và có cảnh báo). Trang cuối quay về trang đầu.
2. **Đồng hồ:** tuỳ chọn một khối chữ đếm ngược tới giờ bắt đầu của chương trình (`plannedStart`), dùng chữ động của TD.5, đặt ở góc theo mẫu trang của vòng. Chương trình không có giờ bắt đầu thì không có đồng hồ và nút tạo ghi rõ lý do.
3. **Nhạc:** dùng nhạc của mục (T1.18), lặp; rời mục thì mờ dần như đã có.
4. **Khi tới giờ bắt đầu** (trường mới, mục 3), ba lựa chọn:
   - **Chờ bấm** (mặc định): vòng chạy tiếp, đồng hồ dừng ở 00:00, màn điều khiển hiện cảnh báo nhẹ "Đã tới giờ nhóm". An toàn nhất: không có gì tự đổi trên màn LED.
   - **Dừng ở trang đang chiếu:** huỷ tự sang trang, nhạc mờ dần 3 giây, hình giữ nguyên.
   - **Sang mục kế:** thực hiện đúng một lệnh sang mục kế tiếp của chương trình (ví dụ trang "Chào mừng"), nhạc mờ dần.
5. **Bấm tay luôn thắng:** bấm bất kỳ trang hay mục nào khác là rời vòng ngay (quy tắc 6 của TD.4). Quay lại mục vòng thì vòng chạy lại từ trang đầu.
6. **Đóng băng, Khoá, Tập dượt, công tắc tổng "Chạy hành động theo trang":** theo đúng quy tắc của TD.4, không có ngoại lệ cho vòng.
7. **Sau crash** (TR.2): mở lại đúng trang của vòng, hẹn giờ ở trạng thái tạm dừng như TD.4; người trực bấm "Chạy tiếp". Hành động "khi tới giờ" **không** tự chạy nếu giờ bắt đầu đã qua lúc Hệ thống vừa mở lại.
8. **Media hỏng hoặc thiếu trong vòng:** trang đó giữ nền trước, vẫn sang trang đúng nhịp, có một cảnh báo (cô lập lỗi). Mọi media của vòng đều hỏng thì vòng vẫn quay, màn giữ khung cuối, không treo.

## 3. PR 1 (Linux): lõi

```swift
// ServicePlan.swift, trong PlanPresentationItem: trường tuỳ chọn, thiếu là nil; tệp cũ đọc và ghi lại y nguyên
public var atPlannedStart: PlannedStartBehavior?      // nil: mục thường

public enum PlannedStartBehavior: String, Sendable, Codable { case wait, stop, goNext }

// CoreModel/Show (hoặc Editing): thuần, không I/O
public enum PreServiceLoop {
    public struct Options: Sendable, Hashable {
        public var secondsPerImage: Double = 8          // kẹp 3...120
        public var countdown: Bool = true
        public var countdownCorner: Corner = .bottomTrailing
    }
    public struct Entry: Sendable, Hashable { public var mediaID: MediaID; public var kind: MediaKind; public var duration: Double?; public var holdSeconds: Double? /* số giây riêng của ảnh (Phuoc duyệt mẫu 2026-12-02), kẹp 3 đến 120, nil lấy secondsPerImage; video bỏ qua */ }
    public static func build(title: String, entries: [Entry], options: Options, canvas: CanvasSize) -> (Presentation, [BuildWarning])
    public static func isLoop(_ presentation: Presentation) -> Bool      // mọi trang bật đều có autoAdvance và trang cuối quay về đầu
}
```

- Giá trị lạ của `atPlannedStart` (do bản mới hơn ghi) giải mã thành `nil`, không làm hỏng mục; có test. Không tăng `schemaVersion` (thay đổi cộng thêm, cùng quy ước với TD.4); ghi vào `docs/dinh-dang-tep.md`.
- `ShowController.tick`: khi mục đang chiếu có `atPlannedStart` và đồng hồ vừa **vượt qua** `plannedStart` của chương trình trong lần `tick` này (so mốc trước và mốc sau, không so "đã qua"), thực hiện hành vi đúng **một lần**; ghi vào `ShowState` một dấu đã xử lý cho (chương trình, mục, ngày) để không lặp, và đưa dấu đó vào `ShowSnapshot`. Đồng hồ nhảy (máy ngủ rồi thức sau giờ bắt đầu): coi như đã qua, **không** thực hiện, chỉ hiện cảnh báo.
- Giờ bắt đầu tính theo múi giờ của máy và ngày của chương trình; chương trình của ngày khác hôm nay thì bỏ qua hành vi (chiếu thử hôm trước không bị nhảy mục).
- `goNext` đi qua đường `send` nội bộ như lệnh bấm tay (cùng kiểm Khoá, Đóng băng); nếu Đóng băng đang bật thì hoãn tới khi bỏ đóng băng, tối đa 60 giây rồi bỏ.
- Thêm trường hợp có vòng và giờ bắt đầu sát hiện tại vào bộ thử lệnh ngẫu nhiên của TR.1.
- Test: dựng vòng từ 0, 1, 50 media; video không có thời lượng; trang cuối quay về đầu; ba hành vi tới giờ, mỗi cái đúng một lần; bấm tay trước giờ thì tới giờ không làm gì (đã rời mục); chương trình khác ngày; đồng hồ nhảy; đóng băng đúng lúc tới giờ; khứ hồi tệp có và không có trường mới; ảnh chụp cảnh hiện có không đổi; độ phủ `CoreModel/Show` không dưới 90.
- `docs/thuat-ngu.md`: "Vòng trước giờ nhóm | `PreServiceLoop`". `.changes/td6-loi-vong-truoc-gio-nhom.md` (`minor`).

## 4. PR 2 (Mac): giao diện (mẫu đã được Phuoc duyệt 2026-12-02, "Đồng ý 5")

**Quyết định của Phuoc khi duyệt mẫu** (`design/README.md` mục TD.7 và TD.6): tới giờ nhóm chỉ hiện cảnh báo vàng nhẹ ở màn điều khiển, không có tiếng chuông; mỗi ảnh mặc định 8 giây **và chỉnh riêng được từng ảnh** (ô số giây ở mỗi dòng của hộp thoại, sửa được cả sau khi tạo, ở bảng thuộc tính của trang). Hệ quả cho lõi: `PreServiceLoop.Entry` cần thêm `holdSeconds: Double?` (nil dùng số giây chung, kẹp 3 đến 120); thêm trong PR 2 cùng test, không đổi định dạng tệp (trang đã có số giây tự sang trang của TD.4).

Mẫu cần có trước khi code (một PR mẫu nhỏ, Sonnet 5.5): hộp thoại "Tạo Vòng trước giờ nhóm" (danh sách media kéo đổi thứ tự, số giây mỗi ảnh, công tắc đồng hồ, lựa chọn "Khi tới giờ"), dấu vòng trên mục chương trình, cảnh báo "Đã tới giờ nhóm".

- Tạo vòng từ khung Media (chọn nhiều rồi bấm chuột phải) và từ nút "Thêm mục" của chương trình.
- Mục vòng trong chương trình có dấu riêng và dòng phụ "Lặp 6 trang · tới 09:00 thì chờ bấm".
- Khi vòng đang chạy: vòng đếm trên thẻ trang (đã có từ TD.4 PR 2), thời gian còn lại tới giờ nhóm ở đầu cột chương trình.
- Sửa vòng: mở như một bộ trình chiếu thường; đổi lựa chọn "Khi tới giờ" ở bảng thuộc tính của mục.
- Kiểm tra trước buổi nhóm (TD.8): thêm một phát hiện khi vòng có media thiếu hoặc chương trình có vòng mà không có giờ bắt đầu.

### Danh sách thử tay trên Mac

1. Chọn 3 ảnh và 1 video, tạo vòng với 5 giây mỗi ảnh: vòng lặp đều, video chạy hết mới sang.
2. Đặt giờ bắt đầu sau 2 phút, bật đồng hồ: đếm ngược đúng, tới 00:00 thì có cảnh báo "Đã tới giờ nhóm", vòng vẫn chạy.
3. Đổi sang "Sang mục kế", đặt lại giờ: tới giờ thì mục kế lên, nhạc mờ dần.
4. Đang lặp, bấm một bài hát: vòng dừng, tới giờ không có gì tự nhảy.
5. Xoá một ảnh của vòng khỏi thư viện: vòng vẫn quay, có cảnh báo, không khựng.
6. Buộc thoát khi đang lặp, mở lại: đúng trang, tạm dừng, có nút chạy tiếp.
7. Gập máy qua giờ bắt đầu rồi mở: không tự sang mục, chỉ có cảnh báo.
8. Bật Đóng băng trước giờ 10 giây, tắt sau giờ 10 giây với "Sang mục kế": sang mục đúng một lần khi bỏ đóng băng.

**Cập nhật 2026-12-02 (T1.19):** video trong vòng sẽ sang trang theo tín hiệu "video đã hết" thật (`autoAdvance(…, onMediaEnd: true)`), thời lượng ghi trong thư viện chỉ còn là trần chờ; video dài hơn 10 phút chạy đủ, tệp hỏng qua sau 8 giây. Xem `plans/giai-doan-1b/T1.19-khi-phat-het.md` mục 4.1.

## 5. Không làm trong task này

Hẹn lịch theo ngày trong tuần, chạy vòng song song ra màn sảnh riêng (máy con, giai đoạn 2b), hiệu ứng chuyển riêng cho vòng (dùng hiệu ứng của mẫu trang), nhập vòng từ ProPresenter, danh sách phát nhạc riêng cho vòng (dùng hàng đợi nhạc của T1.18).
