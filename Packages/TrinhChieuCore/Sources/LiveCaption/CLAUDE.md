# LiveCaption: phiên dịch trực tiếp, phần thuần

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `caption`.

## Việc

Nhận dạng lời nói (Gemini Live qua WebSocket, `Audio/`), gom câu, dịch bằng Claude, ghép dòng phụ đề, gửi phụ đề lên Zoom, gợi ý câu Kinh Thánh khi nghe giảng (`Suggestion/`). Không phát lệnh trình chiếu nào.

## Kiểu chính

`CaptionSession`, `InterpretationEngine`, `GeminiLiveTranscriber`, `ClaudeTranslator`, `SentenceAssembler`, `CaptionComposer`, `TranslationPrompt`, `ZoomCaptionSender`, `ScriptureSuggester`, `HTTPTransport`

## Tệp nguy hiểm

`TranslationPrompt.swift` (lời nhắc có lưu đệm, thuật ngữ Tin Lành).

## Test

`Packages/TrinhChieuCore/Tests/LiveCaptionTests/`; phát lại bản chép lời bằng `caption-replay` (module `CaptionReplay`).

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `Audio/AudioFormatConverter.swift` | `ChannelSelection`, `AudioInputIssue`, `AudioFormatConverter`: Đổi khung PCM nhiều kênh, tần số bất kỳ, Float32 hoặc Int16 (xen kẽ kênh) ra PCM 16 kHz một kênh Int16 cho ``SpeechTranscribing/append(_:)``. |
| `Audio/GeminiLiveMessages.swift` | `GeminiLiveMessages`, `GeminiLiveEvent`, `GeminiLiveDecoder`: Thông điệp WebSocket của Gemini Live API (ai.google.dev/api/live) khi dùng làm bộ nhận dạng: chỉ lấy chữ của âm thanh vào (`inputAudioTranscription`), không lấy câu trả lời của mô hình. |
| `Audio/GeminiLiveTranscriber.swift` | `WebSocketConnection`, `WebSocketConnecting`, `URLSessionWebSocketConnector`, `URLSessionWebSocketConnection`, `TranscriberState`, `GeminiLiveTranscriber`: Bộ nhận dạng Gemini Live qua WebSocket (TP.2): gửi âm thanh 16 kHz, nhận lời nháp và đoạn chốt. |
| `Audio/LevelMeter.swift` | `AudioLevel`, `LevelMeter`: Đo mức đỉnh, RMS, kẹt đỉnh và "im lặng tuyệt đối" trên PCM 16 kHz một kênh Int16 (sau ``AudioFormatConverter``). |
| `Audio/ReconnectPolicy.swift` | `ReconnectPolicy`, `SplitMix64`, `AudioRingBuffer`: Nhịp nối lại bộ nhận dạng sau khi mất mạng hay dịch vụ đóng kết nối (TP.2): 0,5, 1, 2, 5 giây rồi mỗi 5 giây, cộng trừ ``jitter`` ngẫu nhiên có hạt giống (nhiều máy không cùng gõ cửa một lúc |
| `Audio/SpeechGate.swift` | `SpeechGate`: Phát hiện có tiếng nói theo năng lượng, có ngưỡng thích nghi theo tiếng nền (TP.2). |
| `Audio/TranscriptContinuity.swift` | `TranscriptContinuity`: Làm liền mạch chữ của Gemini Live trước lớp chốt sớm (thử thật trên Mac 2026-12-02, chế độ Hai chiều: cụm vụn, lặp "and then in English" rồi "then in English", mất đầu câu). |
| `CaptionComposer.swift` | `CaptionLayout`, `CaptionComposer`: Biến các dòng đã chốt và bản dịch thành ``CaptionFrame``. |
| `CaptionLineSplitter.swift` | `CaptionLineSplitter`: Tách một câu dài thành các dòng không vượt ngân sách ký tự. |
| `CaptionModels.swift` | `CaptionLanguage`, `TranscriptSegment`, `CaptionOrigin`, `CaptionLine`, `CaptionFrame`, `SpeechTranscribing`, ...: Ngôn ngữ của lời gốc và phụ đề. |
| `CaptionOutputPacer.swift` | `CaptionOutputPacer`: Nhịp đưa khung phụ đề ra đầu ra (TP.5): gộp các khung tới dồn dập để mỗi đầu ra đổi cảnh tối đa ``maxUpdatesPerSecond`` lần mỗi giây. |
| `CaptionRevisionTracker.swift` | `CaptionRevisionTracker`: Các dòng phụ đề gần nhất cho bảng Phiên dịch, kèm dấu "Đã sửa" (TP.4m mục 3, Phuoc duyệt 2026-12-02 "đồng ý 3"). |
| `CaptionRouting.swift` | `CaptionFrame` (mở rộng), `SameLanguagePolicy`, `CaptionPlan`, `ScriptureCandidate`, `CaptionRouting`: Khi lời gốc đã đúng ngôn ngữ đích: hiện lời gốc hay để trống. |
| `CaptionSession.swift` | `ScriptureTextProviding`, `CaptionClock`, `SystemCaptionClock`, `InterpretationMode`, `CaptionSessionConfiguration`, `CaptionSessionStats`, ...: Một lần chạy phiên dịch, từ lúc Bật tới lúc Tắt: nhận lời gốc, cho ra ``CaptionFrame`` cho mọi ngôn ngữ đích. |
| `ClaudeTranslator.swift` | `ClaudeTranslatorConfiguration`, `ClaudeTranslatorError`, `TranslatorHealth`, `TranslatorUsage`, `ClaudeTranslator`: Bộ dịch gọi API Messages của Anthropic (đặc tả TP.3b mục 4). |
| `DraftStabilizer.swift` | `DraftStabilizer`: Tự chốt sớm phần đã ổn định của bản nháp nhận dạng (TP.3b), để không phải chờ bộ nhận dạng chốt câu (Gemini Live chốt sau 10 đến 30 giây). |
| `EchoTranslator.swift` | `EchoTranslator`: Bộ dịch giả cho công cụ phát lại và test: trả lại chữ nguồn có gắn nhãn ngôn ngữ đích, không gọi mạng. |
| `Follow/LyricFollowEvaluation.swift` | `LyricFollowEvaluation`, `SyntheticSinging`: Chấm bộ dò theo lời hát (TA.7 mục 3.2) trên một bản chép có mốc giờ và các mốc sang trang thật của người trực. |
| `Follow/LyricFollower.swift` | `LyricFollower`, `LyricStopWords`: Bộ dò theo lời hát (TA.7): biết trước lời của bài, nghe vài từ khớp theo thứ tự để biết ban hát đã hát xong trang đang chiếu hay đã sang trang kế. |
| `Glossary.swift` | `GlossaryEntry`, `Glossary`, `GlossaryMatcher`: Bảng thuật ngữ dịch (`glossary.json` trong thư viện, `schemaVersion` 1 |
| `HTTPTransport.swift` | `SecretProviding`, `StaticSecrets`, `HTTPResponse`, `HTTPTransport`, `URLSessionTransport`: Đường gửi HTTP. |
| `InterpretationCostEstimate.swift` | `InterpretationCostEstimate`: Ước chi phí mỗi giờ phiên dịch (Cài đặt › Phiên dịch › Dịch vụ): giá nhận dạng Gemini theo bảng giá công khai (nguồn, ngày tra trong mã), tiền dịch đo từ buổi gần nhất dài từ 10 phút. |
| `InterpretationEngine.swift` | `InterpretationEngine`: Một lần Bật phiên dịch, từ tiếng vào tới khung phụ đề (TP.2, TP.4): bộ nhận dạng cho lời gốc, ``CaptionSession`` (lớp chốt sớm, Kinh Thánh, dịch máy) cho khung phụ đề |
| `InterpretationSettings.swift` | `InterpretationSettings`: Thiết lập phiên dịch của máy (TP.4), lưu ở thiết lập ứng dụng, **không** nằm trong thư viện. |
| `InterpretationStatus.swift` | `InterpretationPanelState`, `SetupItem`, `SetupCheck`, `InputHealth`, `ServiceHealth`, `InterpretationService`, ...: Trạng thái của bảng Phiên dịch ở màn điều khiển (TP.4). |
| `LanguageGuesser.swift` | `LanguageGuesser`, `LanguageTracker`: Đoán một cụm lời gốc là tiếng Việt hay tiếng Anh (TP.3b), cho bộ nhận dạng không gắn nhãn ngôn ngữ. |
| `SentenceAssembler.swift` | `SourceUnit`, `SentenceAssembler`: Gom các đoạn `isFinal` của bộ nhận dạng (ngắt theo nhịp hơi) thành câu để dịch. |
| `ServiceConnectionCheck.swift` | `ServiceCheckResult`, `ServiceConnectionCheck`, `CheckRace`: nút "Kiểm tra kết nối": đọc danh sách model (`GET …/models`, không tốn tiền), hạn 5 giây, khoá chỉ ở tiêu đề; kết quả Đã kết nối + độ trễ, Khoá bị từ chối, Không có mạng, Không trả lời. |
| `SlideContext.swift` | `SlideContext`, `SlideContextExtractor`, `ContextRelevance`: Bối cảnh trang chiếu cho bộ dịch (TP.8): chữ của trang đang chiếu, trang kế, tên mục và ghi chú người giảng. |
| `SlidePhraseBook.swift` | `SlidePhraseBook`: Dịch sẵn các dòng của trang chiếu (TP.8 lớp 2): dịch trước từng dòng của trang đang chiếu và trang kế |
| `Speaker/SpeakerAudioRouter.swift` | `SpeakerAudioRouter`: Chọn mẫu tiếng của kênh đang giữ lượt để đưa vào bộ nhận dạng (TA.4 mục 4.3): chỉ một luồng tới bộ nhận dạng. |
| `Speaker/SpeakerPolicy.swift` | `SpeakerTurn`, `SpeakerActions`, `SpeakerPolicy`: Quyết định việc làm khi lượt nói đổi (TA.4 mục 4.4). |
| `Speaker/SpeakerProfile.swift` | `SpeakerProfile`, `SpeakerSettings`: Một người nói gắn với một kênh mic (TA.4). |
| `Speaker/SpeakerSwitchDetector.swift` | `SpeakerSwitchDetector`: Phát hiện lượt nói chuyển giữa các kênh mic (TA.4 mục 4.2). |
| `SpokenReferenceDetector.swift` | `SpokenReference`, `SpokenReferenceDetector`: Tìm địa chỉ câu Kinh Thánh trong lời nói đã chép thành chữ: "Giăng đoạn ba câu mười sáu", "John chapter three verse sixteen", "Thi Thiên 23", "Romans 8:28". |
| `SpokenTokens.swift` | `SpokenToken`, `SpokenTokenizer`, `SpokenNumbers`: Một mẩu của lời nói đã chép thành chữ, sau khi đổi số đọc thành chữ số. |
| `Suggestion/ParaphraseGate.swift` | `ParaphraseGate`: Cổng của gợi ý diễn ý (TA.1 PR 4): quyết định có hỏi model cho một câu không. |
| `Suggestion/ReferenceAnchor.swift` | `ReferenceAnchor`: Câu đang được nói tới gần nhất: mốc để hiểu địa chỉ nối tiếp không có tên sách ("câu 17", "chương sau"). |
| `Suggestion/ReferenceTailDetector.swift` | `ReferenceTailDetector`: Nhận địa chỉ Kinh Thánh trong từng câu nói, có nối các từ cuối của câu trước cùng ngôn ngữ: lớp chốt sớm có thể cắt "Giăng ba" và "câu mười sáu" thành hai câu. |
| `Suggestion/ScriptureBounds.swift` | `ScriptureBounds`: Số chương của mỗi sách và số câu của mỗi chương, nạp một lần từ bản dịch. |
| `Suggestion/ScriptureHint.swift` | `ScriptureHint`, `ScriptureHintRequesting`, `ScriptureHintConfiguration`, `ScriptureHintPrompt`, `ClaudeScriptureHinter`: hỏi Claude địa chỉ cho lời diễn ý (TA.1 PR 4), lời nhắc cố định, bộ đọc JSON khoan dung, nghỉ sau lỗi. |
| `Suggestion/ScriptureSuggester.swift` | `ScriptureSuggester`: Nghe từng câu lời gốc và đưa ra gợi ý câu Kinh Thánh: địa chỉ nói rõ, địa chỉ nối tiếp, câu đọc nguyên văn. |
| `Suggestion/ScriptureSuggestion.swift` | `ScriptureSuggestion`, `ScriptureSuggestionEvent`: Một gợi ý câu Kinh Thánh trên màn điều khiển. |
| `Suggestion/SpokenFollowUp.swift` | `SpokenFollowUp`, `ReferenceAnchor` (mở rộng), `SpokenReferenceDetector` (mở rộng): Một địa chỉ không có tên sách trong lời nói, đã hiểu theo mốc: "câu 17", "đoạn 4", "câu kế", "next chapter". |
| `Suggestion/VerseQuoteIndex.swift` | `VerseQuoteIndex`: Chỉ mục cặp từ liền nhau của một bản dịch, trong bộ nhớ: nhận ra câu Kinh Thánh khi người giảng đọc nguyên văn mà không nói địa chỉ. |
| `TextWords.swift` | `TextWord`, `TextWords`: Một từ của câu tách theo khoảng trắng, kèm khoá so khớp. |
| `Transcript/RecordingSubtitles.swift` | `RecordingSubtitles`: Phụ đề đi kèm bản ghi hình (TG.1 + TA.3): mỗi phần ghi `.mov` có thêm `<tên>.vi.srt`, `<tên>.en.srt` lấy từ Bản chép buổi nhóm của các lần phiên dịch chạy trong lúc ghi, mốc 0 là lúc phần ghi bắt đầu. |
| `Transcript/TranscriptEntry.swift` | `TranscriptEntry`, `TranscriptDocument`, `TranscriptCoding`: Một dòng của Bản chép buổi nhóm (TA.3). |
| `Transcript/TranscriptExport.swift` | `SubtitleCue`, `SubtitleOptions`, `TranscriptExport`: Xuất Bản chép buổi nhóm (TA.3): phụ đề `.srt`, `.vtt` |
| `Transcript/TranscriptRecorder.swift` | `TranscriptRecorder`: Giữ trạng thái "dòng nào đã ghi" của Bản chép buổi nhóm (TA.3) để App chỉ việc nối `Data` vào tệp `.jsonl`. |
| `TranslationOutput.swift` | `TranslationOutputError`, `TranslationOutput`: Làm sạch và kiểm kết quả của bộ dịch. |
| `TranslationPrompt.swift` | `TranslationPrompt`: Lời nhắc chung cho bộ dịch là mô hình ngôn ngữ: mọi bộ chuyển đổi của nhà cung cấp (TP.3b) dùng một nội dung đã kiểm. |
| `ZoomCaptionEndpoint.swift` | `ZoomCaptionError`, `ZoomCaptionEndpoint`: Địa chỉ nhận phụ đề của một cuộc họp Zoom (chủ phòng bấm "Sao chép mã API" trong mục Phụ đề của Zoom). |
| `ZoomCaptionSender.swift` | `ZoomCaptionStatus`, `ZoomCaptionSender`, `DeadlineRequest`: Gửi phụ đề đã chốt vào nút "CC" của chính Zoom qua mã API phụ đề bên thứ ba (TP.6). |

<!-- /ban-do:tep -->
