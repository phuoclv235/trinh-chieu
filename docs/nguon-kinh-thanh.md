# Nguồn bản dịch Kinh Thánh

Ghi nguồn, giấy phép và mã băm của mọi tệp Kinh Thánh trước khi nhập hoặc đóng gói. **Chỉ đóng gói vào ứng dụng khi Phuoc đã duyệt dòng tương ứng.** Không đưa tệp bản dịch vào repo, kể cả thư mục test (test dùng dữ liệu tự tạo trong `Tests/ImportersTests/Fixtures/Bible/`, không phải chữ của bản dịch thật nào).

| Mã | Bản dịch | Nguồn đề xuất | Định dạng | Giấy phép | SHA-256 tệp | Trạng thái |
| --- | --- | --- | --- | --- | --- | --- |
| `vi1925` | Bản Truyền Thống 1925 (eBible.org ghi là "Vietnamese 1934", mã `vie1934`) | eBible.org: trang chi tiết `https://ebible.org/details.php?id=vie1934`, trang bản quyền `https://ebible.org/vie1934/copyright.htm`; tệp USFM `vie1934_usfm.zip` (1.518.384 byte, sửa lần cuối 30/10/2026) | USFM, mỗi sách một tệp (bộ nhập `USFMImporter` gộp nhiều tệp) | **Phạm vi công cộng, đã xác minh 2026-12-01.** Trang bản quyền ghi: "Public Domain". Dịch giả William Cadman, Hội Truyền Giáo Phúc Âm Liên Hiệp (C&MA); Tân Ước in 1923, Cựu Ước 1925; Tân Ước vào phạm vi công cộng từ 01/01/2019, Cựu Ước từ 01/01/2021 | `c4f34e28d0612776a53272f0ef735b9b0d3b7d47f584cfd2fbcb9cdd8386908b` | Đã nhập vào thư viện trên Mac của Phuoc (T1.12): 66 sách, 31.102 câu, 0 cảnh báo. Chờ Phuoc duyệt đóng gói |
| `vi2010` | Bản Hiệu Đính 2010 | Tệp Phuoc tự có | Chờ Phuoc cho biết | Còn bản quyền: `meta.license` = "Chỉ dùng nội bộ, chưa có giấy phép phân phối" (`BibleLicense.internalUseOnly`). Không đóng gói, không đưa vào repo | Không ghi | Chờ Phuoc gửi định dạng tệp |

## Cách xác minh và nhập Bản Truyền Thống 1925 (làm trên Mac của Phuoc)

1. Mở trang bản quyền ở trên, chụp hoặc chép nguyên văn dòng giấy phép vào cột "Giấy phép".
2. Tải `vie1934_usfm.zip`, ghi `shasum -a 256 vie1934_usfm.zip` vào cột SHA-256.
3. Nhập bằng `BibleImportRegistry.standard.importBible(files:)` với mọi tệp `.usfm` trong gói, rồi gọi `bookNameDifferences()` để đối chiếu tên 66 sách với danh mục `books-vi.json` (việc T1.2 để lại). Sửa `books-vi.json` nếu tên trong tệp đúng chính tả 1925 hơn.
4. Dừng, gửi Phuoc kết quả trước khi đóng gói vào ứng dụng.

## Kết quả nhập `vi1925` (T1.12, 2026-12-01)

- Nhập bằng `BibleImportRegistry.standard.importBible(files:)` với 66 tệp `.usfm` trong gói (bỏ `copr.htm`, `keys.asc`, `signature.txt.asc`, `dejavuserif.css`): 66 sách, 31.102 câu, 0 cảnh báo. Giăng 3:16 khớp bản in.
- `bookNameDifferences()` báo 55 sách khác tên. Nguyên nhân: bộ nhập ưu tiên `\toc2` (theo quy ước USFM là tên **ngắn**: "Gi", "Sáng", "I Sam"), và tên trong tệp của eBible là tên **hiện đại** ("Giáo huấn" cho Truyền-đạo, "Tình ca" cho Nhã-ca, "Sứ đồ", "La-mã") chứ không phải chính tả 1925. Vì vậy **không sửa** `books-vi.json`: danh mục chuẩn đúng chính tả 1925 hơn tệp.
- Khi ghi vào thư viện, tên sách lấy từ danh mục chuẩn (`BookCatalog.standard`), không lấy từ tệp. Nhập qua ứng dụng (Cài đặt, Thư viện) hiện vẫn lấy tên `\toc2` của tệp; đã ghi vào `plans/feedback-queue.md`.
- Tệp tải về giữ ở `~/TrinhChieuDo/kinh-thanh/` trên Mac của Phuoc, không đưa vào repo.
