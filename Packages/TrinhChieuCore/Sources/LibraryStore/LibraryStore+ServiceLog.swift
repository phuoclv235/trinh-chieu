import CoreModel
import Foundation

/// Nhật ký buổi nhóm đang ghi.
struct ServiceLogState {
    var log: ServiceLog
    /// `logs/<yyyy-mm-dd>-<uuid>.json`.
    var relativePath: String
    /// Có sự kiện chưa ghi xuống đĩa.
    var hasUnwrittenEvents: Bool
}

extension LibraryStore: ServiceLogSink {
    /// Ghi một sự kiện vào nhật ký buổi nhóm hiện tại (chưa có thì mở nhật ký mới). Đĩa được ghi theo lô mỗi
    /// 5 giây và khi ``flush()``.
    public func record(_ event: ServiceLogEvent) {
        record(event, planID: nil)
    }

    /// Nghỉ quá chừng này giữa hai sự kiện thì sự kiện sau mở nhật ký mới: app chạy qua nhiều buổi nhóm không gộp
    /// vào một nhật ký (dò lỗi 25/12, T9).
    static let serviceLogIdleGap: TimeInterval = 6 * 3600

    /// Ghi một sự kiện kèm chương trình đang lên màn. Mở nhật ký mới khi chưa có, khi chương trình lên màn đổi (để Xem
    /// lại buổi nhóm có thời lượng dự kiến, số lệch giờ của đúng chương trình), hoặc khi đã nghỉ quá
    /// ``serviceLogIdleGap``. Sự kiện không kèm chương trình (Kinh Thánh tự do…) ghi vào nhật ký đang mở.
    public func record(_ event: ServiceLogEvent, planID: UUID?) {
        if let current = serviceLog {
            let lastAt = current.log.events.last?.at ?? current.log.startedAt
            let idle = event.at.timeIntervalSince(lastAt) > Self.serviceLogIdleGap
            if !idle, current.log.planID == nil, let planID {
                // Nhật ký mở trước khi có chương trình lên màn (Kinh Thánh tự do, nhạc chờ): nhận chương trình đó.
                serviceLog?.log.planID = planID
            } else if idle || (planID != nil && planID != current.log.planID) {
                beginServiceLog(planID: planID ?? current.log.planID, startedAt: event.at)
            }
        } else {
            beginServiceLog(planID: planID, startedAt: event.at)
        }
        serviceLog?.log.events.append(event)
        serviceLog?.hasUnwrittenEvents = true
        scheduleServiceLogWrite()
    }

    /// Mở nhật ký mới cho một chương trình buổi nhóm; nhật ký trước được ghi nốt.
    public func beginServiceLog(planID: UUID?) {
        beginServiceLog(planID: planID, startedAt: configuration.now())
    }

    /// Nhật ký buổi nhóm đang ghi, nếu có.
    public var currentServiceLog: ServiceLog? {
        serviceLog?.log
    }

    private func beginServiceLog(planID: UUID?, startedAt: Date) {
        writeServiceLogNow()
        let day = FileTimestamp.day(from: startedAt, timeZone: configuration.timeZone)
        let path = "\(LibraryLayout.logsDirectory)/\(day)-\(UUID().uuidString).json"
        serviceLog = ServiceLogState(
            log: ServiceLog(planID: planID, startedAt: startedAt), relativePath: path, hasUnwrittenEvents: false)
    }

    private func scheduleServiceLogWrite() {
        guard serviceLogTask == nil else { return }
        let interval = configuration.serviceLogInterval
        serviceLogTask = Task { [weak self] in
            do {
                try await Task.sleep(for: interval)
            } catch {
                return
            }
            self?.serviceLogTask = nil
            self?.writeServiceLogNow()
        }
    }

    /// Ghi nhật ký hiện tại nếu có sự kiện chưa ghi (cả tệp, nguyên tử). Mã hoá ở nền: nhật ký dài (hàng chục nghìn
    /// sự kiện) không làm đứng luồng chính mỗi 5 giây (dò lỗi 25/12, T11).
    func writeServiceLogNow() {
        serviceLogTask?.cancel()
        serviceLogTask = nil
        guard var state = serviceLog, state.hasUnwrittenEvents else { return }
        state.hasUnwrittenEvents = false
        serviceLog = state
        let path = state.relativePath
        let log = state.log
        writeData(
            encoding: { try DocumentCoding.encode(log) }, to: path,
            onFailure: { [weak self] in
                guard self?.serviceLog?.relativePath == path else { return }
                self?.serviceLog?.hasUnwrittenEvents = true
            })
    }
}
