import Foundation

/// Giữ trạng thái "dòng nào đã ghi" của Bản chép buổi nhóm (TA.3) để App chỉ việc nối `Data` vào tệp `.jsonl`.
/// Thuần, không đụng đĩa, không lớn dần: nhớ tối đa ``memory`` mã dòng mỗi ngôn ngữ và ``memory`` câu gốc gần nhất.
public struct TranscriptRecorder: Sendable {
    public static let memory = 64

    public let direction: String
    public let startedAt: Date
    private var recentUnits: [UUID] = []
    private var shown: [CaptionLanguage: [(id: UUID, text: String)]] = [:]

    public init(direction: String, startedAt: Date) {
        self.direction = direction
        self.startedAt = startedAt
    }

    /// Dòng đầu tệp: hướng dịch và phiên bản định dạng.
    public mutating func header() -> Data {
        TranscriptCoding.encodeLine(
            TranscriptEntry(
                kind: .header, at: startedAt, text: direction, note: "\(TranscriptCoding.version)"))
    }

    /// Một câu lời gốc. `SourceUnit.startTime` là giây của phiên: mốc thật là `sessionStart + startTime`.
    public mutating func source(_ unit: SourceUnit, sessionStart: Date, speaker: String? = nil, at now: Date? = nil)
        -> Data
    {
        remember(unit: unit.id)
        let start = sessionStart.addingTimeInterval(unit.startTime.isFinite ? max(0, unit.startTime) : 0)
        let end = sessionStart.addingTimeInterval(unit.endTime.isFinite ? max(unit.startTime, unit.endTime) : 0)
        return TranscriptCoding.encodeLine(
            TranscriptEntry(
                kind: .source, at: now ?? end, start: start, end: max(start, end), language: unit.language,
                text: unit.text, unitID: unit.id, speaker: speaker))
    }

    /// So khung mới với các dòng đã ghi theo `CaptionLine.id`; chỉ trả dòng mới hoặc dòng đổi chữ. Dòng lời gốc đi
    /// thẳng (`passthrough`) không ghi lại vì đã có ở dòng `source`.
    public mutating func frame(_ frame: CaptionFrame, at now: Date) -> Data {
        var data = Data()
        for language in frame.lines.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            for line in frame.lines[language] ?? [] {
                if case .passthrough = line.origin { continue }
                var known = shown[language] ?? []
                if let index = known.firstIndex(where: { $0.id == line.id }) {
                    guard known[index].text != line.text else { continue }
                    known[index].text = line.text
                } else {
                    known.append((line.id, line.text))
                    if known.count > Self.memory { known.removeFirst(known.count - Self.memory) }
                }
                shown[language] = known
                let unit = CaptionComposer.unitID(ofLine: line.id, candidates: recentUnits.reversed())
                data.append(
                    TranscriptCoding.encodeLine(
                        TranscriptEntry(
                            kind: .translation, at: now, start: line.readyAt, language: language, text: line.text,
                            unitID: unit, lineID: line.id)))
            }
        }
        return data
    }

    /// Dòng đánh dấu: ``TranscriptEntry/pauseNote``, ``TranscriptEntry/resumeNote``,
    /// ``TranscriptEntry/newSpeakerNote``, ``TranscriptEntry/directionNote``.
    public mutating func mark(_ note: String, at now: Date) -> Data {
        TranscriptCoding.encodeLine(TranscriptEntry(kind: .mark, at: now, text: note, note: note))
    }

    private mutating func remember(unit: UUID) {
        recentUnits.append(unit)
        if recentUnits.count > Self.memory { recentUnits.removeFirst(recentUnits.count - Self.memory) }
    }
}
