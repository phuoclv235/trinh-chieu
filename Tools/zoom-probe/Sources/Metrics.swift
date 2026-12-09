import Darwin
import Foundation

/// Đếm khung theo từng luồng và đo CPU, bộ nhớ của tiến trình. An toàn với nhiều luồng gọi lại của SDK.
final class FrameStats: @unchecked Sendable {
    struct Entry {
        var frames = 0
        var width = 0
        var height = 0
        var lastArrival: UInt64 = 0
        var maxGapNs: UInt64 = 0
    }

    private let lock = NSLock()
    private var entries: [String: Entry] = [:]

    /// Gọi trong hàm gọi lại của SDK: chỉ ghi số rồi trả về ngay.
    func record(_ key: String, width: Int, height: Int) {
        let now = DispatchTime.now().uptimeNanoseconds
        lock.lock()
        var entry = entries[key] ?? Entry()
        if entry.lastArrival != 0 { entry.maxGapNs = max(entry.maxGapNs, now - entry.lastArrival) }
        entry.lastArrival = now
        entry.frames += 1
        entry.width = width
        entry.height = height
        entries[key] = entry
        lock.unlock()
    }

    /// Lấy số liệu và đặt lại bộ đếm.
    func drain() -> [String: Entry] {
        lock.lock()
        defer {
            for key in entries.keys {
                entries[key]?.frames = 0
                entries[key]?.maxGapNs = 0
            }
            lock.unlock()
        }
        return entries
    }
}

enum ProcessUsage {
    /// Tổng thời gian CPU (giây) của tiến trình này.
    static func cpuSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        func secs(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1_000_000 }
        return secs(usage.ru_utime) + secs(usage.ru_stime)
    }

    /// Bộ nhớ thật đang dùng (MB), theo phys_footprint như Activity Monitor.
    static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.phys_footprint) / 1_048_576
    }
}

/// Ghi số liệu ra stdout và một tệp CSV trong thư mục kết quả.
final class MetricsLog: @unchecked Sendable {
    private let handle: FileHandle?
    private var lastCPU = ProcessUsage.cpuSeconds()
    private var lastTime = Date()

    init(directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = directory.appendingPathComponent("zoom-probe-\(stamp).csv")
        FileManager.default.createFile(atPath: url.path, contents: Data("time,key,fps,width,height,max_gap_ms,cpu_pct,mem_mb\n".utf8))
        handle = try? FileHandle(forWritingTo: url)
        handle?.seekToEndOfFile()
        Log.line("Số liệu ghi vào \(url.path)")
    }

    func tick(_ stats: [String: FrameStats.Entry]) {
        let now = Date()
        let cpu = ProcessUsage.cpuSeconds()
        let elapsed = now.timeIntervalSince(lastTime)
        let cpuPct = elapsed > 0 ? (cpu - lastCPU) / elapsed * 100 : 0
        lastCPU = cpu
        lastTime = now
        let mem = ProcessUsage.footprintMB()
        let t = String(format: "%.0f", now.timeIntervalSince1970)
        var summary: [String] = []
        for (key, e) in stats.sorted(by: { $0.key < $1.key }) {
            let fps = Double(e.frames) / max(elapsed, 0.001)
            let gap = Double(e.maxGapNs) / 1_000_000
            write("\(t),\(key),\(String(format: "%.1f", fps)),\(e.width),\(e.height),\(String(format: "%.0f", gap)),\(String(format: "%.0f", cpuPct)),\(String(format: "%.0f", mem))\n")
            summary.append("\(key) \(e.width)x\(e.height) \(String(format: "%.1f", fps))fps")
        }
        if stats.isEmpty { write("\(t),-,0,0,0,0,\(String(format: "%.0f", cpuPct)),\(String(format: "%.0f", mem))\n") }
        Log.line("CPU \(String(format: "%.0f", cpuPct))% · RAM \(String(format: "%.0f", mem)) MB · \(stats.count) luồng"
            + (summary.isEmpty ? "" : " · " + summary.prefix(6).joined(separator: " · ") + (summary.count > 6 ? " …" : "")))
    }

    private func write(_ s: String) { handle?.write(Data(s.utf8)) }
}

enum Log {
    static func line(_ text: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        FileHandle.standardOutput.write(Data("[\(f.string(from: Date()))] \(text)\n".utf8))
    }
}
