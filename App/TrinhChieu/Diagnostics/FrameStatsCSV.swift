import CoreModel
import Foundation
import RenderEngine
import os

/// Ghi số đo khung hình mỗi giây ra tệp CSV để đo dưới tải họp (TR.7 PR 1) và lúc đứng yên (T1.16).
///
/// Chỉ bật bằng biến môi trường `TC_DIAG_FRAME_CSV=<đường dẫn tệp>` lúc khởi động (`scripts/do-zoom-tai.sh` đặt);
/// không có trên giao diện. Ghi trên hàng đợi nền, lỗi ghi chỉ làm tắt việc ghi (một dòng nhật ký), không ảnh hưởng
/// trình chiếu. Mỗi dòng một đầu ra trong một giây:
/// `unix_time,output,role,refresh_hz,presented,dropped,not_presented,late,gpu_p95_ms,callback_p50_ms,callback_p95_ms,`
/// `pipeline_p99_ms,scene_latency_max_ms`.
final class FrameStatsCSV: @unchecked Sendable {
    static let header =
        "unix_time,output,role,refresh_hz,presented,dropped,not_presented,late,gpu_p95_ms,callback_p50_ms,"
        + "callback_p95_ms,pipeline_p99_ms,scene_latency_max_ms"

    private let queue = DispatchQueue(label: "app.trinhchieu.frame-csv", qos: .utility)
    private let logger = Logger(.diag, "FrameStatsCSV")
    /// Chỉ đọc ghi trên `queue`.
    private var handle: FileHandle?

    /// Mở tệp theo biến môi trường; `nil` khi không bật.
    static func fromEnvironment(_ environment: [String: String] = ProcessInfo.processInfo.environment)
        -> FrameStatsCSV?
    {
        guard let path = environment["TC_DIAG_FRAME_CSV"], !path.isEmpty else { return nil }
        return FrameStatsCSV(url: URL(fileURLWithPath: path))
    }

    init?(url: URL) {
        let manager = FileManager.default
        guard manager.createFile(atPath: url.path, contents: Data((Self.header + "\n").utf8)),
            let handle = try? FileHandle(forWritingTo: url)
        else {
            logger.error("Không mở được tệp đo khung hình \(url.path, privacy: .public)")
            return nil
        }
        _ = try? handle.seekToEnd()
        self.handle = handle
        logger.info("Ghi số đo khung hình vào \(url.path, privacy: .public)")
    }

    /// Các dòng CSV của một lần thống kê (thuần, để test).
    static func lines(_ statistics: RenderStatistics, time: Date) -> [String] {
        let stamp = String(format: "%.3f", time.timeIntervalSince1970)
        return statistics.outputs.map { output in
            [
                stamp, output.id.rawValue, output.role.rawValue, Self.number(output.refreshRate, digits: 0),
                String(output.framesPresented), String(output.droppedFrames), String(output.notPresentedFrames),
                String(output.lateFrames), Self.milliseconds(output.gpuTimeP95),
                Self.milliseconds(output.callbackP50), Self.milliseconds(output.callbackP95),
                Self.milliseconds(output.pipelineLatencyP99),
                output.sceneLatencyMax.map(Self.milliseconds) ?? "",
            ].map(Self.field).joined(separator: ",")
        }
    }

    func record(_ statistics: RenderStatistics, time: Date = Date()) {
        let lines = Self.lines(statistics, time: time)
        guard !lines.isEmpty else { return }
        let data = Data((lines.joined(separator: "\n") + "\n").utf8)
        queue.async { [self] in
            guard let handle else { return }
            do {
                try handle.write(contentsOf: data)
            } catch {
                logger.error("Ghi số đo khung hình lỗi, thôi ghi: \(String(describing: error), privacy: .public)")
                try? handle.close()
                self.handle = nil
            }
        }
    }

    private static func milliseconds(_ seconds: Double) -> String {
        number(seconds * 1_000, digits: 3)
    }

    private static func number(_ value: Double, digits: Int) -> String {
        guard value.isFinite else { return "" }
        return String(format: "%.\(digits)f", value)
    }

    /// Bỏ dấu phẩy, ngoặc kép, xuống dòng trong mã đầu ra (mã màn do macOS đặt) để không vỡ cột.
    private static func field(_ text: String) -> String {
        String(text.map { $0 == "," || $0 == "\"" || $0.isNewline ? "_" : $0 })
    }
}
