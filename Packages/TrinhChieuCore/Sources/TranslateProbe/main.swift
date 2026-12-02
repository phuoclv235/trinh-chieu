// translate-probe: thử tay bộ dịch Claude với khoá thật (TP.3b). Không chạy trong CI.
//
//   ANTHROPIC_API_KEY=... swift run --package-path Packages/TrinhChieuCore translate-probe \
//       [--model claude-haiku-5-5|claude-sonnet-5-5] [--to en|vi] "câu cần dịch" ...
//
// In bản dịch, độ trễ mỗi câu và tiền ước tính. Không ghi khoá ra đâu cả.

import Foundation
import LiveCaption

let usage = """
    Cách dùng: ANTHROPIC_API_KEY=... translate-probe [--model <mã model>] [--to en|vi] "câu" ...
    """

var model = ClaudeTranslatorConfiguration.haiku
var target = CaptionLanguage.english
var sentences: [String] = []
var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    switch argument {
    case "--model":
        guard let value = arguments.popFirst() else { break }
        model = value
    case "--to":
        guard let value = arguments.popFirst() else { break }
        target = CaptionLanguage(rawValue: value)
    case "-h", "--help":
        print(usage)
        exit(0)
    default:
        sentences.append(argument)
    }
}

guard let key = ProcessInfo.processInfo.environment["ANTHROPIC_API_KEY"], !key.isEmpty else {
    FileHandle.standardError.write(Data("Thiếu biến môi trường ANTHROPIC_API_KEY.\n\(usage)\n".utf8))
    exit(64)
}
if sentences.isEmpty, target == .english {
    sentences = [
        "Hôm nay chúng ta cùng nhau suy gẫm Lời Chúa trong sách Giăng đoạn ba.",
        "Xin mời Hội Thánh đứng dậy.",
    ]
} else if sentences.isEmpty {
    sentences = [
        "Today we will read from the gospel of John, chapter three.",
        "Please stand as we pray.",
    ]
}
let source: CaptionLanguage = target == .english ? .vietnamese : .english
let translator = ClaudeTranslator(
    configuration: ClaudeTranslatorConfiguration(model: model), secrets: StaticSecrets(["anthropic": key]))
var context: [String] = []
for sentence in sentences {
    let request = TranslationRequest(text: sentence, source: source, target: target, context: context)
    let started = Date()
    do {
        let text = try await translator.translate(request)
        print(String(format: "%.2f s  %@", Date().timeIntervalSince(started), text))
    } catch {
        print(String(format: "%.2f s  LỖI %@", Date().timeIntervalSince(started), String(describing: error)))
    }
    context.append(sentence)
}
let used = await translator.usage
print("Token vào \(used.inputTokens), ra \(used.outputTokens), đọc đệm \(used.cacheReadTokens)")
print("Ước tính \(used.estimatedCostUSD) USD")
