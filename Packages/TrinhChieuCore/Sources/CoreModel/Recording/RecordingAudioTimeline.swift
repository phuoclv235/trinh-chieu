import Foundation

/// Dòng thời gian tiếng của bản ghi (TG.1 PR 2). Thuần, đếm theo mẫu 48 kHz tính từ khung hình đầu.
///
/// Giữ hình và tiếng khớp khi thiết bị tiếng trồi sụt: gói tiếng tới muộn hơn chỗ đang ghi quá ``gapFrames`` thì chèn
/// tiếng im cho đủ; tới sớm (chồng lên phần đã ghi) quá ``overlapFrames`` thì bỏ phần chồng; lệch trong hai ngưỡng thì
/// ghi nối tiếp (hút rung nhịp nhỏ). Thiết bị rút hẳn: mỗi khung hình hỏi ``video(at:)``, im quá ``staleFrames`` thì
/// chèn tiếng im tới cách khung hình ``lagFrames``, để khi tiếng có lại thì nối đúng chỗ. Đồng hồ thiết bị trôi so với
/// đồng hồ máy: lệch dồn tới ngưỡng thì cũng được chèn hoặc bỏ theo hai luật trên.
public struct RecordingAudioTimeline: Sendable, Equatable {
    public static let sampleRate = 48_000
    /// 20 ms: gói tới muộn hơn chừng này thì chèn tiếng im.
    public static let gapFrames: Int64 = 960
    /// 40 ms: gói chồng lên phần đã ghi quá chừng này thì bỏ phần chồng.
    public static let overlapFrames: Int64 = 1_920
    /// 0,5 giây không có tiếng thì coi như mất thiết bị và tự chèn tiếng im.
    public static let staleFrames: Int64 = 24_000
    /// Tiếng im tự chèn dừng cách khung hình 0,25 giây, chừa chỗ cho gói đang trên đường tới.
    public static let lagFrames: Int64 = 12_000

    /// Một việc của bộ ghi.
    public enum Step: Sendable, Equatable {
        /// Ghi chừng này mẫu im.
        case silence(Int64)
        /// Ghi `count` mẫu của gói, bỏ `skip` mẫu đầu.
        case samples(skip: Int, count: Int)
    }

    /// Mốc (giây, đồng hồ máy) của mẫu số 0; `nil` khi chưa bắt đầu.
    public private(set) var origin: Double?
    /// Số mẫu đã ghi, cũng là chỉ số mẫu kế tiếp.
    public private(set) var written: Int64 = 0
    /// Tổng số mẫu im đã chèn.
    public private(set) var insertedSilence: Int64 = 0

    public init() {}

    /// Bắt đầu tại khung hình đầu của bản ghi.
    public mutating func begin(at time: Double) {
        guard time.isFinite else { return }
        origin = time
        written = 0
        insertedSilence = 0
    }

    /// Gói `frames` mẫu có mẫu đầu ở `time` (đã cộng bù trễ tiếng).
    public mutating func audio(at time: Double, frames: Int) -> [Step] {
        guard let origin, frames > 0, time.isFinite else { return [] }
        let index = Int64(((time - origin) * Double(Self.sampleRate)).rounded())
        let end = index + Int64(frames)
        guard end > written else { return [] }
        var steps: [Step] = []
        var skip = 0
        if index > written + Self.gapFrames {
            let fill = index - written
            steps.append(.silence(fill))
            written += fill
            insertedSilence += fill
        } else if index < written - Self.overlapFrames || index < 0 {
            skip = Int(min(Int64(frames), max(written - index, -index)))
        }
        let count = frames - skip
        guard count > 0 else { return steps }
        steps.append(.samples(skip: skip, count: count))
        written += Int64(count)
        return steps
    }

    /// Khung hình ở `time`: số mẫu im cần chèn ngay (0 khi tiếng vẫn đều).
    public mutating func video(at time: Double) -> Int64 {
        guard let origin, time.isFinite else { return 0 }
        let index = Int64(((time - origin) * Double(Self.sampleRate)).rounded())
        guard index - written > Self.staleFrames else { return 0 }
        let fill = index - Self.lagFrames - written
        guard fill > 0 else { return 0 }
        written += fill
        insertedSilence += fill
        return fill
    }
}
