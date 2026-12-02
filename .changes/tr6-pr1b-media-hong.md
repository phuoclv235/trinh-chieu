patch
Thêm test bộ tệp hỏng cho media (TR.6 PR 1b, chạy trên CI macOS): ảnh, video, âm thanh, PDF hỏng, cụt, đổi đuôi, khai báo kích thước cực lớn, đường dẫn lạ qua `MediaProbe`, `PDFImporter`, `ImageLoader`, dựng cảnh và bộ phát video trực tiếp; mỗi tệp phải xong trong 5 giây, chữ vẫn vẽ, video tốt chạy cùng lúc không bị ảnh hưởng, không để lại luồng treo.
