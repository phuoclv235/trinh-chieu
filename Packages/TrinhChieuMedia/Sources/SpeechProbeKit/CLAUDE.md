# SpeechProbeKit: phần thuần của công cụ đo giọng nói

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký.

## Việc

Giao thức các dịch vụ nhận dạng, chấm điểm bản chép lời, giá dịch.

## Kiểu chính

`ErrorRate`, `ProbeTranslator`, `SonioxProtocol`

## Tệp nguy hiểm

Không.

## Test

`Packages/TrinhChieuMedia/Tests/SpeechProbeKitTests/`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ProbeAudio.swift` | `ProbeAudio`, `SpeechActivity`: Âm thanh đã đổi về 16 kHz, một kênh, PCM 16 bit có dấu, little-endian: dạng mọi dịch vụ đều nhận. |
| `ProbeModels.swift` | `ASRVendor`, `TranslationMode`, `ProbeLanguage`, `ProbeEvent`, `ProbeError`: Dịch vụ nhận dạng giọng nói thử trong TP.0. |
| `ProbeReport.swift` | `ProbeRunInfo`, `ProbeSummary`: Thông tin một lần đo, ghi đầu báo cáo. |
| `ProbeTranslation.swift` | `TokenUsage`, `TranslatorPrice`, `TranslatorReply`, `ProbeTranslator`, `ClaudeMessages`, `TranslationRecord`, ...: Số token một lần gọi mô hình dịch. |
| `TranscriptScoring.swift` | `ScoringText`, `ErrorRate`, `TermRecall`, `LatencySummary`: Chuẩn hoá chữ để chấm |
| `VendorProtocols.swift` | `RecognizerConfig`, `ParseOutput`, `SonioxProtocol`, `DeepgramProtocol`, `SpeechmaticsProtocol`, `GeminiProtocol`: Cấu hình một lần nhận dạng. |

<!-- /ban-do:tep -->
