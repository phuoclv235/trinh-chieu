# SpeechProbe: công cụ đo nhận dạng giọng nói

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống.

## Việc

Đo các dịch vụ nhận dạng và dịch (TP.0) từ dòng lệnh.

## Kiểu chính

`SpeechProbeTool`, `StreamRunner`

## Tệp nguy hiểm

Không.

## Test

Chạy tay trên Mac.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ProbeOptions.swift` | `ProbeOptions`: Tham số dòng lệnh của công cụ đo phiên dịch (TP.0). |
| `ProbeSystem.swift` | `Console`, `Keychain`, `AudioLoader`, `ProbeClock`, `ClaudeTranslator`: Ghi ra terminal. |
| `SpeechProbe.swift` | `SpeechProbeTool`, `SonioxBox`: Bộ đọc Soniox có trạng thái |
| `StreamRunner.swift` | `EventRecorder`, `MessageParser`, `Frame`, `StreamRunner`, `ReceiveState`: Một kết nối WebSocket gửi âm thanh theo nhịp thời gian thật. |

<!-- /ban-do:tep -->
