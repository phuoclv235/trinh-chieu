# TZ.17 Cầu nối tự vào phòng Zoom bằng tài khoản (ZAK)

Phuoc hỏi 2026-12-11: "làm sao để tự vào zoom được cấp quyền mà không cần chủ phòng thao tác", rồi chọn **A** ("Làm A"): Cầu nối "Oneway Studio" vào phòng bằng chính tài khoản Zoom của Hội Thánh (mã ZAK).

## 1. Mục tiêu

- Oneway Studio vào phòng **không cần chủ phòng bấm Cho vào** (phòng chờ vẫn bật để chặn người lạ).
- Oneway Studio **tự có quyền nhận hình** (quyền ghi cục bộ) không cần ai bấm.
- Lỗi đăng nhập, mạng, ZAK hết hạn không bao giờ chặn lần vào phòng: lùi về vào như khách như trước, báo nhẹ.

## 2. Cách làm

1. **Đăng nhập một lần** ở lớp nổi Phòng Zoom, dòng "Tài khoản Zoom", nút "Đăng nhập Zoom": Hệ thống mở trang đăng nhập Zoom trong trình duyệt mặc định (OAuth cấp người dùng, PKCE S256, `state` ngẫu nhiên), nghe trả về ở `http://127.0.0.1:47823/zoom/callback` (cổng cố định, chỉ nghe trên máy này; bản 0.9.8 dùng cổng ngẫu nhiên và Zoom báo "Invalid redirect" 4700 vì Zoom so địa chỉ nguyên văn, kể cả cổng), đổi mã lấy mã truy cập bằng Client ID và Client Secret đã có (cùng ứng dụng General với Meeting SDK).
2. Mã làm mới cất ở Keychain, tên `zoom-oauth-refresh`, **gắn với máy**: không xuất ra `.tccfg` (Zoom đổi mã làm mới sau mỗi lần dùng, hai máy dùng chung sẽ làm hỏng nhau). Tên, email tài khoản lưu ở cài đặt máy chỉ để hiện.
3. **Trước mỗi lần vào phòng** (kể cả nối lại), `ZoomAccount.zakForJoin()` làm mới mã truy cập khi cần và gọi `GET https://api.zoom.us/v2/users/me/zak` (quyền `user:read:zak`; đường cũ `/users/me/token?type=zak` đòi quyền rộng hơn, bản 0.9.11 bị báo thiếu quyền), thời hạn 8 giây. ZAK sống khoảng 5 phút nên chỉ dùng lại trong 60 giây. Lời gọi song song dùng chung một lần lấy (mã làm mới chỉ dùng được một lần).
4. Lệnh `join` gửi Cầu nối thêm trường `zak`; Cầu nối đặt `ZoomSDKJoinMeetingElements.zak` (vẫn `ZoomSDKUserType_WithoutLogin`, vai 0 trong JWT).
5. **Zoom từ chối ZAK** (lỗi không phải do phòng: không phải sai mật khẩu, không có phòng, phòng đã kết thúc, SDK cũ): Cầu nối vào lại ngay một lần không ZAK và gửi tin `{"ev":"zak","state":"rejected"}`; Hệ thống hiện "Zoom từ chối, lần này vào như khách".
6. Mã làm mới hết hạn (`invalid_grant`, ví dụ đổi mật khẩu Zoom hoặc "Đăng xuất khỏi mọi thiết bị"): Hệ thống quên phiên, dòng Tài khoản Zoom về "Chưa đăng nhập" và báo đăng nhập lại.

## 3. Phuoc cần làm một lần

Trên Zoom Marketplace, ứng dụng General đã đăng ký cho Meeting SDK:

1. **Redirect URL for OAuth** và **OAuth Allow List**: đúng nguyên văn `https://phuoclv235.github.io/trinh-chieu/zoom/callback.html`. Zoom không nhận `http://127.0.0.1` (bản 0.9.10 vẫn bị "Invalid redirect URL" dù địa chỉ gửi đã đúng cổng 47823), nên Zoom trả mã về trang https tĩnh `docs/zoom/callback.html` (GitHub Pages của repo, nguồn `main` › `/docs`), trang chuyển ngay sang `http://127.0.0.1:47823/zoom/callback` trên chính máy đó. Mã một lần đi qua trang không dùng được nếu thiếu Client Secret và mã PKCE. Cần bật GitHub Pages một lần (Settings › Pages › Deploy from a branch › `main` / `/docs`).
2. **Scopes**: thêm quyền lấy ZAK (tìm "zak": `user:read:zak`, tên cũ `user_zak:read`). Nên thêm `user:read:user` để Hệ thống hiện tên tài khoản (không bắt buộc).
3. Trên zoom.us › Settings › Meeting:
   - **Waiting Room › Edit Options**: chọn cho "Users in your account" (người trong tài khoản) vào thẳng, không qua phòng chờ.
   - **Local recording**: bật tự duyệt quyền ghi cục bộ cho người trong tài khoản ("Auto approve permission requests" cho người trong tài khoản), để Oneway Studio tự có quyền nhận hình.
4. Trong Hệ thống: Phòng Zoom › Tài khoản Zoom › Đăng nhập Zoom.

**Nên dùng tài khoản nào:** khuyến nghị tạo một người dùng riêng "Oneway Studio" trong tài khoản Zoom của Hội Thánh (loại Basic, thường không tốn phí) và đăng nhập Hệ thống bằng người đó.

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| Người dùng riêng "Oneway Studio" (khuyến nghị) | Không đụng phiên Zoom của chủ phòng trên máy quản lý; tên trong phòng rõ ràng; thu hồi riêng được | Phải tạo thêm một người dùng (một lần) |
| Dùng chính tài khoản chủ phòng | Không phải tạo gì thêm; nếu chủ phòng chưa vào, Cầu nối có thể nhận quyền chủ phòng | Cùng một người dùng ở hai máy trong một phòng: chưa thử, Zoom có thể đẩy một bên ra. Phải thử trước buổi nhóm |

## 4. Độ bền (theo `plans/do-ben/README.md` mục 5)

- Mọi lời gọi mạng có thời hạn (6 giây mỗi yêu cầu, 8 giây cả lần lấy ZAK), lỗi không ném, không chặn luồng chính; Keychain đọc ở nền như cũ.
- Thiếu hay lỗi ZAK chỉ làm Cầu nối vào như khách; hình, tiếng, phần còn lại của Hệ thống không bị ảnh hưởng.
- Máy chủ vòng lặp chỉ nghe trên `127.0.0.1`, đóng ngay sau lần trả về hoặc sau 5 phút.
- Không ghi mã truy cập, mã làm mới, ZAK ra nhật ký hay tệp.

## 5. Phạm vi mã

- Lõi (`CoreModel/Zoom/ZoomOAuth.swift`, test Linux): dựng địa chỉ đăng nhập, đọc trả về, thân yêu cầu, đọc câu trả lời mã truy cập, ZAK, hồ sơ; đệm ZAK.
- App: `Zoom/ZoomAccount.swift` (đăng nhập, Keychain, lấy ZAK, máy chủ vòng lặp), `ZoomBridgeClient` thêm `zak`, `ZoomMeetingController.account`, dòng Tài khoản Zoom trong `ZoomRoomsPopover`, `.tccfg` bỏ mã làm mới.
- Cầu nối (Kit): `ZBEngine.m` nhận `zak`, vào lại không ZAK khi bị từ chối. **Mã Kit đổi nên phiên bản gói đổi**: trước khi phát hành phải chạy `scripts/dong-goi-zoom-bridge-kit.sh` trên Mac và đưa gói mới lên kho `trinh-chieu-zoom-kit`.

Giao diện: chỉ thêm một dòng vào lớp nổi Phòng Zoom đã duyệt (cùng kiểu dòng Cầu nối: đèn, hai dòng chữ, nút nhỏ), không có mẫu HTML riêng. Phuoc muốn đổi thì sửa sau.

## 6. Thử tay trên Mac

1. Làm 4 bước ở mục 3.
2. Mở Phòng Zoom: dòng "Tài khoản Zoom" hiện "Chưa đăng nhập…", nút "Đăng nhập Zoom".
3. Bấm Đăng nhập Zoom: trình duyệt mở trang Zoom; đăng nhập, bấm Allow; thẻ trình duyệt báo "Đã đăng nhập Zoom cho Hệ thống"; dòng hiện tên tài khoản.
4. Máy quản lý mở phòng có phòng chờ bật. Vào phòng từ Hệ thống: Oneway Studio vào thẳng, không qua phòng chờ; dòng hiện "đã vào bằng tài khoản".
5. Có người bật camera: hình về Sân khấu mà máy quản lý không phải bấm cho quyền ghi.
6. Rút mạng 20 giây giữa buổi rồi cắm lại: Cầu nối nối lại, vẫn vào thẳng.
7. Đăng xuất, vào lại phòng: Oneway Studio vào phòng chờ như trước.
8. Bấm Đăng nhập Zoom rồi đóng trình duyệt không đăng nhập, bấm Huỷ: dòng về "Chưa đăng nhập", Hệ thống không treo.
9. (Nếu dùng chính tài khoản chủ phòng) chủ phòng đã vào bằng app Zoom ở máy quản lý, Hệ thống vào bằng cùng tài khoản: ghi lại Zoom có đẩy bên nào ra không.
