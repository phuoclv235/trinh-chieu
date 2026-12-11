# TZ.16 Cài Cầu nối Zoom ngay trong app

Phuoc 2026-12-11: "sao không gộp zoombridge vào installer luôn?", chọn **phương án B** (gói Cầu nối riêng, tải một lần ngay trong app).

## 1. Vì sao không gộp vào .dmg

- Repo `phuoclv235/trinh-chieu` để **công khai**, bản cài phát hành trên GitHub Releases công khai. Gộp SDK Zoom vào là phân phối công khai SDK, trái điều khoản Zoom.
- SDK nặng 633 MB: mỗi lần tự cập nhật app (Sparkle) phải tải lại toàn bộ thay vì khoảng 30 MB.

## 2. Chỗ lưu gói: so sánh và lựa chọn

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **Kho GitHub riêng tư `phuoclv235/trinh-chieu-zoom-kit` + mã truy cập chỉ đọc (chọn, nguồn chính)** | Cài máy mới chỉ một cú bấm ở bất cứ đâu có mạng; mã truy cập đi theo tệp `.tccfg` nên nhập cấu hình xong là bấm được; bản phát hành gắn thẻ theo phiên bản nên app biết chính xác gói nào khớp; GitHub ghi sẵn SHA-256 của tệp | Phuoc tạo mã truy cập một lần (fine-grained, chỉ quyền Contents: Read trên đúng kho này); mã có hạn thì phải thay khi hết hạn |
| **Chọn tệp .zip có sẵn (chọn, dự phòng)** | Không cần mạng, không cần mã: chép từ ổ USB hoặc NAS rồi bấm "Chọn tệp gói…"; cùng các bước kiểm như nguồn chính | Phải có tệp từ máy dựng |
| Đường dẫn NAS cố định | Không cần mã | Chỉ dùng được trong mạng Hội Thánh; MacBook mang đi nơi khác là hỏng; đã có "Chọn tệp gói…" thay thế |
| Nhúng mã truy cập vào app | Không phải dán mã | Repo công khai: mã lộ trong mã nguồn hoặc tách được từ bản cài. Loại |
| Bản phát hành công khai | Đơn giản nhất | Vi phạm điều khoản Zoom. Loại |

## 3. Phiên bản gói

- Phiên bản = 12 ký tự đầu SHA-256 của thư mục `Extensions/ZoomBridge/Kit` (`scripts/zoom-kit-version.sh`). Mã Kit đổi thì phiên bản tự đổi; đổi SDK Zoom mà không sửa mã thì tăng số trong `Kit/KIT_EPOCH`.
- Hằng `ZoomBridgeKitVersion.expected` (thư mục `Shared`, biên dịch vào cả app và dịch vụ XPC) ghi phiên bản bản app cần. `scripts/check.sh --quick` báo lỗi khi mã Kit đổi mà hằng chưa ghi lại (`--write`).
- `scripts/dung-zoom-bridge-kit.sh` ghi phiên bản vào khoá `TCKitVersion` trong `Info.plist` của `ZoomBridgeHost.app`.
- Dịch vụ XPC (`KitLoader.verify`) từ chối gói ghi phiên bản khác (lỗi `kitOutdated`, trạng thái `.failed(.bridgeOutdated)`). Gói dựng trước TZ.16 không ghi phiên bản thì **vẫn cho chạy** để máy đang chạy tốt không hỏng khi cập nhật app; dòng Cầu nối hiện "Bản cũ" và mời cập nhật.
- Chỉ tải lại khi phiên bản đổi: app hỏi đúng thẻ `kit-<phiên bản>`, gói trên máy đã khớp thì nút chính ẩn trong lớp nổi Phòng Zoom.

## 4. Luồng cài (`ZoomBridgeKitInstaller`)

1. Không ở trong phòng Zoom (đang chạy thì không thay gói). Ổ còn ít nhất 2 GB.
2. Nguồn kho: `GET /repos/{kho}/releases/tags/kit-<phiên bản>` kèm mã truy cập → tìm tệp `ZoomBridgeKit-<phiên bản>.zip` → tải ở nền (URLSession, báo tiến độ 4 lần mỗi giây, Huỷ được, 60 giây không có dữ liệu là lỗi mạng; bỏ mã truy cập khi GitHub chuyển hướng sang máy chủ lưu tệp) → so SHA-256 với `digest` của GitHub.
3. Giải nén vào thư mục tạm cạnh thư mục Cầu nối bằng `ditto` (giữ liên kết framework, chữ ký), thời hạn 180 giây.
4. Gỡ cờ cách ly, kiểm `TCKitVersion` đúng phiên bản, kiểm chữ ký hợp lệ cùng Team ID với app (`KitLoader.signatureProblem`, dời sang `Shared`).
5. Đổi tên: gói cũ vào thư mục tạm, gói mới vào chỗ; bước hai lỗi thì trả gói cũ về. Xoá thư mục tạm ở nền. Thư mục tạm còn sót từ lần trước được dọn ở lần cài sau.
6. Lỗi ở bất kỳ bước nào: lời báo một dòng ở dòng Cầu nối (`ZoomBridgeKitFailure.message`), gói cũ giữ nguyên, phần trình chiếu không bị ảnh hưởng.

## 5. Giao diện

Không có mẫu HTML riêng: dòng dùng lại nguyên kiểu của dòng "Camera ảo" (`VirtualCameraRow`, mẫu `design/settings-outputs.html` đã duyệt) và nút của lớp nổi Phòng Zoom (mẫu `design/zoom-stage.html`).

- **Cài đặt › Trực tiếp › Cầu nối Zoom:** trạng thái (Đã cài, Bản cũ, Chưa cài, Cần cập nhật), nút "Cài Cầu nối Zoom" hoặc "Cập nhật Cầu nối Zoom", "Chọn tệp gói…", ô mã truy cập (khi chưa có, hoặc bấm "Đổi mã truy cập"), thanh tiến độ và Huỷ.
- **Lớp nổi Phòng Zoom:** cùng dòng đó, bản gọn, chỉ hiện khi gói thiếu, lệch bản, bản cũ, đang cài, vừa lỗi hoặc Cầu nối vừa báo thiếu gói.

## 6. Đưa gói lên kho (máy dựng)

`scripts/dong-goi-zoom-bridge-kit.sh` trên Mac có SDK và chứng chỉ Developer ID: dựng gói, kiểm Team ID, nén bằng `ditto`, tạo kho riêng tư nếu chưa có (dừng nếu kho không riêng tư), đưa lên bản phát hành `kit-<phiên bản>`. `NO_UPLOAD=1` chỉ nén ra `dist/` để chép USB. Mỗi lần mã Kit đổi (phiên bản đổi), chạy lại trước khi phát hành bản app mới.

## 7. Việc của Phuoc

- Cho phép tạo kho riêng tư `phuoclv235/trinh-chieu-zoom-kit` và chạy `scripts/dong-goi-zoom-bridge-kit.sh` lần đầu trên MacBook.
- Tạo mã truy cập fine-grained (GitHub › Settings › Developer settings › Fine-grained tokens): Repository access chỉ `trinh-chieu-zoom-kit`, quyền **Contents: Read-only**. Dán vào dòng Cầu nối một lần; xuất `.tccfg` là máy khác có luôn.

## 8. Danh sách thử tay (Mac)

1. Máy chưa có gói (đổi tên tạm thư mục `~/Library/Application Support/TrinhChieu/ZoomBridge`): Cài đặt › Trực tiếp hiện "Chưa cài"; lớp nổi Phòng Zoom hiện dòng Cầu nối.
2. Chưa dán mã: nút "Cài Cầu nối Zoom" mờ, ô mã hiện. Dán mã sai, bấm cài: báo "Kho Cầu nối không nhận mã truy cập".
3. Dán mã đúng, bấm cài: thanh tiến độ chạy, số MB tăng; app vẫn chiếu, chuyển trang mượt trong lúc tải.
4. Bấm Huỷ giữa chừng: về trạng thái cũ, không còn thư mục `.ZoomBridge-tam-*` sau lần cài tiếp.
5. Cài lại tới xong: "Đã cài bản …"; vào phòng Zoom thật, Sân khấu có hình.
6. Vào phòng rồi mở Cài đặt: nút cài mờ, gợi ý "Rời phòng Zoom rồi mới cài".
7. "Chọn tệp gói…" với tệp `dist/ZoomBridgeKit-<bản>.zip` (tắt Wi-Fi): cài được.
8. Chọn một tệp .zip bất kỳ: báo "Tệp này không phải gói Cầu nối Zoom", gói cũ còn nguyên.
9. Gói dựng tay cũ (không có `TCKitVersion`): hiện "Bản cũ", Cầu nối vẫn vào phòng được.
