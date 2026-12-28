# Phát hành và tự cập nhật

Từ TU.1 (2026-12-08). Đặc tả: `plans/giai-doan-8/TU.1-tu-cap-nhat.md`.

## 1. Cách chạy

- Phát hành chỉ khi Phuoc gõ **"Deploy"** (CLAUDE.md mục 3). Số phiên bản dạng `1.2.3`, lớn hơn bản trước.
- **Đường chính từ 28/12/2026: Mac Studio** (Phuoc dặn: "Dùng máy Mac Studio chạy thế máy trên Github", vì máy macOS của GitHub nhiều lần hết chỗ, có bản phải chạy 6 lượt). Cách chạy ở mục 1a. **Dự phòng: GitHub**: Claude chạy workflow `phat-hanh` trên nhánh `main` với ô `phien_ban` (tự chạy tay: GitHub › Actions › phat-hanh › Run workflow). Dùng GitHub khi Mac Studio tắt, bận hoặc lỗi.
- **Chỉ một đường tạo thẻ `v<phiên bản>` cho mỗi bản:** trước khi chạy ở Mac Studio, kiểm không có lượt `phat-hanh` nào đang chờ hay đang chạy (đang có thì huỷ: `gh run cancel <id>`); trước khi chuyển sang GitHub, kiểm Mac Studio chưa tạo thẻ (`gh release view v<phiên bản>` báo không có).
- Khoảng 15 đến 30 phút (phần lâu nhất là hai lần notarize). Kết quả: bản phát hành `v<phiên bản>` ở trang [Releases](https://github.com/phuoclv235/trinh-chieu/releases) gồm `TrinhChieu-<phiên bản>.dmg` và `appcast.xml`.
- Máy đã cài bản phát hành kiểm bản mới mỗi lần mở app (khoảng 5 giây sau khi cửa sổ chính hiện) và mỗi 6 giờ khi app mở lâu, hoặc ngay khi bấm **TrinhChieu › Kiểm tra cập nhật…**, nhưng **chỉ khi không trình chiếu** (đầu ra chính không có nội dung, phiên dịch tắt, camera ảo không bị phần mềm họp dùng). Có bản mới thì hiện hộp hỏi; mất mạng hay kiểm không được thì im lặng. Bản đã bấm "Bỏ qua bản này" không hỏi lại.
- Lần cài đầu trên một máy: tải `.dmg` ở trang Releases, kéo TrinhChieu vào Applications (thay bản cũ). Từ đó về sau là tự cập nhật.
- Quay về bản trước: **TrinhChieu › Quay về bản …** (có sau lần cập nhật đầu). Không có mạng vẫn chạy được. Mọi bản cũ hơn: **Mọi bản phát hành…**.

- Gói có tiến trình phụ Màn chắn (TR.3) ở `Contents/Helpers/TrinhChieuCurtain.app`. `scripts/phat-hanh.sh` kiểm nó cùng nhóm ký với ứng dụng và bật Hardened Runtime trước khi notarize; lệch thì dừng. Cập nhật, `cai-app.sh` và ⌘Q đều gửi lời thoát sạch nên Màn chắn không mở lại bản đang bị thay.

Bản dựng tại máy (`scripts/cai-app.sh`, Xcode) không tự cập nhật và vẫn cập nhật bằng `cai-app.sh` như trước. Nên dùng bản phát hành trên Mac mini chạy buổi nhóm, bản dựng tại máy trên MacBook phát triển.

### 1a. Phát hành từ Mac Studio (đường chính)

Mac Studio đã có (Phuoc cài 28/12/2026): chứng chỉ Developer ID Application, hai hồ sơ cấp phép Developer ID, khoá bí mật Sparkle trong Keychain (chép từ MacBook bằng `generate_keys -x` rồi `-f`, khoá công khai trùng `TC_SPARKLE_PUBLIC_KEY` trong `App/Signing.base.xcconfig`, kiểm 28/12), hồ sơ notarize `trinhchieu-notary` (`xcrun notarytool store-credentials`), `gh` đã đăng nhập, Xcode (xcode-select còn trỏ Command Line Tools nên đặt `DEVELOPER_DIR`).

Claude chạy qua Remote Control, trong một bản sao sạch của `main` (không đụng thư mục đang làm việc, có thể đang ở nhánh khác). `<mã nhóm>` lấy từ máy, không ghi vào repo hay tin nhắn:

```
V=<phiên bản>
gh run list --workflow phat-hanh.yml --limit 3          # không lượt nào queued/in_progress
rm -rf ~/TrinhChieuDo/rel-$V && git clone --branch main https://github.com/phuoclv235/trinh-chieu ~/TrinhChieuDo/rel-$V
cd ~/TrinhChieuDo/rel-$V && scripts/zoom-kit-version.sh --check
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer TC_TEAM_ID=<mã nhóm> \
  TC_PROFILE_APP="TrinhChieu Developer ID" TC_PROFILE_CAMERA="TrinhChieu Camera Developer ID" \
  NOTARY_PROFILE=trinhchieu-notary scripts/phat-hanh.sh $V
O=~/TrinhChieuDo/phat-hanh/$V
gh release create "v$V" "$O/TrinhChieu-$V.dmg" "$O/appcast.xml" "$O/TrinhChieu-$V-dSYM.zip" \
  --title "TrinhChieu $V" --notes-file "$O/ghi-chu.md" --target "$(git rev-parse HEAD)" --latest
```

- Bản sao phải là clone đầy đủ (không `--depth`): số build lấy từ `git rev-list --count HEAD`, khớp cách CI tính.
- Lần đầu `sign_update` đọc khoá Sparkle, macOS hỏi quyền Keychain: Phuoc chọn **Luôn cho phép**.
- Kiểm sau khi tạo: trang phát hành có đủ `.dmg`, `-dSYM.zip`, `appcast.xml`; `appcast.xml` ở `releases/latest/download/` mang đúng số bản và có `edSignature`.
- Không cài bản vừa phát hành lên máy nào nếu Phuoc chưa đồng ý trực tiếp.

### Keychain lần đầu chuyển sang bản phát hành

Bản dựng tại máy ký bằng chứng chỉ Apple Development; bản phát hành ký bằng Developer ID. Lần đầu mở bản phát hành trên một máy từng dùng bản dựng tại máy, macOS hỏi một lần cho mỗi khoá API: "TrinhChieu muốn dùng thông tin bí mật…". Gõ mật khẩu máy và bấm **Luôn cho phép**. Từ đó các bản phát hành sau không hỏi nữa (cùng chứng chỉ). Nếu lỡ bấm Từ chối: mở lại Hệ thống, hoặc dùng Tệp › Nhập cấu hình… với tệp đã xuất.

## 2. Việc một lần của Phuoc: cất khoá vào GitHub Secrets

Làm trên MacBook (máy đã cài chứng chỉ Developer ID). Khoảng 15 phút. Mọi khoá đi thẳng từ máy của bạn vào GitHub Secrets, không qua Claude, không nằm trong repo (repo công khai).

**Bước 1. Cài và đăng nhập `gh`** (công cụ dòng lệnh của GitHub), nếu chưa có. Trong Terminal:

```
brew install gh
gh auth login
```

Chọn GitHub.com › HTTPS › Login with a web browser, dán mã vào trang mở ra.

**Bước 2. Xuất chứng chỉ Developer ID ra tệp .p12.**

1. Mở **Keychain Access** (Truy cập Chuỗi khoá) › chuỗi khoá **login** › thẻ **My Certificates** (Chứng chỉ của tôi).
2. Chuột phải dòng **Developer ID Application: … (E79BN6L7M2)** › **Export…** (Xuất…).
3. Định dạng **Personal Information Exchange (.p12)**, lưu ra Desktop, đặt một mật khẩu mới (ghi nhớ, dùng ở bước 5).

**Bước 3. Tạo hai hồ sơ cấp phép Developer ID** (cần vì ứng dụng cài camera ảo).

1. Vào [developer.apple.com › Profiles](https://developer.apple.com/account/resources/profiles/list), bấm **+**.
2. Mục **Distribution** chọn **Developer ID** › Continue.
3. Profile Type: **Mac**. App ID: chọn **app.trinhchieu.TrinhChieu** › Continue. Chọn chứng chỉ Developer ID Application › Continue. Tên: `TrinhChieu Developer ID` › Generate › **Download**.
4. Lặp lại cho App ID **app.trinhchieu.TrinhChieu.Camera**, tên `TrinhChieu Camera Developer ID`.
5. Chép hai tệp vừa tải vào thư mục script đọc (bấm đúp không phải lúc nào cũng chép):

```
mkdir -p ~/Library/MobileDevice/Provisioning\ Profiles
cp ~/Downloads/*.provisionprofile ~/Library/MobileDevice/Provisioning\ Profiles/
```

Nếu ô App ID không có `app.trinhchieu.TrinhChieu.Camera` (Xcode thường chỉ tạo sẵn mã của app chính): vào [Identifiers](https://developer.apple.com/account/resources/identifiers/list) › **+** › App IDs › App › Platform **macOS**, Description `TrinhChieu Camera`, Bundle ID **Explicit** `app.trinhchieu.TrinhChieu.Camera`, không bật Capability nào › Register, rồi quay lại tạo hồ sơ. App ID chính `app.trinhchieu.TrinhChieu` phải có Capability **System Extension**; nếu vừa bật thì tạo lại hồ sơ của app chính.

**Bước 4. Tạo mật khẩu ứng dụng cho notarize.** Vào [account.apple.com](https://account.apple.com) › Đăng nhập và Bảo mật › **Mật khẩu dành riêng cho ứng dụng** › tạo mới, đặt tên `TrinhChieu notarize`, chép chuỗi `xxxx-xxxx-xxxx-xxxx`.

**Bước 5. Chạy script cất khoá.** Trong Terminal, ở thư mục dự án:

```
cd /Volumes/DATA/Projects/Claude/TrinhChieu
git pull
scripts/cai-khoa-phat-hanh.sh
```

Script hỏi: tệp .p12 (kéo thả tệp vào cửa sổ Terminal), mật khẩu .p12, Apple ID, mật khẩu ứng dụng. Chữ gõ mật khẩu không hiện ra là bình thường. Script tự kiểm từng thứ, tự tìm hai hồ sơ ở bước 3, tạo khoá ký cập nhật Sparkle (lưu trong Keychain của máy, macOS có thể hỏi quyền: bấm Cho phép), rồi cất 8 khoá vào GitHub Secrets.

**Bước 6. Gửi Claude dòng cuối** script in ra, dạng `TC_SPARKLE_PUBLIC_KEY = …`. Đây là khoá công khai, gửi được. Claude điền vào repo rồi chờ bạn gõ "Deploy" để phát hành bản đầu.

Sau đó có thể xoá tệp .p12 trên Desktop.

### Danh sách GitHub Secrets

| Tên | Nội dung |
| --- | --- |
| `MACOS_CERT_P12`, `MACOS_CERT_PASSWORD` | Chứng chỉ Developer ID Application (base64) và mật khẩu tệp |
| `MACOS_PROFILE_APP`, `MACOS_PROFILE_CAMERA` | Hai hồ sơ cấp phép Developer ID (base64) |
| `APPLE_TEAM_ID` | Mã nhóm |
| `NOTARY_APPLE_ID`, `NOTARY_PASSWORD` | Apple ID và mật khẩu ứng dụng để notarize |
| `SPARKLE_ED_PRIVATE_KEY` | Khoá bí mật EdDSA ký bản cập nhật |

**Giữ khoá Sparkle.** Mất khoá bí mật Sparkle thì các máy đã cài không nhận bản mới tự động nữa (phải cài tay một lần). Khoá nằm trong Keychain của MacBook (mục "Private key for signing Sparkle updates"); Keychain iCloud hoặc bản sao lưu Time Machine giữ nó. Chứng chỉ Developer ID hết hạn (5 năm) thì gia hạn, xuất lại .p12 và chạy lại bước 5.

## 3. Đường lùi

- Mac Studio không dùng được: chạy workflow `phat-hanh` trên GitHub (mục 1). GitHub hết máy macOS ("The job was not acquired by Runner") thì lượt bị huỷ sau khoảng 15 phút; chạy lại cả lượt: `gh api -X POST repos/phuoclv235/trinh-chieu/actions/runs/<id>/rerun`.
- Cả hai cùng hỏng: chạy như mục 1a trên MacBook (có chứng chỉ, khoá Sparkle; cần lưu hồ sơ notarize trước).
- Chỉ cần một bản ký để chép sang máy khác, không tự cập nhật: `scripts/release-local.sh` như trước.
