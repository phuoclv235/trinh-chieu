import Foundation

/// Thông tin một lần đo, ghi đầu báo cáo.
public struct ProbeRunInfo: Sendable, Hashable, Codable {
    public var vendor: ASRVendor
    public var model: String
    public var translation: TranslationMode
    public var language: ProbeLanguage
    /// Chỉ tên tệp, không đường dẫn.
    public var audioName: String
    public var audioDuration: TimeInterval
    public var date: Date
    public var termCount: Int
    /// USD mỗi giờ âm thanh của dịch vụ nhận dạng, nhập tay theo trang giá (`--asr-usd-per-hour`).
    public var asrUSDPerHour: Double?

    public init(
        vendor: ASRVendor, model: String, translation: TranslationMode, language: ProbeLanguage, audioName: String,
        audioDuration: TimeInterval, date: Date, termCount: Int, asrUSDPerHour: Double? = nil
    ) {
        self.vendor = vendor
        self.model = model
        self.translation = translation
        self.language = language
        self.audioName = audioName
        self.audioDuration = audioDuration
        self.date = date
        self.termCount = termCount
        self.asrUSDPerHour = asrUSDPerHour
    }
}

/// Số đo của một lần chạy, tính từ sự kiện, bản dịch và bản chép chuẩn.
public struct ProbeSummary: Sendable {
    public let info: ProbeRunInfo
    /// Bản chép của dịch vụ: nối các đoạn chốt.
    public let transcript: String
    public let errorRate: ErrorRate?
    public let termRecall: TermRecall?
    public let finalLatency: LatencySummary?
    /// Số đoạn chốt có mốc giờ ước từ mức âm (dịch vụ không trả mốc).
    public let estimatedLatencies: Int
    public let translationLatency: LatencySummary?
    public let translationCount: Int
    public let translationFailures: Int
    public let glossaryMisses: Int
    /// Đoạn chốt nằm trọn trong khoảng lặng.
    public let hallucinations: Int
    public let finalCount: Int
    public let partialCount: Int
    /// Số đoạn chốt theo nhãn ngôn ngữ.
    public let languages: [String: Int]
    public let errors: [String]
    public let usage: TokenUsage

    public init(
        info: ProbeRunInfo, events: [ProbeEvent], records: [TranslationRecord], reference: String?, terms: [String],
        activity: SpeechActivity
    ) {
        self.info = info
        let finals = events.filter { $0.kind == .final }
        transcript = finals.map(\.text).joined(separator: " ")
        if let reference {
            errorRate = ErrorRate.compute(
                reference: ScoringText.words(reference), hypothesis: ScoringText.words(transcript))
            termRecall = TermRecall.compute(reference: reference, hypothesis: transcript, terms: terms)
        } else {
            errorRate = nil
            termRecall = nil
        }
        var latencies: [Double] = []
        var estimated = 0
        for event in finals {
            if let latency = event.latency {
                latencies.append(latency)
            } else if let end = activity.lastSpeechEnd(before: event.at) {
                latencies.append(event.at - end)
                estimated += 1
            }
        }
        finalLatency = LatencySummary.summarize(latencies)
        estimatedLatencies = estimated
        let vendorTranslations = events.filter { $0.kind == .translation }
        if info.translation == .vendor {
            translationLatency = LatencySummary.summarize(vendorTranslations.compactMap(\.latency))
            translationCount = vendorTranslations.count
            translationFailures = 0
            glossaryMisses = 0
        } else {
            let good = records.filter { $0.error == nil }
            translationLatency = LatencySummary.summarize(good.map(\.latency))
            translationCount = records.count
            translationFailures = records.count - good.count
            glossaryMisses = good.reduce(0) { $0 + $1.glossaryMisses.count }
        }
        hallucinations = finals.filter { Self.isInSilence($0, activity: activity) }.count
        finalCount = finals.count
        partialCount = events.filter { $0.kind == .partial }.count
        languages = finals.reduce(into: [:]) { $0[$1.language ?? "?", default: 0] += 1 }
        errors = events.filter { $0.kind == .error }.map { event in
            [event.detail, event.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ": ")
        }
        usage = records.reduce(TokenUsage()) { $0 + $1.usage }
    }

    /// Đoạn chốt có mốc âm thanh nằm trọn trong khoảng lặng.
    static func isInSilence(_ event: ProbeEvent, activity: SpeechActivity) -> Bool {
        guard let start = event.audioStart, let end = event.audioEnd else {
            return false
        }
        return activity.isInSilence(start: start, end: end)
    }

    /// Chi phí dịch quy ra USD mỗi giờ âm thanh: (có lưu đệm, không lưu đệm).
    public var translationUSDPerHour: (cached: Double, uncached: Double)? {
        guard let price = TranslatorPrice.of(info.translation), info.audioDuration > 0 else {
            return nil
        }
        let scale = 3600 / info.audioDuration
        return (price.cost(usage) * scale, price.costWithoutCache(usage) * scale)
    }

    // MARK: - Markdown

    public func markdown() -> String {
        var lines = [
            "# Đo phiên dịch: \(info.vendor.rawValue) + \(info.translation.rawValue)",
            "",
            "| Mục | Giá trị |",
            "| --- | --- |",
            "| Ngày đo | \(Self.date(info.date)) |",
            "| Dịch vụ nhận dạng | \(info.vendor.rawValue), mô hình `\(info.model)` |",
            "| Cách dịch | \(info.translation.rawValue) |",
            "| Ngôn ngữ đặt | \(info.language.rawValue) |",
            "| Tệp âm thanh | \(info.audioName), \(Self.seconds(info.audioDuration)) |",
            "| Từ riêng gửi đi | \(info.termCount) |",
            "",
            "## Số đo",
            "",
            "| Số đo | Giá trị |",
            "| --- | --- |",
        ]
        if let errorRate {
            lines.append(
                "| Tỉ lệ sai chữ | \(Self.percent(errorRate.rate)) (thay \(errorRate.substitutions), "
                    + "thiếu \(errorRate.deletions), thừa \(errorRate.insertions) trên \(errorRate.referenceCount)) |")
        } else {
            lines.append("| Tỉ lệ sai chữ | chưa có bản chép chuẩn (`--reference`) |")
        }
        if let termRecall, let rate = termRecall.rate {
            lines.append("| Nhớ thuật ngữ | \(Self.percent(rate)) (\(termRecall.found)/\(termRecall.expected)) |")
        } else if termRecall != nil {
            lines.append("| Nhớ thuật ngữ | bản chuẩn không có thuật ngữ nào trong bảng |")
        }
        lines.append("| Trễ chữ chốt | \(Self.latency(finalLatency)) |")
        if estimatedLatencies > 0 {
            let note = "\(estimatedLatencies)/\(finalCount) đoạn chốt (dịch vụ không trả mốc giờ)"
            lines.append("| Mốc ước từ mức âm | \(note) |")
        }
        if info.translation != .none {
            lines.append("| Trễ bản dịch | \(Self.latency(translationLatency)) |")
            lines.append("| Số câu dịch | \(translationCount), hỏng \(translationFailures) |")
            if info.translation != .vendor {
                lines.append("| Thuật ngữ dịch sai | \(glossaryMisses) |")
            }
        }
        lines.append("| Chữ bịa (chữ chốt trong khoảng lặng) | \(hallucinations) |")
        lines.append("| Đoạn chốt, đoạn nháp | \(finalCount), \(partialCount) |")
        let labels = languages.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }.joined(separator: ", ")
        lines.append("| Nhãn ngôn ngữ đoạn chốt | \(labels.isEmpty ? "—" : labels) |")
        let asrCost = info.asrUSDPerHour.map { Self.usd($0) + " mỗi giờ" } ?? "chưa nhập giá"
        lines.append("| Chi phí nhận dạng | \(asrCost) |")
        if let cost = translationUSDPerHour {
            let cached = "\(Self.usd(cost.cached)) mỗi giờ có lưu đệm"
            lines.append("| Chi phí dịch | \(cached), \(Self.usd(cost.uncached)) không lưu đệm |")
            lines.append(
                "| Token | vào \(usage.input), ra \(usage.output), đọc đệm \(usage.cacheRead), "
                    + "ghi đệm \(usage.cacheWrite) |")
        }
        if let termRecall, !termRecall.missed.isEmpty {
            let missed = termRecall.missed.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value))" }
            lines += ["", "## Thuật ngữ nhận dạng sót", "", missed.joined(separator: ", ")]
        }
        if !errors.isEmpty {
            lines += ["", "## Lỗi và cảnh báo", ""] + errors.map { "- \($0)" }
        }
        lines.append("")
        return lines.joined(separator: "\n")
    }

    /// Dòng tiêu đề của bảng tổng hợp (`--summary`).
    public static let summaryHeader = """
        | Ngày | Tệp | Nhận dạng | Dịch | Ngôn ngữ | Sai chữ | Nhớ thuật ngữ | Trễ chốt trung vị / p95 | \
        Trễ dịch trung vị / p95 | Chữ bịa | USD/giờ dịch |
        | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
        """

    /// Một dòng của bảng tổng hợp.
    public func summaryRow() -> String {
        let errorCell: String = errorRate.map { Self.percent($0.rate) } ?? "—"
        let recallCell: String = termRecall?.rate.map(Self.percent) ?? "—"
        let finalCell: String = finalLatency.map(Self.pair) ?? "—"
        let translationCell: String = translationLatency.map(Self.pair) ?? "—"
        let costCell: String = translationUSDPerHour.map { Self.usd($0.cached) } ?? "—"
        let vendorCell = "\(info.vendor.rawValue) `\(info.model)`"
        let cells: [String] = [
            Self.date(info.date), info.audioName, vendorCell, info.translation.rawValue, info.language.rawValue,
            errorCell, recallCell, finalCell, translationCell, String(hallucinations), costCell,
        ]
        return "| " + cells.joined(separator: " | ") + " |"
    }

    // MARK: - Định dạng số

    /// "yyyy-MM-dd HH:mm" theo giờ máy.
    static func date(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d-%02d-%02d %02d:%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0,
            parts.minute ?? 0)
    }

    static func percent(_ value: Double) -> String {
        String(format: "%.1f%%", value * 100)
    }

    static func seconds(_ value: Double) -> String {
        String(format: "%.2f s", value)
    }

    static func usd(_ value: Double) -> String {
        String(format: "%.3f USD", value)
    }

    /// "trung vị / p95".
    static func pair(_ summary: LatencySummary) -> String {
        "\(seconds(summary.median)) / \(seconds(summary.p95))"
    }

    static func latency(_ summary: LatencySummary?) -> String {
        guard let summary else {
            return "—"
        }
        return "trung vị \(seconds(summary.median)), p95 \(seconds(summary.p95)), lớn nhất \(seconds(summary.max)) "
            + "(\(summary.count) mẫu)"
    }
}
