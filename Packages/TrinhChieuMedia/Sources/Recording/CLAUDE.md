# Recording

Mã nhật ký: `rec`

## Việc

Ghi tệp `.mov` phân mảnh (TG.1 PR 2) từ khung hình của đầu ra bề mặt `recording` và tiếng PCM 48 kHz stereo. Không quyết định khi nào ghi, đổi phần, đổi ổ: việc đó của `RecordingMachine` (CoreModel) và `RecordingController` (App). Ghi không bao giờ chặn vòng dựng hình: hàng đợi khung đầy thì bỏ khung, bộ ghi hỏng thì báo `onFailure` một lần.

## Kiểu chính

- `MovieRecorder`: mở bộ ghi AVFoundation (H.264 High hoặc HEVC, AAC 192 kb/s), phân mảnh 2 giây; `appendVideo` không chặn; `appendAudio` canh theo dòng thời gian tiếng của CoreModel (chèn tiếng im khi hụt, bỏ phần chồng); `finish(timeout:)` đóng tệp trong thời hạn.
- `MovieRecorder.Config`: đường dẫn, cài đặt ghi, có tiếng hay không.

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuMedia/Tests/RecordingTests/MovieRecorderTests.swift` (chỉ Mac): ghi 2 giây có khoảng hụt tiếng rồi đọc lại bằng `AVURLAsset`, thư mục không ghi được, chưa bắt đầu. Phần canh tiếng test trên Linux: `RecordingAudioTimelineTests`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ModuleLogger.swift` | `Logger` (mở rộng) |
| `MovieRecorder.swift` | `MovieRecorderError`, `MovieRecorder`: Ghi một tệp `.mov` phân mảnh (TG.1 PR 2): một đầu vào hình từ đầu ra bề mặt `recording`, một đầu vào tiếng AAC stereo từ ``appendAudio(_:frames:hostTime:)``. |

<!-- /ban-do:tep -->
