import Foundation

/// Lệch tiếng của clip (Phuoc 2026-12-30): cách dời rãnh tiếng so với rãnh hình khi dựng bản phát.
///
/// Giờ của bản phát là giờ của hình (hình đặt ở 0), nên tua, mốc, lặp, máy con không phải bù gì. Chỉ rãnh tiếng dời:
/// tiếng trễ (dương) thì đặt tiếng ở `offset`, cắt đuôi cho vừa độ dài hình; tiếng sớm (âm) thì bỏ đầu tiếng `|offset|`
/// giây, đặt ở 0. Đầu (hoặc cuối) bản phát im đúng phần lệch.
public struct AudioOffsetPlan: Sendable, Hashable {
    /// Giây trong tệp gốc bắt đầu lấy tiếng.
    public var sourceStart: Double
    /// Giây trong bản phát đặt tiếng.
    public var insertAt: Double
    /// Số giây tiếng lấy.
    public var length: Double

    public init(sourceStart: Double, insertAt: Double, length: Double) {
        self.sourceStart = sourceStart
        self.insertAt = insertAt
        self.length = length
    }

    /// Kế hoạch cho clip dài `duration` giây (độ dài hình), tiếng dài `audioDuration` (thiếu thì bằng hình), lệch
    /// `milliseconds`. `nil`: không cần dời (lệch 0, số hỏng, hay lệch nuốt hết tiếng), phát tệp gốc như cũ.
    public static func make(milliseconds: Int, duration: Double, audioDuration: Double? = nil) -> AudioOffsetPlan? {
        guard milliseconds != 0, duration.isFinite, duration > 0 else { return nil }
        let audio = audioDuration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? duration
        let shift = Double(milliseconds) / 1000
        let plan: AudioOffsetPlan
        if shift > 0 {
            plan = AudioOffsetPlan(sourceStart: 0, insertAt: shift, length: min(audio, duration - shift))
        } else {
            let skip = -shift
            plan = AudioOffsetPlan(sourceStart: skip, insertAt: 0, length: min(audio - skip, duration))
        }
        return plan.length > 0.01 ? plan : nil
    }
}

/// `MediaLocator` biết thêm Lệch tiếng của từng media. Bên tìm tệp nào không có (máy con, ảnh thu nhỏ) thì clip phát
/// không lệch.
public protocol MediaAudioOffsetLocator: MediaLocator {
    /// Lệch tiếng (mili giây) của `id`, 0 khi không lệch. Gọi từ luồng chính lúc mở clip; không chờ.
    func audioOffsetMilliseconds(for id: MediaID) -> Int
}
