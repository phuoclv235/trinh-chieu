# App/Preflight: kiểm tra trước buổi nhóm

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `app`.

## Việc

Chạy các phép kiểm của lõi `Preflight`, giải mã thử media, hiện bảng kết quả.

TM.18: dòng "Phòng phụ" (`PreflightFinding.Kind.farRoom`) lấy từ `NodeBridge.preflightFarRooms`, đi qua `PreflightExternalFinding`; chỉ có khi khoá thử `TCNodeFarRoomChecks` bật (`App/TrinhChieu/Nodes/CLAUDE.md`).

## Kiểu chính

`PreflightController`, `MediaDecodeCheck`, `PreflightPanel`, `PreflightText`

## Tệp nguy hiểm

Không.

## Test

`App/TrinhChieuTests/PreflightPanelTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `MediaDecodeCheck.swift` | `MediaDecodeCheck`: Giải mã thử media của chương trình (TD.8 PR 2, bảng mục 2 nhóm Máy): mở từng tệp ở nền, mức ưu tiên thấp, tuần tự, mỗi tệp có thời hạn 5 giây. |
| `PreflightController.swift` | `PreflightController`, `AppEnvironment` (mở rộng), `MachineFactsReader`: Kiểm tra trước buổi nhóm trên máy Mac (TD.8 PR 2, mẫu `design/service-flow.html` phần "Kiểm tra"): - tự kiểm phần Nội dung mỗi khi nạp hoặc sửa chương trình, đặt đèn cạnh tên chương trình |
| `PreflightPanel.swift` | `PreflightLamp`, `PreflightButton`, `PreflightPanel`, `PreflightGroupRow`, `PreflightCommands`: Tấm kết quả: đang kiểm, sẵn sàng, hoặc các điểm cần xem gộp theo loại, nặng nhất lên đầu. |
| `PreflightText.swift` | `PreflightText`: Câu chữ tiếng Việt cho từng loại điểm cần xem (TD.8): một dòng gộp theo loại, ngắn để đọc trong 10 giây. |
| `ProcessLoadSampler.swift` | `ProcessLoadSampler`: Đo CPU của các tiến trình khác trong một khoảng ngắn (TD.8 PR 3, "ứng dụng khác chiếm CPU trên 50%"). |

<!-- /ban-do:tep -->
