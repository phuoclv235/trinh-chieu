# TrinhChieu: phần mềm trình chiếu chuyên nghiệp cho macOS

Đọc tệp này trước mọi việc. Quy chuẩn đầy đủ của chủ dự án nằm ở `docs/huong-dan-chung.md` và **bắt buộc đọc** các mục đánh dấu [LÕI] trước khi làm. Lời Phuoc nói trong cuộc trò chuyện > tệp này > `docs/huong-dan-chung.md` > thói quen mặc định.

## 1. Những điều không được quên

- Giao tiếp tiếng Việt, gọi chủ dự án là "bạn". Chữ trên giao diện tiếng Việt, xưng "Hệ thống" và "bạn".
- Phuoc là người Tin Lành: dùng thuật ngữ Tin Lành (Hội Thánh, buổi nhóm, Chúa Nhật, Mục sư, thánh ca). Không dùng Giáo hội, Thánh lễ, Linh mục.
- **Tra bản đồ mã trước khi đọc mã (Phuoc dặn 2026-12-15: "khi nói đến vấn đề là biết ngay phải sửa ở đâu chứ không phải đọc hết code"; "đảm bảo bản đồ không bị lỗi thời"):** gặp lỗi hay việc mới, mở `docs/ban-do-ma.md` (tra theo triệu chứng), rồi `CLAUDE.md` của module, rồi chỉ 2 đến 3 tệp được chỉ. Mỗi PR giữ bản đồ đúng theo `docs/ban-do-ma.md` mục 5 (`scripts/ban-do.py --sync`, sửa mô tả; sửa lỗi có triệu chứng mới thì thêm dòng tra). CI đỏ khi bản đồ lệch mã. Ghi log mới dùng mã module ở mục 3 của tệp đó.
- **Đọc `plans/CHECKLIST.md` ngay sau tệp này:** yêu cầu Phuoc đã nêu, thứ tự việc, tiến độ, việc đang chờ. Mỗi PR xong, mở mới hoặc đổi thứ tự task phải cập nhật tệp đó; mỗi yêu cầu mới của Phuoc chép nguyên văn kèm ngày vào mục 1 của tệp đó.
- **Với mỗi yêu cầu của Phuoc (Phuoc dặn 2026-12-01):** phân tích bối cảnh rộng và các phần liên quan, phối hợp chúng, chủ động đề xuất phương án tốt và thông minh nhất kèm ưu, khuyết, không chỉ làm đúng nguyên văn. Chưa chắc ý thì hỏi rõ.
- **Độ bền khi trình chiếu (Phuoc dặn 2026-12-01: "chạy mượt, chống treo, crash"; "play một file video bị lỗi thì app cũng ko bị treo, lỗi theo"):** mọi PR phải theo `plans/do-ben/README.md` mục 5. Tóm tắt: lỗi của một tệp, nguồn hay dịch vụ chỉ làm hỏng lớp của nó, đầu ra giữ khung cuối, cảnh báo nhẹ ở màn điều khiển; mở, giải mã, tải chạy ở nền có thời hạn; không chặn luồng chính hay vòng dựng hình; không `try!`, `fatalError`, ép mở trong mã chạy khi trình chiếu; có test với tệp hỏng, thiếu, định dạng lạ. Thiết bị ngoại vi rớt ("rớt thiết bị ngoại vi thì gắn vào chạy tiếp liền"): cắm lại là tự nhận, gắn đúng vai cũ theo định danh thiết bị và chạy tiếp, không khởi động lại; phần còn lại không bị ảnh hưởng.
- **Xem trước = LED (Phuoc hỏi 2026-12-02: "Sao không đồng bộ khung xem trước LED với LED luôn?"):** bản xem trước của một đầu ra phải hiện y như đầu ra đó. Mọi lớp vẽ lên đầu ra, kể cả lớp phủ Core Animation ngoài vòng Metal (như phụ đề hiệu ứng), phải vẽ cả lên bản xem trước (`RenderEngine.overlayHosts(for:)` trả cả lớp xem trước), và vẫn hiện khi chưa cắm màn đầu ra.
- **Repo công khai (Phuoc dặn 2026-12-08):** không đưa khoá API, mật khẩu, chứng chỉ, mã nhóm Apple thật, tệp cấu hình hay bản ghi thật, thông tin người thật của Hội Thánh vào repo, test, ảnh chụp hay nội dung PR. Quy tắc đầy đủ: `docs/bao-mat-repo-cong-khai.md` mục 2.
- **Nhật ký lỗi CI (Phuoc dặn 2026-12-16: "lưu lại log các lỗi CI và cách xử lý qua các lần để lần sau không bị lỗi CI lặp lại"; "các lỗi CI khác trong tương lai cũng được cập nhật vào"):** trước khi đẩy, chạy `scripts/check.sh --quick` (container đám mây có Swift từ 16/12) và soát `docs/nhat-ky-loi-ci.md` mục 3 cho phần Linux không kiểm được. CI đỏ thì chạy `scripts/tra-loi-ci.sh <số PR>` và sửa theo mục CI-xx khớp. Lỗi chưa có trong nhật ký (trừ test hỏng đúng phần PR vừa sửa) thì thêm mục mới trong cùng PR sửa lỗi; mô tả PR ghi dòng "Lỗi CI đã gặp".
- Chỉ code khi task đã được duyệt. Kế hoạch tổng và đặc tả task nằm ở `plans/`. Không tự suy luận lại kiến trúc: nếu đặc tả thiếu hoặc mâu thuẫn, dừng và hỏi coordinator.
- Không thêm thư viện ngoài danh sách đã duyệt ở `docs/kien-truc.md` mục "Thư viện ngoài".
- **Giao diện hai thứ tiếng (Phuoc hỏi 2026-12-28: "Các chức năng mới có tự động ra bản tiếng Anh ko"; Phuoc dặn cùng ngày: "Bổ sung quy tắc luôn làm thêm bản tiếng Anh cho các chức năng bổ sung về sau"):** mọi chữ mới người điều khiển thấy phải có bản Anh trong `App/Resources/Localizable.xcstrings` ngay trong PR đó, bài Hướng dẫn mới hay sửa có bản `<mã bài>.en.md` đi kèm (`docs/guide-rules.md`), trang web cho người điều khiển (remote) thêm vào bảng `EN` của nó; `check.sh` (và CI) chạy `scripts/ngon-ngu.py --check --strict` nên thiếu bản Anh là đỏ. Giữ tiếng Việt cho LED, màn nhắc, trang hội chúng (Phuoc chọn 2026-12-24): ghi vào `scripts/ngon-ngu-giu-tieng-viet.txt` hay `// giữ tiếng Việt: <lý do>`. Cách viết: `App/TrinhChieu/CLAUDE.md` mục TQ.1.
- Thuật ngữ theo `docs/thuat-ngu.md`. Một khái niệm một tên, trong code (tên kiểu tiếng Anh theo cột "Tên trong code") và trên giao diện.
- Giao diện chỉ được code sau khi mẫu HTML ở `design/` đã được Phuoc duyệt.
- **Kiểm giao diện theo bảng (Phuoc dặn 2026-12-30: "không có bị bể, không có bị lỗi viền... xô lệch... quá rối mắt... thừa thông tin... chưa theo thói quen UX"):** mọi PR đụng giao diện chụp app thật trên Mac Studio ở 1180, 1280, 1512, 1920 với dữ liệu Thường, Khó, Trống và chấm theo `docs/tieu-chi-kiem-giao-dien.md`; còn dòng Chặn không đạt thì không merge.

## 2. Phân vai model

| Việc | Model |
| --- | --- |
| Lập kế hoạch, thiết kế kiến trúc, đặc tả task, rà soát kiến trúc | Fable 5.2 |
| Viết code (mọi task trong `plans/`), CI, bảo mật | Opus 5.5 |
| Việc lặt vặt: đổi tên, tài liệu, bài hướng dẫn, chỉnh nhỏ | Sonnet 5.5 |

Tối đa 2 chuỗi code song song (xem `plans/giai-doan-0-1/README.md`).

## 3. Điều chỉnh quy chuẩn chung cho ứng dụng máy Mac (đã được Phuoc duyệt 2026-11-26)

- **Cỡ kiểm giao diện ứng dụng Mac:** cửa sổ 1180 (thêm 2026-12-28, cỡ hẹp nhất Phuoc dùng), 1280, 1512, 1920 px, chỉ giao diện tối (Phuoc bỏ giao diện sáng 2026-11-28). Bộ 390 / 820 / 1280 px chỉ áp cho remote web và trang tương tác (giai đoạn 4, 5).
- **Deploy = phát hành bản build đã ký và notarize.** Vẫn chỉ chạy khi Phuoc gõ "Deploy". Không có container hay cơ sở dữ liệu production.
- **Sao lưu:** mọi thay đổi định dạng tệp phải có bước chuyển đổi tự động (migration) và giữ bản sao tệp cũ (`.bak`) trước khi ghi đè.

## 4. Môi trường build

- Container đám mây là Linux: **không build được ứng dụng macOS**. Gói `Packages/TrinhChieuCore` là Swift thuần, build và test được trên Linux; kịch bản khởi tạo môi trường cài sẵn Swift 6.1.3 (Phuoc chọn 2026-12-16), nên chạy `scripts/check.sh --quick` trước khi đẩy.
- Build, chạy và kiểm hình thật trên Mac của Phuoc qua Remote Control (thư mục dự án trên máy Phuoc: `/Volumes/DATA/Projects/Claude/TrinhChieu`), hoặc CI macOS khi PR chuyển Ready.
- Thử tay bằng điều khiển màn hình: trước khi kéo thả hay kết luận "không nhận", kiểm danh sách cửa sổ. Cửa sổ nổi của app Claude không hiện trong ảnh chụp nhưng vẫn che và nhận mất thao tác (2026-12-27, PR 569: báo lỗi nhầm hai lần kéo thả).
- Mỗi PR đụng phần macOS phải kèm **danh sách thử tay** ngắn (5 đến 10 bước) để Phuoc kiểm trên máy thật.

## Phụ lục A. Thông tin riêng của dự án

| Mục | Giá trị |
| --- | --- |
| Tên dự án, tên hiển thị | Tên mã `TrinhChieu`; giao diện xưng "Hệ thống". Tên thương mại chưa chốt |
| Kho mã và nhánh chính | `phuoclv235/trinh-chieu`, nhánh `main` |
| Ngăn xếp công nghệ | Swift 6 (strict concurrency), SwiftUI + AppKit, Metal, AVFoundation, Core Text, SQLite (FTS5). macOS 15+, chỉ Apple Silicon |
| Production | Không có máy chủ. Phân phối ngoài App Store, ký Developer ID, notarize |
| Lệnh kiểm cục bộ | `scripts/check.sh --quick` (Linux hoặc Mac, phần lõi); `scripts/check.sh --full` (chỉ Mac: thêm build app và test media) |
| Lệnh phát hành | Chưa có (giai đoạn 8) |
| CI | GitHub Actions: `core.yml` chạy Ubuntu mỗi lần đẩy; `macos.yml` chạy macOS chỉ khi PR không còn nháp. Sổ cách ly test: `docs/so-cach-ly-test.md` |
| Màu chủ đạo, font, quy tắc giao diện | Chốt sau khi Phuoc duyệt mẫu ở task T0.3; ghi vào `docs/ui-rules.md` |
| Thiết bị Phuoc dùng để thử | Kiểm local (`scripts/check.sh --full`) từ 24/12/2026: Mac Studio (`Mac-Studio.localdomain`, repo ở `~/Documents/Claude/trinh-chieu`; `xcode-select` còn trỏ Command Line Tools thì chạy với `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`). Trước đó: MacBook Pro M1 Pro 32 GB (tối đa 2 màn ngoài). Buổi nhóm thật: Mac mini M4 base, 3 màn (màn điều khiển, LED qua bộ xử lý nhận HDMI, màn hình nhắc); máy chiếu phụ lặp màn LED bằng bộ chia HDMI |
| Bản đồ mã nguồn | `docs/ban-do-ma.md` (tra theo triệu chứng, mã nhật ký) và `CLAUDE.md` trong từng module; kiểm bằng `scripts/ban-do.py --check`. Phụ thuộc giữa target: `docs/kien-truc.md` mục 3. Graphify khi repo đã được lập chỉ mục |
| Tệp nguy hiểm | `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowCommand.swift`, `ShowState.swift`, `Packages/TrinhChieuCore/Sources/CoreModel/Document/*` (định dạng tệp), `Packages/TrinhChieuCore/Sources/CoreModel/Render/RenderScene.swift` (hợp đồng giữa lõi và lõi dựng hình), `docs/thuat-ngu.md` |
| Nơi lưu kế hoạch, mẫu, hàng đợi góp ý | `plans/CHECKLIST.md` (checklist tổng), `plans/`, `design/`, `plans/feedback-queue.md`; góp ý giao diện của Phuoc và việc còn mở: `docs/gop-y-giao-dien.md` |
| Quy ước ghi chú thay đổi | Mỗi PR thêm một tệp `.changes/<chủ-đề>.md` có dòng đầu `minor` hoặc `patch` và mô tả tiếng Việt. Không sửa `CHANGELOG.md` hay số phiên bản trong PR |
| Danh sách đề xuất chưa làm | `docs/de-xuat.md` |
