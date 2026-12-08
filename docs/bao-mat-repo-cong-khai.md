# Bảo mật khi repo công khai

Repo `phuoclv235/trinh-chieu` đang ở chế độ công khai. Tệp này ghi kết quả rà soát rò rỉ thông tin và quy tắc giữ an toàn cho mọi PR sau. Rà soát lần đầu: 2026-12-08 (Phuoc yêu cầu: "App này đang ở trạng thái Public github, hãy đảm bảo không có thông tin nào bị rò rỉ mất an toàn").

## 1. Kết quả rà soát 2026-12-08

Phạm vi: mã hiện tại trên `main` và **toàn bộ lịch sử** (673 commit, 36 nhánh), kể cả tệp đã xoá.

| Hạng mục | Kết quả |
| --- | --- |
| Khoá API (Anthropic, Gemini, OpenAI, AWS, GitHub, Slack), khoá riêng, JWT | Không có. Chỉ có khoá giả `sk-ant-test-0000-KHOA-GIA` trong test |
| Tệp nhạy cảm (`.env`, `.p12`, `.pem`, hồ sơ cấp phép, `Signing.xcconfig`, cơ sở dữ liệu, `.tccfg`) | Chưa từng được đưa vào repo. `App/Signing.xcconfig` nằm trong `.gitignore`; mẫu dùng mã nhóm giả `ABCDE12345` |
| Mã nhóm Apple Developer thật | Không có trong repo |
| Lưu khoá trong ứng dụng | Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`), không ghi ra tệp, nhật ký hay thông báo lỗi. Tệp `.tccfg` mã hoá bằng mật khẩu (PBKDF2 600.000 vòng) |
| Khoá Gemini trong địa chỉ WebSocket | Đúng cách tài liệu Google chỉ; địa chỉ không bao giờ được in ra nhật ký, lỗi kết nối bị nuốt không kèm địa chỉ |
| Địa chỉ IP, số điện thoại, tên người, địa chỉ | Chỉ là dữ liệu mẫu trong test và mẫu HTML (`192.168.1.20`, `0123456789`, "Mục sư Trần Minh Đức"…) |
| Ảnh chụp trong `design/` và `docs/anh-nghiem-thu/` | Không lộ khoá hay thông tin riêng |
| Liên kết claude.ai trong tài liệu | Đều ở chế độ riêng tư, chỉ chủ tài khoản mở được |
| Bản Kinh Thánh còn bản quyền (Hiệu Đính 2010) | Không có trong repo; chỉ có bản 1925 và KJV (phạm vi công cộng) |
| GitHub: quét bí mật và chặn khi đẩy | Đang bật |
| **Email công việc trong siêu dữ liệu commit** | **Có**: 47 commit tác giả `BerechiahLe` dùng email công việc thay cho email ẩn của GitHub. Xem mục 3 |
| Quyền mã thông báo CI | Trước đây không khai báo. Đã đặt `permissions: contents: read` cho cả ba workflow |

Thông tin vận hành ít nhạy cảm vẫn để công khai vì cần cho các thread làm việc: loại máy, đường dẫn thư mục dự án trên máy Mac, đường dẫn NAS mẫu, lịch buổi nhóm. Không thứ nào trong đó cho phép truy cập vào máy hay tài khoản.

## 2. Quy tắc cho mọi PR (bắt buộc)

- Không bao giờ đưa khoá API, mật khẩu, mã thông báo, chứng chỉ, mã nhóm Apple thật, tệp `.tccfg` thật, bản ghi âm buổi nhóm hay tệp nhật ký phiên dịch thật vào repo, kể cả trong test, tài liệu, ảnh chụp hay nội dung PR.
- Khoá trong test dùng giá trị giả có chữ `GIA` hoặc `test` (ví dụ `sk-ant-test-0000-KHOA-GIA`).
- Ảnh chụp màn hình thật trước khi đưa vào repo: kiểm không có ô khoá API đang hiện, tên người tham dự Zoom, mã phòng họp, mật khẩu Wi-Fi.
- Thông tin thật về người trong Hội Thánh (tên, số điện thoại, địa chỉ) không đưa vào dữ liệu mẫu; dùng tên giả.
- Tài liệu có bản quyền (Bản Hiệu Đính 2010, lời bài hát còn bản quyền) không đưa vào repo.
- Workflow mới phải khai báo `permissions` tối thiểu và không dùng `pull_request_target`.
- Commit từ máy Mac dùng email ẩn `54806266+phuoclv235@users.noreply.github.com`.

## 3. Email trong lịch sử commit

Email đã nằm trong 47 commit công khai. Muốn xoá hẳn phải viết lại lịch sử `main` (đẩy đè), làm hỏng mọi nhánh và bản sao đang có, và GitHub vẫn giữ commit cũ trong các PR đã đóng cho tới khi bộ phận hỗ trợ dọn. Khuyến nghị: không viết lại lịch sử; đổi email cho commit mới và bật chặn đẩy lộ email (mục 4).

## 4. Cài đặt GitHub nên bật (Phuoc làm trên web)

- github.com/settings/emails: bật "Keep my email addresses private" và "Block command line pushes that expose my email".
- Settings › Code security: bật Dependabot alerts, Secret scanning cho mẫu không thuộc nhà cung cấp (non-provider patterns), Private vulnerability reporting.
- Settings › Actions › General: "Workflow permissions" chọn "Read repository contents"; "Fork pull request workflows from outside collaborators" chọn "Require approval for all outside collaborators".
- Settings › Branches: bảo vệ nhánh `main` (cấm đẩy đè, cấm xoá).
