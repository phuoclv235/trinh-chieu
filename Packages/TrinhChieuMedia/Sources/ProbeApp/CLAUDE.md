# ProbeApp: bản thử Metal (T0.4)

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** riêng `app.trinhchieu.ProbeApp`.

## Việc

Công cụ đo dựng hình dưới tải, không nằm trong ứng dụng.

## Kiểu chính

`ProbeController`, `ProbeRenderer`, `ProbeFrameLoop`

## Tệp nguy hiểm

Không.

## Test

Chạy tay trên Mac.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Console.swift` | `Console`: Ghi ra terminal cho công cụ dòng lệnh (bản thử không có giao diện để hiện thông báo). |
| `KeeperWindow.swift` | `KeeperWindow`, `KeeperRenderer`: Cửa sổ nhỏ "giữ nhịp" trên một màn không phải đầu ra (giống lớp xem trước của giao diện điều khiển): cửa sổ thường, không che màn, có `CAMetalLayer` và `FrameLoop` riêng, vẽ nội dung đổi mỗi khung. |
| `LoadStats.swift` | `LoadStats`: Số đo bổ sung của T0.6 cho một đầu ra: khung rớt tính được cả khi vẽ theo nhu cầu, các lần khựng, trễ của khung đầu tiên sau lúc nghỉ, số lần hồi phục. |
| `ProbeController.swift` | `ProbeController`, `ProbeError`: Điều phối một lần thử: chuẩn bị media, mở đầu ra, đổi chữ định kỳ, đo, ghi báo cáo. |
| `ProbeFrameLoop.swift` | `FrameDemand`, `ProbeFrameRenderer`, `ProbeLoopConfig`, `ProbeFrameLoop`: Vòng vẽ thử nghiệm của T0.6 (chỉ ở ProbeApp, không đưa vào RenderEngine). |
| `ProbeMedia.swift` | `ProbeMedia`: Tạo media mẫu cho bản thử: video nền chuyển màu chậm có vạch quét (để mắt thấy giật), và logo. |
| `ProbeOptions.swift` | `ProbeOptions`: Tham số dòng lệnh của bản thử. |
| `ProbeRenderer.swift` | `ProbeScene`, `ProbeLayout`, `ProbeRenderer`: Vẽ cảnh thử cho một đầu ra. |
| `ProbeReport.swift` | `ScreenDescription`, `LoadRun`, `ProbeReport`: Dựng báo cáo Markdown từ số đo, đối chiếu với tiêu chí nghiệm thu của T0.4 và T0.6. |
| `ProbeVideo.swift` | `ProbeVideoSource`, `ProbeVideoTap`: Nguồn video của bản thử T0.6. |
| `ProcessSampler.swift` | `ProcessSampler`, `ThermalName`, `SystemInfo`: Lấy mẫu CPU và bộ nhớ của tiến trình mỗi giây. |
| `ViewLinkLoop.swift` | `ProbeLoop`, `FrameLoop` (mở rộng), `ViewLinkLoop`: Biến thể chỉ để so sánh (không đưa vào RenderEngine): `CADisplayLink` của NSView chạy trên luồng chính, lấy drawable bằng `CAMetalLayer.nextDrawable()` thay vì `CAMetalDisplayLink`. |
| `main.swift` | Bản thử Metal (T0.4): chữ tiếng Việt, logo và hai video ra tối đa hai màn, đo khung rớt, GPU, độ trễ. |

<!-- /ban-do:tep -->
