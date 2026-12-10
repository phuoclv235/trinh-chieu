# Icon ứng dụng

Ba hướng đề xuất ngày 2026-12-10 (bảng `so-sanh-3-huong.png`):

| Hướng | Tệp | Ý |
| --- | --- | --- |
| A. Khung sáng (**Phuoc chọn 2026-12-10**) | `a-khung-sang.svg`, bản cỡ nhỏ `a-khung-sang-nho.svg` | Màn LED bốn ô sáng cam đất, khe tối giữa các ô thành thập tự kín đáo, ánh hắt sàn sân khấu |
| B. Xem trước → Lên màn | `b-xem-truoc-len-man.svg` | Khung viền là Xem trước, khung cam đất là Lên màn |
| C. Bàn trộn | `c-ban-tron.svg` | Ba cần gạt, cần giữa sáng cam đất |

Lưới theo icon macOS: thân hình vuông bo kiểu siêu elip 824 × 824 giữa khung 1024, có bóng đổ. Cỡ 16 và 32 điểm (≤ 64 px) dùng bản nhỏ: ô to hơn, khe rộng hơn, bỏ ánh hắt sàn để thập tự còn đọc được.

## Tạo lại

```sh
python3 design/app-icon/tools/tao-svg.py <thư-mục-svg>
cd <thư-mục-chứa-svg/> && node design/app-icon/tools/xuat-appiconset.cjs App/TrinhChieu/Assets.xcassets/AppIcon.appiconset
```

`xuat-appiconset.cjs` đọc `svg/` ở thư mục hiện tại, dựng bằng Chromium của Playwright, ghi đủ 10 tệp PNG và `Contents.json`.
