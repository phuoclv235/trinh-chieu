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

    /// Lịch cập nhật cho `TimelineView` của giao diện: như `.periodic(from: .now, by:)`; bật `TC_DIAG_NO_CLOCKS` thì
    /// mỗi giờ một lần.
    static func periodic(by interval: TimeInterval) -> PeriodicTimelineSchedule {
        .periodic(from: .now, by: noClocks ? 3_600 : interval)
    }

    private static func flag(_ name: String) -> Bool {
        ProcessInfo.processInfo.environment[name] == "1"
    }
}
