import Foundation
import SpeechProbeKit

/// Tham số dòng lệnh của công cụ đo phiên dịch (TP.0).
struct ProbeOptions: Sendable {
    enum Parsed {
        case success(ProbeOptions)
        case help
        case failure(String)
    }

    var audio: URL
    var reference: URL?
    var vendor: ASRVendor
    var model: String?
    var language: ProbeLanguage
    var translation: TranslationMode
    var glossary: URL?
    var report: URL
    var summary: URL?
    var endpoint: URL?
    var asrUSDPerHour: Double?
    var sendTerms = true
    var fallbacks = true

    static let usage = """
        Cách dùng: swift run -c release --package-path Packages/TrinhChieuMedia SpeechProbe \\
            --audio <tệp> --asr soniox|deepgram|speechmatics|gemini --language vi|en|auto \\
            --translate none|vendor|haiku|sonnet --report <tệp.md> [tuỳ chọn]

        Tuỳ chọn:
          --reference <tệp.txt>     bản chép chuẩn, để tính tỉ lệ sai chữ và nhớ thuật ngữ
          --glossary <tệp.json>     bảng thuật ngữ (dạng glossary.json); mặc định bảng chuẩn của ứng dụng
          --summary <tệp.md>        thêm một dòng vào bảng tổng hợp
          --model <tên>             đổi mô hình nhận dạng (mặc định: stt-rt-v6, nova-3, enhanced,
                                    gemini-3.5-transcribe-live)
          --endpoint <wss://...>    đổi địa chỉ WebSocket (vùng khác của dịch vụ)
          --asr-usd-per-hour <số>   giá nhận dạng theo trang giá, để báo cáo tính chi phí
          --no-terms                không gửi từ riêng cho bộ nhận dạng
          --no-fallbacks            không bật dự phòng phía máy chủ khi Claude Sonnet từ chối

        Khoá API đọc từ Keychain: security add-generic-password -s trinhchieu-probe -a <dịch vụ> -w
        với <dịch vụ> là soniox, deepgram, speechmatics, gemini hoặc anthropic.
        Âm thanh gửi theo nhịp thời gian thật (khối 100 ms): tệp 10 phút đo mất khoảng 10 phút.
        Báo cáo ghi vào --report; cạnh đó là <tên>.events.jsonl, <tên>.transcript.txt, <tên>.translation.txt.
        Đừng để các tệp này trong repo.
        """

    static func parse(_ arguments: [String]) -> Parsed {
        var values: [String: String] = [:]
        var flags = Set<String>()
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--help", "-h":
                return .help
            case "--no-terms", "--no-fallbacks":
                flags.insert(argument)
            default:
                guard argument.hasPrefix("--"), index + 1 < arguments.count else {
                    return .failure("Tham số không hợp lệ: \(argument)")
                }
                values[argument] = arguments[index + 1]
                index += 1
            }
            index += 1
        }
        guard let audio = values["--audio"] else {
            return .failure("Thiếu --audio.")
        }
        guard let vendor = values["--asr"].flatMap(ASRVendor.init(rawValue:)) else {
            return .failure("--asr phải là soniox, deepgram, speechmatics hoặc gemini.")
        }
        guard let language = values["--language"].flatMap(ProbeLanguage.init(rawValue:)) else {
            return .failure("--language phải là vi, en hoặc auto.")
        }
        guard let translation = TranslationMode(rawValue: values["--translate"] ?? "none") else {
            return .failure("--translate phải là none, vendor, haiku hoặc sonnet.")
        }
        guard let report = values["--report"] else {
            return .failure("Thiếu --report.")
        }
        var options = ProbeOptions(
            audio: URL(fileURLWithPath: audio), vendor: vendor, language: language, translation: translation,
            report: URL(fileURLWithPath: report))
        options.reference = values["--reference"].map { URL(fileURLWithPath: $0) }
        options.glossary = values["--glossary"].map { URL(fileURLWithPath: $0) }
        options.summary = values["--summary"].map { URL(fileURLWithPath: $0) }
        options.model = values["--model"]
        if let endpoint = values["--endpoint"] {
            guard let url = URL(string: endpoint), url.scheme == "wss" else {
                return .failure("--endpoint phải là địa chỉ wss://.")
            }
            options.endpoint = url
        }
        if let price = values["--asr-usd-per-hour"] {
            guard let value = Double(price), value >= 0 else {
                return .failure("--asr-usd-per-hour phải là số không âm.")
            }
            options.asrUSDPerHour = value
        }
        options.sendTerms = !flags.contains("--no-terms")
        options.fallbacks = !flags.contains("--no-fallbacks")
        return .success(options)
    }

    private init(audio: URL, vendor: ASRVendor, language: ProbeLanguage, translation: TranslationMode, report: URL) {
        self.audio = audio
        self.vendor = vendor
        self.language = language
        self.translation = translation
        self.report = report
    }
}
