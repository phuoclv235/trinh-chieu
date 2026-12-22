import Foundation
import SwiftUI

/// Công tắc chẩn đoán để tách phần CPU lúc đứng yên (T1.16 PR 1). Chỉ đọc biến môi trường lúc khởi động, không có
/// trên giao diện, mặc định tắt hết (hành vi không đổi). `scripts/do-cpu-canh-tinh.sh` bật từng công tắc.
///
/// - `TC_DIAG_NO_PREVIEW=1`: không vẽ ô xem trước (đặt trong lõi dựng hình).
/// - `TC_DIAG_NO_KEEPWARM=1`: cảnh đứng yên không đưa lại khung giữ ấm (đặt trong lõi dựng hình).
/// - `TC_DIAG_NO_CLOCKS=1`: mọi đồng hồ, chỉ báo đổi theo giờ của giao diện thôi cập nhật.
/// - `TC_DIAG_NO_OUTPUTS=1`: không gắn đầu ra màn hình nào.
enum DiagnosticSwitches {
    static let noClocks = flag("TC_DIAG_NO_CLOCKS")
    static let noOutputs = flag("TC_DIAG_NO_OUTPUTS")

    /// Lịch cập nhật cho `TimelineView` của giao diện: mỗi `interval` giây, **khớp mốc chung** (``AlignedSchedule``);
    /// bật `TC_DIAG_NO_CLOCKS` thì mỗi giờ một lần.
    static func periodic(by interval: TimeInterval) -> AlignedSchedule {
        AlignedSchedule(interval: noClocks ? 3_600 : interval)
    }

    private static func flag(_ name: String) -> Bool {
        ProcessInfo.processInfo.environment[name] == "1"
    }
}

/// Lịch định kỳ khớp mốc chung (T1.16, gộp hẹn giờ): mọi mốc là bội của `interval` tính từ mốc gốc của `Date`, nên
/// các đồng hồ cùng nhịp trên màn điều khiển (đồng hồ, giờ còn lại, đèn trạng thái) đổi cùng một lúc trong một lần
/// cập nhật giao diện, thay vì mỗi cái thức máy một lần lệch nhau như `.periodic(from: .now, by:)`. Mốc đầu là bội
/// gần nhất không sau lúc bắt đầu, nên đồng hồ hiện đúng giây hiện tại ngay.
struct AlignedSchedule: TimelineSchedule {
    let interval: TimeInterval

    init(interval: TimeInterval) {
        self.interval = interval > 0 && interval.isFinite ? interval : 1
    }

    /// Mốc khớp gần nhất không sau `date`.
    func alignedStart(_ date: Date) -> Date {
        let seconds = date.timeIntervalSinceReferenceDate
        return Date(timeIntervalSinceReferenceDate: (seconds / interval).rounded(.down) * interval)
    }

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        let step = interval
        return sequence(first: alignedStart(startDate)) { $0.addingTimeInterval(step) }
    }
}
