# TA.4 Tự nhận người nói khi trao mic

**Model:** Opus 5.5 · **Nguồn:** đề xuất 29 ở `docs/de-xuat.md` (Phuoc 2026-12-02: "mỗi mic một kênh USB của bàn trộn Wing, hoặc phân biệt người nói qua giọng"; khuyến nghị "Thử cách mỗi mic một kênh trước"); N13; Phuoc 2026-12-17 · **Phụ thuộc:** TP.2 (thu tiếng, chọn thiết bị và kênh), lệnh "Người nói mới" (#117), đã merge · **Ước lượng:** PR 1 Linux 2 ngày; mẫu M6; PR 2 Mac 2,5 ngày (cần bàn trộn Wing để thử).

## 1. Mục tiêu

Khi mic chuyển từ người này sang người khác (Mục sư, người thông dịch, người dẫn chương trình, khách), Hệ thống tự biết ai đang nói để:

1. gọi việc mà nút "Người nói mới" đang làm (`CaptionSession.newSpeaker()`: bỏ ngữ cảnh và phong cách của người trước);
2. áp thiết lập riêng của người đó: ngôn ngữ nói ưu tiên, ghi chú bối cảnh cho bộ dịch;
3. ghi tên người nói vào Bản chép buổi nhóm (TA.3).

Người trực không phải bấm gì.

## 2. Quyết định

**Nhận theo kênh:** mỗi mic đi một kênh USB riêng từ Wing vào Mac; kênh nào có tiếng thì người đó đang nói. Không nhận qua giọng (cần mô hình và thư viện ngoài chưa duyệt).

Khác với ghi chú ở đề xuất 29 ("tốn gấp đôi lượt nhận dạng"): **chỉ một luồng tiếng được gửi tới bộ nhận dạng**, là kênh của người đang nói; bộ chọn kênh đứng trước bộ nhận dạng. Chi phí nhận dạng không đổi.

Giới hạn nói thẳng:

- Cần Wing gửi từng mic ra một kênh USB riêng (trước cần gạt, không qua nén cổng nếu được). Nếu Phuoc chỉ gửi được một kênh trộn chung thì task này không dùng được; nút "Người nói mới" vẫn còn.
- Hai người nói cùng lúc: giữ người đang giữ lượt; tiếng người kia không vào phụ đề cho tới khi họ nói một mình đủ lâu.
- Thông dịch nối tiếp (người giảng nói một câu, người thông dịch nói lại): mỗi lần đổi mic là một lần đổi người nói. Đây chính là trường hợp có lợi nhất, vì ngôn ngữ của từng mic đã biết trước nên bộ đoán ngôn ngữ khỏi phải đoán.

## 3. Cái đã có

| Đã có | Ở đâu |
| --- | --- |
| Chọn kênh của thiết bị vào | `ChannelSelection` (`LiveCaption/Audio/AudioFormatConverter.swift`), `InterpretationSettings.channels` |
| Đo mức tiếng | `LevelMeter`, `AudioLevel` (`peak`, `rms`, `absoluteSilence`) |
| Cổng tiếng theo tiếng nền | `SpeechGate` |
| Bộ đệm vòng 5 giây | `AudioRingBuffer` (`Audio/ReconnectPolicy.swift`) |
| Đổi người nói | `CaptionSession.newSpeaker()` |
| Ngữ cảnh buổi nhóm cho bộ dịch | `ClaudeTranslatorConfiguration.eventContext`, `InterpretationController.eventContext` |
| Cặp kênh | `CoreModel/Primitives/ChannelPair.swift` |

## 4. PR 1 (Linux): lõi

Thư mục mới `LiveCaption/Speaker/`.

### 4.1 Hồ sơ người nói

```swift
public struct SpeakerProfile: Sendable, Hashable, Codable, Identifiable {
    public var id: UUID
    public var name: String                    // "Mục sư", "Thông dịch", "Dẫn chương trình"; tên vai, không bắt buộc tên người
    public var channel: Int                    // kênh của thiết bị vào, đếm từ 0
    public var language: CaptionLanguage?      // ngôn ngữ người này nói; nil là để bộ đoán
    public var contextNote: String             // tối đa 300 ký tự, nối vào ngữ cảnh buổi nhóm khi người này nói
    public var enabled: Bool
}

public struct SpeakerSettings: Sendable, Hashable, Codable {
    public var autoDetect = false
    public var profiles: [SpeakerProfile] = []         // tối đa 8; kênh trùng nhau: giữ hồ sơ đầu
    public var thresholds = SpeakerSwitchDetector.Limits()
    // init(from:) khoan dung như InterpretationSettings
}
```

Lưu ở cài đặt máy cùng chỗ `InterpretationSettings` (thread code thêm trường `speakers: SpeakerSettings` vào `InterpretationSettings` với mặc định rỗng, giải mã khoan dung). Tên vai mặc định, không cần tên người thật; **không đưa tên người thật của Hội Thánh vào test hay ảnh chụp**.

### 4.2 Bộ phát hiện đổi người nói (thuần)

```swift
public struct SpeakerSwitchDetector: Sendable {
    public struct Limits: Sendable, Hashable, Codable {
        public var openAboveNoise = 12.0       // dB trên tiếng nền của kênh thì coi là có tiếng
        public var absoluteFloor = -50.0       // dBFS; dưới mức này không bao giờ coi là có tiếng
        public var attack: TimeInterval = 0.25 // kênh phải có tiếng liên tục chừng này mới được xét
        public var takeover: TimeInterval = 0.7   // kênh khác phải lớn hơn kênh đang giữ lượt chừng này mới cướp lượt
        public var takeoverMargin = 6.0        // dB
        public var release: TimeInterval = 1.5 // người giữ lượt im chừng này thì nhả lượt
        public var minHold: TimeInterval = 2.0 // không đổi người nhanh hơn mức này
        public init() {}
    }
    public enum Event: Sendable, Hashable {
        case speaker(channel: Int, previous: Int?)   // lượt chuyển sang kênh này
        case silence                                  // không ai giữ lượt (không đổi hồ sơ, chỉ để hiện đèn)
    }
    public init(channels: [Int], limits: Limits = .init())
    /// Mức từng kênh của một khung tiếng (10 đến 20 ms). Trả sự kiện khi lượt đổi.
    public mutating func update(levels: [Int: AudioLevel], at time: TimeInterval) -> [Event]
    public private(set) var activeChannel: Int?
    public private(set) var noiseFloors: [Int: Double]   // ước lượng tiếng nền từng kênh, bám chậm (như SpeechGate)
}
```

Quy tắc:

- Chưa ai giữ lượt: kênh đầu tiên có tiếng đủ `attack` lấy lượt. Hai kênh cùng đủ: kênh có `rms` trung bình lớn hơn.
- Đang có người giữ lượt A: kênh B cướp lượt khi B có tiếng và (A im đủ `release`, hoặc B lớn hơn A ít nhất `takeoverMargin` liên tục `takeover`) và đã qua `minHold`.
- Lọt tiếng giữa hai mic gần nhau (tiếng người giảng lọt vào mic thông dịch nhỏ hơn chừng 10 dB): nhờ `takeoverMargin`, mic lọt tiếng không cướp lượt.
- Kênh không có trong `levels` (thiết bị đổi số kênh): coi là im.
- `absoluteSilence` ở mọi kênh quá 10 giây: không đổi gì (đường tiếng có thể bị rút; việc báo rớt thiết bị là của TP.2).

### 4.3 Bộ chọn tiếng (thuần)

```swift
/// Chọn mẫu tiếng của kênh đang giữ lượt để đưa vào bộ chuyển đổi 16 kHz. Giữ `preRoll` mỗi kênh để không cụt âm đầu.
public struct SpeakerAudioRouter: Sendable {
    public init(channels: [Int], sampleRate: Double, preRoll: TimeInterval = 0.3, crossfade: TimeInterval = 0.02)
    /// `frames[kênh]`: mẫu Float của một khung, mọi kênh cùng độ dài. Trả mẫu một kênh để gửi đi.
    /// Khi lượt vừa đổi: phát `preRoll` của kênh mới trước (đã giữ sẵn), nối bằng mờ chéo `crossfade`.
    /// Chưa ai giữ lượt: trả kênh giữ lượt gần nhất, hoặc trộn đều mọi kênh nếu chưa từng có ai.
    public mutating func route(frames: [Int: [Float]], active: Int?) -> [Float]
}
```

- Thêm `preRoll` làm đầu ra dài hơn đầu vào một lần 0,3 giây khi đổi lượt; chấp nhận (bộ nhận dạng nhận theo luồng, trễ thêm 0,3 giây một lần). Không được làm trễ tích luỹ: sau khi phát bù, bỏ bớt mẫu ở khoảng lặng kế (mức dưới ngưỡng) cho tới khi hết lệch; có test độ lệch không vượt 0,35 giây và về 0 trong 5 giây lời bình thường.
- Bộ đệm có trần cứng theo `preRoll`; không cấp phát trong đường nóng sau khi khởi tạo (PR 2 gọi từ luồng tiếng).

### 4.4 Kế hoạch áp hồ sơ

```swift
public struct SpeakerTurn: Sendable, Hashable { public var profile: SpeakerProfile?; public var channel: Int; public var at: TimeInterval }

public enum SpeakerPolicy {
    /// Việc cần làm khi lượt đổi: có gọi newSpeaker không (không gọi khi cùng một hồ sơ quay lại trong `sameSpeakerWindow` 20 giây
    /// sau một khoảng im), ngôn ngữ ép cho câu kế, ghi chú bối cảnh, dòng đánh dấu cho Bản chép.
    public static func actions(from previous: SpeakerTurn?, to next: SpeakerTurn) -> SpeakerActions
}
public struct SpeakerActions: Sendable, Hashable {
    public var resetContext: Bool
    public var forcedLanguage: CaptionLanguage?
    public var contextNote: String?
    public var transcriptMark: String?         // "Người nói: Thông dịch"
}
```

`CaptionSession` thêm một hàm hẹp (cộng thêm, không đổi hành vi khi không gọi): `setSpeakerHint(language: CaptionLanguage?, contextNote: String?)`: câu kế dùng ngôn ngữ ép thay cho `LanguageGuesser` khi có; ghi chú nối vào khối ngữ cảnh buổi nhóm của lời nhắc dịch (sau phần lưu đệm, để không phá bộ đệm lời nhắc). Thread code xem `TranslationPrompt.event` để nối đúng chỗ.

## 5. Độ bền

- Mọi kiểu thuần, không ném. `autoDetect == false` hoặc không có hồ sơ: đường tiếng đi như trước PR (một kênh theo `InterpretationSettings.channels`), không thêm trễ.
- Thiết bị chỉ còn ít kênh hơn hồ sơ (cắm sang card khác): hồ sơ thừa bị bỏ qua, cảnh báo nhẹ một lần "Thiết bị chỉ có N kênh"; không sập.
- Rút và cắm lại thiết bị: bộ phát hiện đặt lại, lượt về "chưa ai", hồ sơ giữ nguyên theo kênh (quy tắc độ bền: cắm lại là chạy tiếp).
- Nút "Người nói mới" vẫn dùng được và thắng: bấm tay thì 5 giây sau đó bộ tự động không gọi `newSpeaker` lần nữa.

## 6. Test bắt buộc (PR 1)

Tín hiệu trong test là sóng tổng hợp (sin, nhiễu có hạt giống), không dùng tiếng người thật.

1. Hai kênh nói lần lượt, cách 1 giây im: hai sự kiện `speaker`, đúng kênh, trễ phát hiện dưới 0,35 giây.
2. Lọt tiếng: kênh B nhận tiếng của A nhỏ hơn 10 dB: không đổi lượt.
3. B chen ngang lớn hơn A 8 dB trong 1 giây: đổi sau `takeover`; lớn hơn 3 dB: không đổi.
4. `minHold`: hai người đổi nhau mỗi 0,5 giây: không đổi nhanh hơn 2 giây.
5. Tiếng nền kênh tăng dần (quạt, nhạc nền nhỏ): ngưỡng bám theo, không tự lấy lượt.
6. Bộ chọn tiếng: âm đầu của kênh mới có trong đầu ra (so tương quan với tín hiệu gốc); không có tiếng nổ ở chỗ nối (bước nhảy mẫu liền kề dưới ngưỡng); độ lệch về 0.
7. `autoDetect == false`: đầu ra từng mẫu bằng đầu vào kênh đã chọn.
8. Kênh thiếu, `levels` rỗng, kênh âm, 64 kênh: không sập.
9. `SpeakerPolicy`: cùng hồ sơ quay lại trong 20 giây không đặt lại ngữ cảnh; hồ sơ khác thì có; hồ sơ có ngôn ngữ thì ép.
10. `SpeakerSettings` giải mã khoan dung: thiếu khoá, 20 hồ sơ (cắt còn 8), kênh trùng, ghi chú 5 000 ký tự (cắt 300).
11. `CaptionSession.setSpeakerHint`: không gọi thì kết quả các bản chép mẫu của `caption-replay` y như trước; gọi với ngôn ngữ ép thì câu kế dùng ngôn ngữ đó.
12. Hiệu năng (chỉ cảnh báo): `update` + `route` cho 4 kênh, khung 480 mẫu, dưới 20 micro giây.

## 7. PR 2 (Mac), gọn

Sau mẫu M6 và khi Phuoc xác nhận Wing gửi được từng mic một kênh:

- `MicrophoneCapture`: khi `autoDetect` bật, lấy mọi kênh có hồ sơ (không chỉ kênh đã chọn), đo `LevelMeter` từng kênh, chạy `SpeakerSwitchDetector` và `SpeakerAudioRouter` trong luồng tiếng (không khoá, không cấp phát), rồi vào đường cũ.
- `InterpretationController`: nhận sự kiện đổi lượt trên luồng chính, gọi `SpeakerPolicy.actions`, `newSpeaker()`, `setSpeakerHint`, `TranscriptLog.mark`.
- Cài đặt › Phiên dịch: bảng "Người nói": mỗi dòng tên vai, kênh (chọn từ số kênh của thiết bị), ngôn ngữ, ghi chú, đèn mức tiếng trực tiếp từng kênh để dò đúng kênh; công tắc "Tự nhận người nói theo kênh mic".
- Bảng Phiên dịch: tên người đang nói cạnh đèn tiếng; nút "Người nói mới" giữ nguyên.

### Danh sách thử tay (cần Wing, hai mic)

1. Đặt hai hồ sơ (kênh 1 tiếng Việt, kênh 2 tiếng Anh), nói vào mic 1 rồi mic 2: tên người nói đổi trong nửa giây, phụ đề dịch đúng chiều ngay câu đầu.
2. Nói vào mic 1 trong khi mic 2 để gần (lọt tiếng): không đổi người.
3. Hai người nói cùng lúc: phụ đề theo người đang giữ lượt, không lẫn hai luồng.
4. Âm đầu của người mới không bị cụt trong lời gốc trên bảng.
5. Tắt công tắc: như bản trước.
6. Rút USB Wing giữa chừng, cắm lại: tự chạy tiếp, hồ sơ còn.
7. Xem Bản chép buổi nhóm: có dòng "Người nói: …" ở mỗi lần đổi.
8. Chạy 30 phút cùng Zoom đang họp: CPU của đường tiếng không tăng quá 1 điểm phần trăm so với tắt.

## 8. Tiêu chí xong

PR 1: `scripts/check.sh --quick` xanh, 12 nhóm test đạt, bản đồ mã, `.changes/`. PR 2: tám bước thử tay tại Hội Thánh.

## 9. Không làm

Nhận người nói qua giọng; nhận dạng song song nhiều kênh; tự trộn tiếng các mic (việc của Wing); tự đặt tên người nói.
