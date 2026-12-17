import Foundation
import Lighting

/// Một cổng nối tiếp có thể là dây USB-DMX (TL.5 mục 4.2).
public struct DMXCableCandidate: Sendable, Hashable {
    /// "Tên dây": phần đuôi của `/dev/cu.usbserial-<đuôi>` (số máy của chip, hoặc vị trí cổng USB).
    public var name: String
    public var path: String
    /// Số máy dây trả lời phép hỏi (nhãn 10). `nil`: chưa hỏi được hoặc không trả lời (chưa chắc là dây USB-DMX);
    /// chuỗi rỗng: dây ENTTEC đời cũ chưa ghi số máy.
    public var serial: String?

    public init(name: String, path: String, serial: String? = nil) {
        self.name = name
        self.path = path
        self.serial = serial
    }

    /// Dây đã trả lời phép hỏi số máy.
    public var answeredQuery: Bool { serial != nil }

    /// Tên dây theo đường dẫn cổng.
    public static func name(forPath path: String) -> String {
        let file = (path as NSString).lastPathComponent
        for prefix in ["cu.usbserial-", "tty.usbserial-", "cu.usbserial", "ttyUSB"] where file.hasPrefix(prefix) {
            let rest = String(file.dropFirst(prefix.count))
            if !rest.isEmpty { return rest }
        }
        return file
    }
}

/// Kết quả chọn dây.
public enum CableResolution: Sendable, Hashable {
    /// Không thấy cổng nào.
    case none
    /// Dùng dây này.
    case use(DMXCableCandidate)
    /// Dây đã chọn (cố định, hoặc đang dùng) vắng mặt: chờ, không lấy dây khác.
    case missing(String)
    /// Chỉ có cổng chưa chắc là dây USB-DMX: không ghi gì, chờ bạn bấm "Dùng dây này".
    case needsConfirmation([DMXCableCandidate])
    /// Nhiều dây đã xác nhận: không tự chọn, bạn chọn trong Cài đặt.
    case ambiguous([DMXCableCandidate])

    /// Dây đang được chọn để gửi.
    public var selected: DMXCableCandidate? {
        if case .use(let candidate) = self { return candidate }
        return nil
    }
}

/// Quy tắc chọn dây (TL.5 mục 3.3), hàm thuần.
public enum DMXCableResolver {
    /// - Parameters:
    ///   - confirmed: tên dây bạn từng bấm "Dùng dây này".
    ///   - lastUsed: dây đang dùng trước lần dò này (rút ra thì giữ lựa chọn, báo vắng).
    public static func resolve(
        candidates: [DMXCableCandidate], cable: LightingSettings.Cable, confirmed: [String], lastUsed: String? = nil
    ) -> CableResolution {
        if case .fixed(let name) = cable {
            if let match = candidates.first(where: { $0.name == name }) { return .use(match) }
            return .missing(name)
        }
        let known = Set(confirmed)
        let trusted = candidates.filter { $0.answeredQuery || known.contains($0.name) }
        if trusted.count == 1, let only = trusted.first { return .use(only) }
        if trusted.count > 1 {
            // Dây đang dùng vẫn còn: giữ nó, không đổi dây giữa chừng chỉ vì cắm thêm một dây.
            if let lastUsed, let current = trusted.first(where: { $0.name == lastUsed }) { return .use(current) }
            return .ambiguous(trusted)
        }
        if let lastUsed { return .missing(lastUsed) }
        if !candidates.isEmpty { return .needsConfirmation(candidates) }
        return .none
    }
}

/// Hộp có khoá nối bộ dò dây (hàng đợi nền), phiên đèn (luồng chính) và đường gửi (luồng gửi). Đường gửi chỉ đọc hộp
/// này: không liệt kê thư mục, không hỏi số máy trên luồng gửi.
public final class CableBox: @unchecked Sendable {
    private let lock = NSLock()
    private var currentCandidates: [DMXCableCandidate] = []
    private var chosen: DMXCableCandidate?
    private var scans = 0

    public init() {}

    /// Các cổng thấy ở lần dò gần nhất.
    public var candidates: [DMXCableCandidate] {
        lock.lock()
        defer { lock.unlock() }
        return currentCandidates
    }

    /// Số lần dò đã xong (cho test và chẩn đoán).
    public var scanCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return scans
    }

    /// Dây phiên đèn đang chọn.
    public var selected: DMXCableCandidate? {
        lock.lock()
        defer { lock.unlock() }
        return chosen
    }

    /// Đường dẫn cổng của dây `name` nếu đó là dây đang chọn (cho `EnttecProTransport.Locator`).
    public func path(for name: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let chosen, chosen.name == name else { return nil }
        return chosen.path
    }

    func update(candidates: [DMXCableCandidate]) {
        lock.lock()
        currentCandidates = candidates
        scans += 1
        lock.unlock()
    }

    func select(_ candidate: DMXCableCandidate?) {
        lock.lock()
        chosen = candidate
        lock.unlock()
    }
}
