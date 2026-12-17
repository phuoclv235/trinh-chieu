import CoreModel
import Foundation
import LiveCaption

/// `caption-replay --follow <bộ trình chiếu.json> --transcript <bản chép.jsonl> --truth <mốc thật.json> [--sweep]`
/// (TA.7 mục 3.2): chấm bộ dò theo lời hát trên một bản ghi buổi hát.
///
/// - Bản chép: tệp `.jsonl` của Bản chép buổi nhóm (TA.3), dòng `partial` (bản nháp, công tắc gỡ lỗi) và `source`;
///   mã đoạn là `unitID` (không có thì `lineID`). Giây tính từ dòng đầu tiên.
/// - Mốc thật: mảng JSON, mỗi phần tử `{"at": giây hoặc giờ ISO 8601, "index": số}` hoặc `{"at": …, "slideID": mã}`
///   (lấy từ sự kiện `goLive` của Nhật ký buổi nhóm cùng buổi). Mã trang lặp (điệp khúc) ứng với lần xuất hiện kế tiếp.
/// - `--synthetic <hạt giống>` thay cho bản chép và mốc thật: sinh bản chép tổng hợp từ lời bài (rơi 50% từ).
/// - `--manual-only`: chỉ chấm gợi ý. `--sweep`: quét lưới hằng số và in bảng.
enum FollowCommand {
    struct Options {
        var presentation: URL?
        var transcript: URL?
        var truth: URL?
        var synthetic: UInt64?
        var sweep = false
        var autoAdvance = true
    }

    static func run(_ arguments: [String]) -> Never {
        let options = parse(arguments)
        guard let presentationURL = options.presentation else {
            fail("--follow cần tệp bộ trình chiếu.")
        }
        let presentation = loadPresentation(presentationURL)
        let sequence = SlideSequence(
            presentation: presentation, source: .presentation(id: presentation.id, arrangementID: nil),
            arrangementID: nil, themeID: nil)
        let pages = LyricFollower.pages(of: sequence)
        let heard: [LyricFollowEvaluation.Heard]
        let truth: [LyricFollowEvaluation.Transition]
        if let seed = options.synthetic {
            let output = SyntheticSinging().make(pages: pages, seed: seed)
            heard = output.heard
            truth = output.truth
        } else {
            guard let transcriptURL = options.transcript, let truthURL = options.truth else {
                fail("--follow cần --transcript và --truth (hoặc --synthetic <hạt giống>).")
            }
            let (entries, start) = loadTranscript(transcriptURL)
            heard = entries
            truth = loadTruth(truthURL, start: start, pages: pages)
        }
        print(
            "Bài: \(presentation.title), \(pages.count) trang; \(heard.count) đoạn nghe; \(truth.count) lần sang trang")
        if options.sweep {
            sweep(pages: pages, heard: heard, truth: truth)
        } else {
            let report = LyricFollowEvaluation.run(
                pages: pages, heard: heard, truth: truth, autoAdvance: options.autoAdvance)
            printReport(report)
        }
        exit(0)
    }

    static func parse(_ arguments: [String]) -> Options {
        var options = Options()
        var index = 0
        func value() -> String {
            index += 1
            guard index < arguments.count else { fail("Thiếu giá trị cho \(arguments[index - 1]).") }
            return arguments[index]
        }
        while index < arguments.count {
            switch arguments[index] {
            case "--follow": options.presentation = URL(fileURLWithPath: value())
            case "--transcript": options.transcript = URL(fileURLWithPath: value())
            case "--truth": options.truth = URL(fileURLWithPath: value())
            case "--synthetic":
                guard let seed = UInt64(value()) else { fail("--synthetic cần một số nguyên dương.") }
                options.synthetic = seed
            case "--sweep": options.sweep = true
            case "--manual-only": options.autoAdvance = false
            default: fail("Tham số lạ với --follow: \(arguments[index])")
            }
            index += 1
        }
        return options
    }

    static func loadPresentation(_ url: URL) -> Presentation {
        guard let data = try? Data(contentsOf: url) else { fail("Không đọc được \(url.path).") }
        do {
            return try DocumentCoding.makeDecoder().decode(Presentation.self, from: data)
        } catch {
            fail("Tệp bộ trình chiếu không hợp lệ: \(error)")
        }
    }

    static func loadTranscript(_ url: URL) -> ([LyricFollowEvaluation.Heard], Date) {
        guard let data = try? Data(contentsOf: url) else { fail("Không đọc được \(url.path).") }
        let document = TranscriptCoding.decode(data)
        let entries = document.entries.filter { $0.kind == .partial || $0.kind == .source }
        guard let start = entries.map(\.at).min() else { fail("Bản chép không có dòng partial hay source.") }
        let heard = entries.map { entry in
            LyricFollowEvaluation.Heard(
                text: entry.text,
                segmentID: entry.unitID ?? entry.lineID ?? UUID(hashing: "follow:\(entry.at.timeIntervalSince1970)"),
                at: entry.at.timeIntervalSince(start))
        }
        if document.skipped > 0 {
            print("Bỏ \(document.skipped) dòng hỏng.")
        }
        return (heard, start)
    }

    private struct TruthItem: Decodable {
        var at: Double
        var index: Int?
        var slideID: UUID?

        enum CodingKeys: String, CodingKey { case at, index, slideID }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            index = try container.decodeIfPresent(Int.self, forKey: .index)
            slideID = try container.decodeIfPresent(UUID.self, forKey: .slideID)
            if let seconds = try? container.decode(Double.self, forKey: .at) {
                at = seconds
            } else {
                let text = try container.decode(String.self, forKey: .at)
                guard let date = ISO8601DateFormatter().date(from: text) else {
                    throw DecodingError.dataCorruptedError(forKey: .at, in: container, debugDescription: "giờ lạ")
                }
                at = -date.timeIntervalSince1970  // đánh dấu: đổi sau khi biết mốc đầu
            }
        }
    }

    static func loadTruth(_ url: URL, start: Date, pages: [LyricFollower.Page]) -> [LyricFollowEvaluation.Transition] {
        guard let data = try? Data(contentsOf: url) else { fail("Không đọc được \(url.path).") }
        let items: [TruthItem]
        do {
            items = try JSONDecoder().decode([TruthItem].self, from: data)
        } catch {
            fail("Tệp mốc thật không hợp lệ: \(error)")
        }
        var current = 0
        var result: [LyricFollowEvaluation.Transition] = []
        for item in items {
            // Giờ ISO được ghi tạm dưới dạng âm của giây Unix.
            let seconds = item.at < 0 ? -item.at - start.timeIntervalSince1970 : item.at
            var target = item.index
            if target == nil, let slideID = item.slideID {
                target =
                    pages.indices.first { $0 > current && pages[$0].slideID == slideID }
                    ?? pages.indices.first { pages[$0].slideID == slideID }
            }
            guard let target, pages.indices.contains(target) else { continue }
            current = target
            result.append(.init(index: target, at: seconds))
        }
        return result
    }

    static func printReport(_ report: LyricFollowEvaluation.Report) {
        func line(_ name: String, _ counts: LyricFollowEvaluation.Counts) {
            let rate = counts.correctRate(transitions: report.transitions) * 100
            print(
                "\(name): đúng \(counts.correct) (\(String(format: "%.0f", rate))%), sớm \(counts.early), "
                    + "trễ \(counts.late), sai \(counts.wrong), sót \(counts.missed)")
        }
        line("Gợi ý (hint)", report.hint)
        line("Tự chuyển (advance)", report.advance)
        let stats = report.stats
        print(
            "Bị chặn vì chưa đủ thời gian ở trang: \(stats.blockedByDwell); vì vừa bấm tay: \(stats.blockedByManual); "
                + "mất dấu: \(stats.lost)")
    }

    static func sweep(
        pages: [LyricFollower.Page], heard: [LyricFollowEvaluation.Heard], truth: [LyricFollowEvaluation.Transition]
    ) {
        print("tail head gợi_ý tự_chuyển | gợi ý đúng/sớm/sai | tự chuyển đúng/sớm/sai")
        for tail in [2, 3, 4] {
            for head in [2, 3] {
                for hint in [0.4, 0.5, 0.6] {
                    for auto in [0.7, 0.8, 0.9] {
                        var limits = LyricFollower.Limits()
                        limits.tailWords = tail
                        limits.headWords = head
                        limits.hintConfidence = hint
                        limits.autoConfidence = auto
                        let report = LyricFollowEvaluation.run(pages: pages, heard: heard, truth: truth, limits: limits)
                        let h = report.hint
                        let a = report.advance
                        print(
                            "\(tail) \(head) \(hint) \(auto) | \(h.correct)/\(h.early)/\(h.wrong) | "
                                + "\(a.correct)/\(a.early)/\(a.wrong)")
                    }
                }
            }
        }
    }
}
