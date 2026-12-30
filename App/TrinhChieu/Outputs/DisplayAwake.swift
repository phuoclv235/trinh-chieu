import CoreModel
import Foundation
import os

/// Giữ máy và màn hình thức khi đang có đầu ra (N4). Buổi nhóm có khi cả tiếng không ai chạm chuột hay phím; không giữ
/// thì macOS tắt màn theo cài đặt của máy, LED và màn hình nhắc tối theo.
///
/// Chỉ xin khi cần và trả ngay khi hết đầu ra, để máy vẫn ngủ bình thường ngoài giờ nhóm.
@MainActor final class DisplayAwake {
    /// Những gì ``OutputRouter`` đang giữ trên màn.
    struct Demand: Equatable {
        /// Số màn đang gắn đầu ra (LED, màn hình nhắc).
        var displayOutputs = 0
        /// Nút LIVE tắt và đang giữ màn LED đen: màn ngủ thì bộ xử lý LED báo mất tín hiệu.
        var holdsBlack = false
        /// Cửa sổ phát đang mở (Zoom chia sẻ cửa sổ này).
        var broadcastWindow = false

        var needsAwake: Bool { displayOutputs > 0 || holdsBlack || broadcastWindow }
    }

    private(set) var isHeld = false
    private var token: (any NSObjectProtocol)?
    private let begin: @MainActor () -> any NSObjectProtocol
    private let end: @MainActor (any NSObjectProtocol) -> Void
    private let logger = Logger(.output, "DisplayAwake")

    init(
        begin: @escaping @MainActor () -> any NSObjectProtocol = {
            ProcessInfo.processInfo.beginActivity(
                // giữ tiếng Việt: lý do giữ màn sáng, chỉ hiện ở pmset
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "Đang có đầu ra trình chiếu")
        },
        end: @escaping @MainActor (any NSObjectProtocol) -> Void = { ProcessInfo.processInfo.endActivity($0) }
    ) {
        self.begin = begin
        self.end = end
    }

    /// Xin hoặc trả quyền giữ thức cho khớp `demand`; gọi lại nhiều lần với cùng nhu cầu thì không làm gì.
    func update(_ demand: Demand) {
        if demand.needsAwake, token == nil {
            token = begin()
            isHeld = true
            logger.notice("Giữ màn hình thức: bật")
        } else if !demand.needsAwake, let held = token {
            end(held)
            token = nil
            isHeld = false
            logger.notice("Giữ màn hình thức: tắt")
        }
    }
}
