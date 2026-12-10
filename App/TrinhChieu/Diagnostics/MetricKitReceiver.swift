import CoreModel
import Foundation
import LibraryStore
import MetricKit

/// Nhận báo cáo chẩn đoán của macOS qua MetricKit (TR.4 PR 2): crash, treo, CPU, ghi đĩa.
///
/// JSON gốc lưu vào `Diagnostics/metrickit/` (giữ 20 tệp mới nhất, cùng báo cáo giao lại thì bỏ qua), crash và treo
/// thêm một dòng tóm tắt vào nhật ký sự cố. macOS thường giao báo cáo trễ (lần mở sau hoặc hôm sau), và chỉ khi máy
/// cho phép chia sẻ chẩn đoán; không nhận được gì thì nhật ký vẫn có phần do bộ canh luồng chính ghi.
///
/// Dữ liệu chỉ nằm trên máy, không gửi đi đâu.
final class MetricKitReceiver: NSObject, MXMetricManagerSubscriber, Sendable {
    private let log: IncidentLog
    private let appVersion: String
    private let osVersion: String

    init(log: IncidentLog, appVersion: String, osVersion: String) {
        self.log = log
        self.appVersion = appVersion
        self.osVersion = osVersion
        super.init()
    }

    /// Đăng ký nhận báo cáo, và xử lý các báo cáo macOS đã giao trước khi đăng ký.
    @MainActor func start() {
        let manager = MXMetricManager.shared
        manager.add(self)
        handle(manager.pastDiagnosticPayloads)
    }

    @MainActor func stop() {
        MXMetricManager.shared.remove(self)
    }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        handle(payloads)
    }

    /// Chép JSON và tóm tắt ra kiểu thuần rồi giao cho hàng đợi nền của nhật ký; không đọc ghi đĩa ở đây.
    private func handle(_ payloads: [MXDiagnosticPayload]) {
        for payload in payloads {
            let data = payload.jsonRepresentation()
            guard !data.isEmpty else { continue }
            let at = payload.timeStampEnd
            var records: [IncidentRecord] = []
            for _ in payload.crashDiagnostics ?? [] {
                records.append(
                    IncidentRecord(kind: .crashReport, startedAt: at, appVersion: appVersion, osVersion: osVersion))
            }
            for hang in payload.hangDiagnostics ?? [] {
                let seconds = hang.hangDuration.converted(to: .seconds).value
                records.append(
                    IncidentRecord(
                        kind: .hangReport, startedAt: at, duration: seconds.isFinite ? seconds : nil,
                        appVersion: appVersion, osVersion: osVersion))
            }
            log.recordMetricKitPayload(data, records: records)
        }
    }
}
