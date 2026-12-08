# TU.1 Tự cập nhật ứng dụng (kéo sớm một phần giai đoạn 8)

Phuoc chọn ngày 2026-12-08 ("làm cập nhật luôn"), theo phương án C coordinator đề xuất: CI macOS dựng bản Release, ký Developer ID, notarize, đưa `.dmg` lên GitHub Releases; trong ứng dụng dùng Sparkle báo "Có bản mới", bấm là cài.

## 1. Yêu cầu

1. **Không bao giờ cập nhật lúc đang trình chiếu.** Chỉ kiểm và hỏi khi không có gì đang phát: đầu ra chính không có nội dung, phiên dịch tắt, camera ảo không có phần mềm nào mở.
2. **Có đường quay về bản trước** khi bản mới có lỗi, không cần mạng.
3. **Khoá API trong Keychain giữ nguyên.** Cùng mã gói, cùng chứng chỉ Developer ID của nhóm thì bản mới đọc được khoá cũ.
4. **Phát hành chỉ khi Phuoc gõ "Deploy"** (CLAUDE.md mục 3): bản phát hành chạy bằng tay (`workflow_dispatch`), không tự chạy khi merge.
5. Repo công khai: chứng chỉ, mật khẩu, khoá notarize và khoá ký Sparkle chỉ nằm trong GitHub Secrets, không ghi vào repo, không in ra log.

## 2. Phương án đã chọn và các phương án bỏ

| Phương án | Ưu | Khuyết | Kết luận |
| --- | --- | --- | --- |
| **C. CI ký + Sparkle (chọn)** | Không cần bật Mac để phát hành; mọi bản có ghi chú thay đổi, lưu vĩnh viễn trên GitHub Releases; Sparkle là chuẩn trên Mac, kiểm chữ ký EdDSA | Phải cất 7 khoá vào GitHub Secrets một lần; mỗi lần phát hành tốn khoảng 15 phút máy macOS của CI | Chọn |
| A. Giữ `scripts/cai-app.sh` | Không tốn gì thêm | Phải mở Terminal, cần Xcode trên máy buổi nhóm, dựng 5 đến 10 phút | Giữ cho máy phát triển |
| B. Phát hành từ Mac của Phuoc | Khoá không rời Mac | Mac phải bật và có người chạy | Giữ `scripts/release-local.sh` làm đường lùi |

## 3. Thiết kế

### 3.1 Phát hành (`.github/workflows/phat-hanh.yml`, `scripts/phat-hanh.sh`)

- Kích hoạt: `workflow_dispatch` với ô `phien_ban` (ví dụ `0.9.0`). Claude chạy khi Phuoc gõ "Deploy".
- Số bản (`CFBundleVersion`) = số commit của `main` (`git rev-list --count HEAD`), luôn tăng. Phiên bản hiển thị (`CFBundleShortVersionString`) = ô `phien_ban`. Truyền vào `xcodebuild` qua `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`; repo không chứa số phiên bản thật.
- Ký **thủ công** bằng chứng chỉ "Developer ID Application" (.p12) và hai hồ sơ cấp phép Developer ID (ứng dụng và tiện ích camera, vì có quyền cài tiện ích hệ thống). Không dùng ký tự động bằng khoá API App Store Connect: diễn đàn Apple ghi nhận ký đám mây Developer ID qua khoá API chập chờn.
- Chuỗi: archive → export developer-id → notarize ứng dụng, staple → đóng `.dmg` (kèm lối tắt Applications) → ký `.dmg` → notarize `.dmg`, staple → ký EdDSA cho Sparkle bằng `sign_update` (Sparkle 2.10.1, tải và kiểm SHA-256 cố định) → viết `appcast.xml` một mục → tạo bản phát hành `v<phiên bản>` trên GitHub, đính kèm `.dmg` và `appcast.xml`.
- Ghi chú phát hành: gộp các tệp `.changes/*.md` thêm vào từ bản phát hành trước (thẻ `v*` gần nhất). Hiện trong hộp thoại Sparkle và trên trang GitHub Releases. Gộp vào `CHANGELOG.md` để sau (cần đẩy commit vào `main` từ CI).
- Khoá nằm trong keychain tạm của máy CI, xoá ở bước cuối dù lỗi. Tệp khoá tạm `umask 077`, xoá ngay sau khi dùng.

### 3.2 Trong ứng dụng (`App/TrinhChieu/Updates/`)

- Sparkle 2.10.x qua Swift Package (đã duyệt ở `docs/kien-truc.md` mục 6). Ứng dụng không sandbox nên không cần dịch vụ XPC riêng.
- Nguồn tin: `https://github.com/phuoclv235/trinh-chieu/releases/latest/download/appcast.xml`. Khoá công khai EdDSA ở `TC_SPARKLE_PUBLIC_KEY` (`App/Signing.base.xcconfig`, khoá công khai, được phép nằm trong repo).
- Chỉ bản dựng của CI (`TCUpdateChannel = release`) mới bật bộ cập nhật. Bản dựng tại máy (`cai-app.sh`, Xcode) ghi `local`: menu "Kiểm tra cập nhật…" mờ, kèm dòng giải thích, để không lẫn hai đường cài.
- Tự kiểm khi mở và mỗi 6 giờ; **không tự tải** (tránh tốn mạng khi đang họp Zoom), hộp thoại Sparkle hỏi trước khi tải và cài.
- **Cổng trình chiếu** (`UpdateGate`, hàm thuần có test): đang chiếu thì từ chối mọi lần kiểm (tự động và bấm tay) và hoãn khởi động lại để cài tới khi hết chiếu. Lưới an toàn cuối: hộp thoại "Đang chiếu. Thoát Hệ thống?" sẵn có trong `applicationShouldTerminate`.
- **Quay về bản trước** (`PreviousVersion`): ngay trước khi Sparkle cài, chép bản đang chạy vào `Application Support/TrinhChieu/Bản trước/TrinhChieu.app` (giữ một bản). Menu "Quay về bản <x>…" (đang chiếu thì mờ): xác nhận, rồi một tiến trình nhỏ chờ ứng dụng thoát, đổi tên bản hiện tại sang thùng tạm, chép bản trước vào chỗ cũ, mở lại; lỗi thì trả bản hiện tại về chỗ cũ. Mọi bản cũ còn trên GitHub Releases (menu "Mọi bản phát hành…").
- Định dạng tệp: bản mới đổi định dạng đã có chuyển đổi kèm `.bak` (CLAUDE.md mục 3). Hộp thoại quay về nhắc điều này.

### 3.3 Keychain

Khoá API nằm ở Keychain kiểu tệp (mục mật khẩu chung). Quyền đọc gắn với yêu cầu chữ ký của ứng dụng:

- Từ bản Developer ID lên bản Developer ID sau: cùng yêu cầu chữ ký, không hỏi gì.
- Lần đầu chuyển từ bản dựng tại máy (ký Apple Development) sang bản phát hành: macOS hỏi một lần cho mỗi khoá "TrinhChieu muốn dùng thông tin bí mật…". Bấm **Luôn cho phép** (nhập mật khẩu máy). Đường lùi: Xuất / Nhập cấu hình (TC.1).

## 4. Việc của Phuoc (một lần)

Theo `docs/phat-hanh.md` mục 2: cài `gh`, đăng nhập; xuất chứng chỉ Developer ID Application ra `.p12`; tạo mật khẩu ứng dụng ở account.apple.com; chạy `scripts/cai-khoa-phat-hanh.sh` (tự tìm hồ sơ cấp phép, tạo khoá Sparkle, cất mọi khoá vào GitHub Secrets bằng `gh secret set`, không in giá trị); gửi Claude dòng khoá công khai Sparkle mà script in ra.

## 5. Tiêu chí xong

1. CI `phat-hanh` chạy xanh, bản phát hành có `.dmg` đã staple và `appcast.xml`.
2. `spctl --assess` đạt cho ứng dụng trong `.dmg` trên máy chưa từng cài.
3. Từ bản N, có bản N+1: menu "Kiểm tra cập nhật…" hiện hộp thoại tiếng Việt kèm ghi chú, cài xong mở lại đúng bản N+1, khoá API còn.
4. Đang chiếu (đầu ra chính có chữ): bấm "Kiểm tra cập nhật…" báo "Đang trình chiếu…", không mở hộp thoại Sparkle.
5. "Quay về bản N" đưa ứng dụng về bản N và mở lại.

## 6. PR

- PR 1 (task này): toàn bộ phần trên, trừ khoá công khai thật (chờ Phuoc chạy script).
- PR 2 (nhỏ): điền `TC_SPARKLE_PUBLIC_KEY`, chạy phát hành thử `0.9.0` khi Phuoc gõ "Deploy".
