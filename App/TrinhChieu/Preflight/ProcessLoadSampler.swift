import AppKit
import CoreModel
import Darwin
import Foundation

/// Đo CPU của các tiến trình khác trong một khoảng ngắn (TD.8 PR 3, "ứng dụng khác chiếm CPU trên 50%"). Đọc thời gian
/// CPU hai lần bằng `proc_pidinfo` rồi chia cho thời gian trôi; chỉ đọc được tiến trình cùng người dùng, đúng phần "ứng
/// dụng khác" cần báo. Chạy ở nền, có thời hạn ở bên gọi; lỗi đọc một tiến trình thì bỏ tiến trình đó.
enum ProcessLoadSampler {
    /// Thời gian CPU (cùng đơn vị với `mach_absolute_time`) của từng tiến trình, và lúc đọc.
    private struct Snapshot {
        var at: UInt64
        var cpu: [pid_t: UInt64]
    }

    static func sample(window: Duration) async -> [PreflightMachineFacts.ProcessLoad]? {
        let first = snapshot()
        do {
            try await Task.sleep(for: window)
        } catch {
            return nil
        }
        let second = snapshot()
        let wall = second.at &- first.at
        guard wall > 0 else { return nil }
        let own = getpid()
        var loads: [PreflightMachineFacts.ProcessLoad] = []
        for (pid, after) in second.cpu where pid != own {
            guard let before = first.cpu[pid], after >= before else { continue }
            // `pti_total_*` và `mach_absolute_time` cùng đơn vị (nano giây trên Intel, nhịp đồng hồ trên Apple Silicon).
            let percent = Double(after - before) / Double(wall) * 100
            guard percent > PreflightMachineFacts.busyCPUPercent else { continue }
            loads.append(PreflightMachineFacts.ProcessLoad(name: name(of: pid), percent: percent))
        }
        return loads
    }

    private static func snapshot() -> Snapshot {
        let at = mach_absolute_time()
        let capacity = Int(proc_listallpids(nil, 0)) + 64
        guard capacity > 64 else { return Snapshot(at: at, cpu: [:]) }
        var pids = [pid_t](repeating: 0, count: capacity)
        let count = pids.withUnsafeMutableBytes { buffer in
            Int(proc_listallpids(buffer.baseAddress, Int32(buffer.count)))
        }
        var cpu: [pid_t: UInt64] = [:]
        let size = Int32(MemoryLayout<proc_taskinfo>.size)
        for pid in pids.prefix(max(0, min(count, capacity))) where pid > 0 {
            var info = proc_taskinfo()
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { continue }
            cpu[pid] = info.pti_total_user &+ info.pti_total_system
        }
        return Snapshot(at: at, cpu: cpu)
    }

    /// Tên ứng dụng (như trên Dock) khi có, không thì tên tiến trình.
    private static func name(of pid: pid_t) -> String {
        if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName, !name.isEmpty {
            return name
        }
        var buffer = [CChar](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return "pid \(pid)" }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
