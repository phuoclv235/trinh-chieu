# Dọn tệp dựng cũ trên máy dựng

Phuoc yêu cầu 2026-12-31: "Tự động dọn các tệp dựng cũ không cần đến để trống ổ đĩa". Phuoc chọn phương án A: dọn ngay sau mỗi lần dựng, không cài tác vụ chạy nền.

Đo trên Mac Studio 31/12 (ổ 460 GB, trống 75 GB trước lần dọn đầu): DerivedData của Xcode 46 GB (28 GB thuộc các bản sao phát hành `rel-0.9.42` tới `0.9.53`), thư mục dựng và bản app chép của phiên thử 48 GB, `~/TrinhChieuDo` 41 GB (mỗi `rel-*` từ 0.9.49 có 3,6 GB `.build` của SwiftPM).

## 1. Chạy khi nào

`scripts/don-tep-dung.sh --tu-dong` chạy ở cuối `scripts/check.sh --full`, `scripts/cai-app.sh`, `scripts/phat-hanh.sh`, `scripts/run-in-applications.sh`. Nó không bao giờ làm lỗi lệnh gọi nó, không chạy trên CI (`CI` có giá trị) và tắt được bằng `TRINHCHIEU_KHONG_DON=1`.

Xem trước bằng tay: `scripts/don-tep-dung.sh` (in danh sách, không xoá). Dọn ngay: `scripts/don-tep-dung.sh --xoa`. Bỏ cả bản sao `rel-*` cũ đã sạch: `scripts/don-tep-dung.sh --xoa-ban-sao-cu` (chỉ gọi tay, Phuoc quyết).

## 2. Xoá gì, giữ gì

| Chỗ | Xoá | Giữ |
| --- | --- | --- |
| `~/TrinhChieuDo/dd-*`, `~/TrinhChieuDo/*/.dd` | Không dùng quá 3 ngày | 2 thư mục mới nhất; `dd-dev`, `ban-dung/.dd` (dùng lại để dựng nhanh) |
| `~/TrinhChieuDo/thu/` (gốc của phiên thử) | `dd-*`, `app-*.app` không dùng quá 3 ngày | 2 cái mới nhất mỗi loại |
| `~/TrinhChieuDo/rel-<bản>` | Bản cũ: chỉ `.build` (tệp dựng), mã nguồn giữ. Bỏ cả bản sao chỉ khi gọi tay `--xoa-ban-sao-cu`, và chỉ bản sạch, đã đẩy | 2 bản mới nhất theo số bản; bản có sửa tay hay commit chưa đẩy ghi "Cần xác nhận" |
| `~/TrinhChieuDo/phat-hanh/<bản>/` | Thư mục làm dở `.lam` | Gói `.dmg`, `appcast.xml`, dSYM (để lùi bản) |
| `~/TrinhChieuDo/dd/<bản sao>-<băm>` (DerivedData của `check.sh --full`, `phat-hanh.sh`, `release-local.sh`) | Mồ côi (bản sao đã xoá) hay không dùng quá 3 ngày | Của bản sao đang chạy lệnh (chỉ bỏ `.xcresult` cũ) |
| `~/Library/Developer/Xcode/DerivedData` | Không bao giờ (bộ chặn an toàn dữ liệu cấm xoá trong `~/Library`) | Thư mục `TrinhChieu-*` cũ chỉ được liệt kê để bạn tự xoá trong Finder |

Ổ trống dưới 40 GB thì 3 ngày thành 1 ngày. Thứ vừa đụng trong 6 giờ không bao giờ xoá. Đang có `xcodebuild`, `swift-build`, `swift-test` chạy thì bỏ qua cả lượt. Chỉ xoá trong `~/TrinhChieuDo` (và gốc thêm qua `TRINHCHIEU_DON_NHAP`), không theo liên kết mềm, không xoá thư mục dựng có `.git`.

Worktree mồ côi của repo (thư mục đã mất, `git worktree list` ghi `prunable`) chỉ được liệt kê kèm số commit chưa đẩy. Kịch bản không chạy `git worktree prune`: prune làm mất tên cuối cùng trỏ tới các commit đó, rồi `git gc` có thể xoá chúng (Mac Studio 31/12 có `wt-cpu` mất thư mục mà còn 5 commit chưa đẩy).

"Sạch" của bản sao `rel-*`: `git status` chỉ còn tệp trong `scripts/don-tep-dung-sinh-ra.txt` (`.DS_Store`, `._*` của Finder, dự án XcodeGen). Bản `rel-0.9.42` tới `0.9.47` trên Mac Studio có 8 "tệp đổi" chỉ là `._.DS_Store`, nên được coi là sạch.

## 3. DerivedData không còn ở ~/Library

Từ PR này `check.sh --full`, `phat-hanh.sh`, `release-local.sh` dựng với `-derivedDataPath` lấy từ `scripts/don-tep-dung.sh --thu-muc-dung`: `~/TrinhChieuDo/dd/<tên thư mục bản sao>-<8 ký tự băm đường dẫn>`, kèm tệp `.nguon` ghi đường dẫn bản sao. Lượt `--full` đầu tiên sau khi đổi dựng lại từ đầu (lâu hơn vài phút). Dựng bằng Xcode mở tay vẫn vào `~/Library`.

## 4. Quy ước cho phiên thử (Remote Control)

Phiên thử dựng bản chụp hình, bản thử tay vào `~/TrinhChieuDo/thu/dd-<PR>` và chép app thành `~/TrinhChieuDo/thu/app-<PR>.app`, không dựng trong thư mục nháp tạm của phiên (đường dẫn đổi mỗi phiên, cùng cấp với phiên khác nên kịch bản không quét chỗ đó). Gốc khác cùng kiểu thêm qua `TRINHCHIEU_DON_NHAP` (cách nhau bằng dấu hai chấm).
