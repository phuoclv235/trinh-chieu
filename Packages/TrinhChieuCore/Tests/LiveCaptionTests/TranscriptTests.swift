import CorruptCorpus
import Foundation
import Testing

@testable import LiveCaption

/// TA.3: Bản chép buổi nhóm. Câu tự đặt, không lấy từ bài giảng thật.
@Suite("Bản chép buổi nhóm: mã hoá, phụ đề, văn bản song ngữ")
struct TranscriptTests {
    let t0 = Date(timeIntervalSince1970: 1_795_000_000)

    func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

    func source(
        _ text: String, _ start: Double, _ end: Double, _ language: CaptionLanguage = .vietnamese, id: UUID = UUID()
    )
        -> TranscriptEntry
    {
        TranscriptEntry(
            kind: .source, at: at(end), start: at(start), end: at(end), language: language, text: text, unitID: id)
    }

    func translation(
        _ text: String, _ start: Double, _ language: CaptionLanguage = .english, unit: UUID? = nil, line: UUID? = nil
    )
        -> TranscriptEntry
    {
        TranscriptEntry(
            kind: .translation, at: at(start), start: at(start), language: language, text: text, unitID: unit,
            lineID: line ?? UUID())
    }

    func encode(_ entries: [TranscriptEntry]) -> Data {
        entries.reduce(into: Data()) { $0.append(TranscriptCoding.encodeLine($1)) }
    }

    @Test("Mã hoá rồi đọc lại 1 000 dòng: bằng nhau; khoá theo thứ tự cố định")
    func roundTrip() {
        var entries: [TranscriptEntry] = []
        for index in 0..<1_000 {
            let id = UUID()
            entries.append(source("Câu thứ \(index)", Double(index) * 2, Double(index) * 2 + 1.5, id: id))
            if index % 2 == 0 { entries.append(translation("Line \(index)", Double(index) * 2 + 1.6, unit: id)) }
        }
        entries = Array(entries.prefix(1_000))
        let document = TranscriptCoding.decode(encode(entries))
        #expect(encode(document.entries) == encode(entries))
        #expect(document.skipped == 0)
        #expect(document.languages == [.vietnamese, .english])
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let line = String(
            decoding: TranscriptCoding.encodeLine(
                TranscriptEntry(
                    kind: .source, at: at(0.125), start: at(0), end: at(0.125), language: .vietnamese, text: "Xin chào",
                    unitID: id)), as: UTF8.self)
        #expect(
            line
                == #"{"at":"2026-11-18T11:06:40.125Z","end":"2026-11-18T11:06:40.125Z","kind":"source","language":"vi","start":"2026-11-18T11:06:40.000Z","text":"Xin chào","unitID":"00000000-0000-0000-0000-000000000001"}"#
                + "\n")
    }

    @Test("Tệp hỏng: cắt cụt, rác giữa tệp, dòng dài 5 MB, UTF-8 sai: không sập, dòng lành còn")
    func corrupt() {
        let entries = (0..<20).map { source("Câu \($0)", Double($0), Double($0) + 0.5) }
        let sample = encode(entries)
        for variant in CorruptCorpus.variants(of: sample) {
            let document = TranscriptCoding.decode(variant.data)
            let texts = Set(entries.map(\.text))
            #expect(document.entries.allSatisfy { texts.contains($0.text) || $0.text.hasPrefix("Câu") })
        }
        var mixed = encode(Array(entries.prefix(5)))
        mixed.append(Data("rác không phải json\n".utf8))
        mixed.append(Data([0xFF, 0xFE, 0x80, 0x0A]))
        mixed.append(Data(repeating: 0x61, count: 5 * 1_024 * 1_024))
        mixed.append(0x0A)
        mixed.append(encode(Array(entries.suffix(5))))
        let cut = encode([entries[0]]).dropLast(10)
        mixed.append(cut)
        let document = TranscriptCoding.decode(mixed)
        #expect(document.entries.count == 10)
        #expect(document.skipped == 4)
        #expect(TranscriptCoding.decode(Data()).entries.isEmpty)
        #expect(TranscriptCoding.decode(sample, maxEntries: 5).skipped == 15)
    }

    @Test("Dòng cùng lineID lặp: giữ bản sau")
    func revisedLine() {
        let line = UUID()
        let document = TranscriptCoding.decode(
            encode([
                translation("Bản đầu", 1, line: line), translation("Khác", 2), translation("Bản sửa", 1.5, line: line),
            ]))
        #expect(document.entries.map(\.text) == ["Bản sửa", "Khác"])
    }

    @Test("SRT, VTT mẫu so từng byte")
    func srtAndVtt() {
        let cues = [
            SubtitleCue(index: 1, start: 1, end: 2.5, text: "Xin chào"),
            SubtitleCue(index: 2, start: 62.345, end: 65, text: "Hai dòng\nnè"),
        ]
        #expect(
            TranscriptExport.srt(cues)
                == "1\r\n00:00:01,000 --> 00:00:02,500\r\nXin chào\r\n\r\n2\r\n00:01:02,345 --> 00:01:05,000\r\nHai dòng\r\nnè\r\n\r\n"
        )
        #expect(
            TranscriptExport.vtt(cues)
                == "WEBVTT\n\n1\n00:00:01.000 --> 00:00:02.500\nXin chào\n\n2\n00:01:02.345 --> 00:01:05.000\nHai dòng\nnè\n\n"
        )
    }

    @Test("Không chồng giờ: 500 dòng ngẫu nhiên có hạt giống")
    func noOverlap() {
        var random = SplitMix64(seed: 17)
        var time = 0.0
        var entries: [TranscriptEntry] = []
        for index in 0..<500 {
            time += Double(random.next() % 4_000) / 1_000
            let length = Int(random.next() % 200) + 1
            let text = String(repeating: "chữ ", count: length / 4 + 1)
            if index % 3 == 0 {
                entries.append(
                    TranscriptEntry(kind: .mark, at: at(time), text: "Tạm dừng", note: TranscriptEntry.pauseNote))
            }
            entries.append(translation(text, time))
        }
        let cues = TranscriptExport.cues(TranscriptCoding.decode(encode(entries)), language: .english, origin: t0)
        #expect(!cues.isEmpty)
        for pair in zip(cues, cues.dropFirst()) {
            #expect(pair.0.end <= pair.1.start)
            #expect(pair.0.start < pair.0.end)
        }
        #expect(cues.map(\.index) == Array(1...cues.count))
    }

    @Test("Dòng dài 300 ký tự tiếng Việt: tách đúng trần, không cắt giữa chữ, giữ tổng thời gian")
    func longLine() {
        let words = [
            "Hội", "Thánh", "cùng", "nhau", "ca", "ngợi", "danh", "Chúa", "trong", "buổi", "nhóm", "Chúa", "Nhật.",
        ]
        var text = ""
        var index = 0
        while text.count < 300 {
            text += (text.isEmpty ? "" : " ") + words[index % words.count]
            index += 1
        }
        let entry = source(text, 0, 20)
        let cues = TranscriptExport.cues(TranscriptCoding.decode(encode([entry])), language: .vietnamese, origin: t0)
        #expect(cues.count >= 4)
        let allWords = Set(words)
        for cue in cues {
            let lines = cue.text.split(separator: "\n")
            #expect(lines.count <= 2)
            #expect(cue.text.replacingOccurrences(of: "\n", with: " ").count <= 84)
            for word in cue.text.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
                #expect(allWords.contains(String(word)))
            }
        }
        #expect(abs(cues.first!.start - 0) < 0.001)
        #expect(abs(cues.last!.end - 20) < 0.001)
    }

    @Test("Mốc gốc giữa buổi: dòng trước bị bỏ, mốc đầu không âm")
    func originMidway() {
        let entries = [source("Một", 0, 3), source("Hai", 9, 12), source("Ba", 20, 22)]
        let cues = TranscriptExport.cues(
            TranscriptCoding.decode(encode(entries)), language: .vietnamese, origin: at(10))
        #expect(cues.map(\.text) == ["Hai", "Ba"])
        #expect(cues[0].start == 0)
        #expect(abs(cues[0].end - 2) < 0.001)
    }

    @Test("Tạm dừng rồi Tiếp tục cách 10 phút: không phụ đề nào vắt qua")
    func pauseStopsCue() {
        let entries = [
            translation("Câu trước khi tạm dừng", 0),
            TranscriptEntry(kind: .mark, at: at(1), text: "Tạm dừng", note: TranscriptEntry.pauseNote),
            TranscriptEntry(kind: .mark, at: at(601), text: "Tiếp tục", note: TranscriptEntry.resumeNote),
            translation("Sau", 602),
        ]
        let cues = TranscriptExport.cues(TranscriptCoding.decode(encode(entries)), language: .english, origin: t0)
        #expect(cues.count == 2)
        #expect(cues[0].end <= 1)
        #expect(cues[1].start >= 602)
    }

    @Test("Mốc tạm dừng ghi lúc app tiếng Anh vẫn chặn phụ đề khi xuất ở tiếng Việt (P11)")
    func pauseInOtherLanguage() {
        let entries = [
            translation("Câu trước khi tạm dừng", 0),
            TranscriptEntry(kind: .mark, at: at(1), text: "Pause", note: "Pause"),
            translation("Sau", 602),
        ]
        let cues = TranscriptExport.cues(TranscriptCoding.decode(encode(entries)), language: .english, origin: t0)
        #expect(cues.first?.end ?? 99 <= 1)
        #expect(TranscriptEntry.isPauseNote("Tạm dừng"))
        #expect(!TranscriptEntry.isPauseNote("Tiếp tục"))
    }

    @Test("Câu dịch dài chia nhiều phần chung một mốc: phụ đề giữ đủ chữ, không chỉ phần cuối (K4)")
    func partsShareTime() {
        let entries = [
            translation("God so loved the world that he gave", 0),
            translation("his one and only Son, that whoever believes", 0),
            translation("in him shall not perish", 0),
            translation("Amen", 20),
        ]
        let cues = TranscriptExport.cues(TranscriptCoding.decode(encode(entries)), language: .english, origin: t0)
        let all = cues.map(\.text).joined(separator: " ").replacingOccurrences(of: "\n", with: " ")
        #expect(all.contains("God so loved"))
        #expect(all.contains("his one and only Son"))
        #expect(all.contains("shall not perish"))
        #expect(cues.allSatisfy { $0.end - $0.start >= 0.05 })
    }

    @Test("Văn bản song ngữ: ghép theo unitID, thiếu thì theo thời gian")
    func bilingualText() {
        let a = UUID()
        let b = UUID()
        let entries = [
            source("Chúa yêu thương chúng ta", 0, 2, id: a),
            source("Hãy cầu nguyện", 3, 4, id: b),
            translation("Let us pray", 4.5, unit: b),
            translation("God loves us", 5, unit: a),
            source("Amen", 6, 7, .english),
            translation("A-men", 7.5, .vietnamese),
            TranscriptEntry(kind: .mark, at: at(8), text: "Người nói mới", note: TranscriptEntry.newSpeakerNote),
        ]
        let text = TranscriptExport.text(TranscriptCoding.decode(encode(entries)), timeZone: .gmt)
        #expect(
            text == """
                [11:06:40] Chúa yêu thương chúng ta
                    → God loves us

                [11:06:43] Hãy cầu nguyện
                    → Let us pray

                [11:06:46] Amen
                    → A-men

                --- Người nói mới · 11:06:48 ---

                """)
        let markdown = TranscriptExport.markdown(TranscriptCoding.decode(encode(entries)), timeZone: .gmt)
        #expect(markdown.contains("| 11:06:40 | Chúa yêu thương chúng ta | God loves us |"))
    }

    @Test("--> và <b> trong lời không phá tệp")
    func escaping() {
        let cues = [SubtitleCue(index: 1, start: 0, end: 1, text: "a --> b <b>đậm</b> & c")]
        #expect(TranscriptExport.srt(cues).contains("a -> b <b>đậm</b> & c"))
        #expect(TranscriptExport.vtt(cues).contains("a -&gt; b &lt;b&gt;đậm&lt;/b&gt; &amp; c"))
        #expect(TranscriptExport.vtt(cues).components(separatedBy: "-->").count == 2)
    }

    @Test("Bộ ghi: dòng mới, dòng đổi chữ, bỏ passthrough, tìm câu gốc qua mã phần tách")
    func recorder() {
        var recorder = TranscriptRecorder(direction: "vi→en", startedAt: t0)
        var data = recorder.header()
        let unit = SourceUnit(
            id: UUID(), sequence: 0, language: .vietnamese, text: "Xin chào", startTime: 1, endTime: 2, segmentIDs: [])
        data.append(recorder.source(unit, sessionStart: t0))
        let part = CaptionComposer.partID(unit.id, index: 1)
        let frame = CaptionFrame(lines: [
            .english: [
                CaptionLine(id: unit.id, text: "Hello", readyAt: at(2.5)),
                CaptionLine(id: part, text: "there", readyAt: at(2.6)),
            ],
            .vietnamese: [CaptionLine(id: UUID(), text: "Xin chào", origin: .passthrough, readyAt: at(2.5))],
        ])
        data.append(recorder.frame(frame, at: at(2.6)))
        #expect(recorder.frame(frame, at: at(2.7)).isEmpty)
        var revised = frame
        revised.lines[.english]?[0].text = "Hello everyone"
        data.append(recorder.frame(revised, at: at(3)))
        data.append(recorder.mark(TranscriptEntry.pauseNote, at: at(4)))
        let document = TranscriptCoding.decode(data)
        #expect(document.header?.text == "vi→en")
        #expect(document.entries.map(\.text) == ["Xin chào", "Hello everyone", "there", "Tạm dừng"])
        #expect(document.entries[1].unitID == unit.id)
        #expect(document.entries[2].unitID == unit.id)
        #expect(document.entries[0].start == at(1))
    }
}

/// TA.3: buổi 3 giờ. Chạy riêng (tên có "PerformanceTests").
@Suite("Bản chép buổi nhóm: hiệu năng", .serialized)
struct TranscriptPerformanceTests {
    @Test("20 000 dòng đọc và dựng SRT dưới 1 giây (bản debug; đặc tả 300 ms cho bản phát hành)")
    func threeHours() {
        let t0 = Date(timeIntervalSince1970: 1_795_000_000)
        var data = Data()
        for index in 0..<20_000 {
            let time = t0.addingTimeInterval(Double(index) * 0.5)
            data.append(
                TranscriptCoding.encodeLine(
                    TranscriptEntry(
                        kind: index % 2 == 0 ? .source : .translation, at: time, start: time,
                        language: index % 2 == 0 ? .vietnamese : .english,
                        text: "Một câu thử số \(index) trong buổi nhóm",
                        lineID: index % 2 == 0 ? nil : UUID())))
        }
        let clock = ContinuousClock()
        let start = clock.now
        let document = TranscriptCoding.decode(data)
        let decoded = clock.now
        let srt = TranscriptExport.srt(TranscriptExport.cues(document, language: .english, origin: t0))
        let elapsed = start.duration(to: clock.now)
        FileHandle.standardError.write(
            Data("ĐO HIỆU NĂNG: bản chép 20000 dòng \(elapsed) (đọc \(start.duration(to: decoded)))\n".utf8))
        #expect(!srt.isEmpty)
        #expect(elapsed < .seconds(1))
    }
}
