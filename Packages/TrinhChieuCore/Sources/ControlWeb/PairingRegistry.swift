import CoreModel
import Foundation

/// Ghép thiết bị và xác thực mã thiết bị (giai đoạn 5, mục 2.3). Thuần: đồng hồ và nguồn ngẫu nhiên truyền vào để test.
///
/// Chống dò mã: sai `Limits.attemptsPerAddress` lần từ một địa chỉ thì chặn địa chỉ đó `Limits.blockDuration`; sai
/// `Limits.attemptsGlobal` lần tổng cộng thì huỷ mã đang mở. So mã bằng `ConstantTime.equal`. Tối đa
/// `Limits.maxDevices` thiết bị. Không ném lỗi; danh sách nạp vào hỏng thì bỏ mục hỏng.
public actor PairingRegistry {
    public struct Limits: Sendable, Hashable {
        public var codeLifetime: TimeInterval = 120
        public var attemptsPerAddress = 5
        public var blockDuration: TimeInterval = 300
        public var attemptsGlobal = 20
        public var maxDevices = 8

        public init() {}
    }

    public enum PairResult: Sendable, Hashable {
        case paired(RemoteDevice)
        /// Sai mã (HTTP 403).
        case wrongCode
        /// Không có mã đang mở, hoặc mã đã hết hạn, đã dùng, đã huỷ (HTTP 403).
        case noCode
        /// Địa chỉ đang bị chặn; thử lại sau ngần ấy giây (HTTP 429 kèm `Retry-After`).
        case blocked(retryAfter: Int)
        /// Đã đủ thiết bị (HTTP 409).
        case full
    }

    public let limits: Limits
    private let now: @Sendable () -> Date
    private let randomBytes: @Sendable (Int) -> [UInt8]
    private var open: PairingCode?
    /// Quyền cho thiết bị ghép bằng mã đang mở (hộp Ghép chọn trước khi quét).
    private var openRole: RemoteRole = .advance
    private var wrongGlobal = 0
    /// Mã vừa bị đóng vì đủ `attemptsGlobal` lần sai (D12, dò lỗi 25/12): tầng ứng dụng không được tự mở mã mới, chỉ mở
    /// khi bạn bấm Ghép lại (``openCode(role:)`` xoá cờ).
    public private(set) var closedByGuesses = false
    private var wrongByAddress: [String: Int] = [:]
    private var blockedUntil: [String: Date] = [:]
    private var list: [RemoteDevice] = []

    public init(
        limits: Limits = Limits(),
        now: @escaping @Sendable () -> Date = { Date() },
        randomBytes: @escaping @Sendable (Int) -> [UInt8] = PairingRegistry.systemRandomBytes
    ) {
        self.limits = limits
        self.now = now
        self.randomBytes = randomBytes
    }

    public static func systemRandomBytes(_ count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<max(count, 0)).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    // MARK: - Mã ghép

    /// Mở một mã ghép mới (thay mã cũ nếu có); xoá đếm sai toàn cục. `role` là quyền của thiết bị ghép bằng mã này.
    @discardableResult
    public func openCode(role: RemoteRole = .advance) -> PairingCode {
        openRole = role
        let bytes = randomBytes(8)
        var value: UInt64 = 0
        for byte in bytes.prefix(8) {
            value = value << 8 | UInt64(byte)
        }
        let digits = String(value % 1_000_000)
        let code = String(repeating: "0", count: 6 - digits.count) + digits
        let pairing = PairingCode(code: code, expiresAt: now().addingTimeInterval(limits.codeLifetime))
        open = pairing
        wrongGlobal = 0
        closedByGuesses = false
        return pairing
    }

    /// Mã đang mở còn hạn, nếu có.
    public var currentCode: PairingCode? {
        guard let open, open.expiresAt > now() else {
            return nil
        }
        return open
    }

    /// Đổi quyền cho thiết bị sắp ghép bằng mã đang mở (bạn đổi lựa chọn trong hộp Ghép).
    public func setPairingRole(_ role: RemoteRole) {
        openRole = role
    }

    /// Quyền thiết bị sắp ghép sẽ nhận.
    public var pairingRole: RemoteRole { openRole }

    /// Đóng mã đang mở (đóng hộp Ghép).
    public func closeCode() {
        open = nil
    }

    /// Ghép bằng mã. `address` là địa chỉ máy gọi (để chặn dò mã); `name` do trang gửi, được làm sạch.
    public func pair(code: String, name: String?, from address: String) -> PairResult {
        let current = now()
        if let until = blockedUntil[address] {
            if until > current {
                return .blocked(retryAfter: max(Int(until.timeIntervalSince(current).rounded(.up)), 1))
            }
            blockedUntil[address] = nil
            wrongByAddress[address] = nil
        }
        guard let open, open.expiresAt > current else {
            self.open = nil
            return .noCode
        }
        guard ConstantTime.equal(code, open.code) else {
            recordWrong(from: address, at: current)
            return .wrongCode
        }
        guard list.count < limits.maxDevices else {
            return .full
        }
        self.open = nil
        wrongByAddress[address] = nil
        let device = RemoteDevice(
            id: hex(randomBytes(8)),
            token: hex(randomBytes(32)),
            name: RemoteDevice.cleanName(name),
            role: openRole,
            pairedAt: current,
            lastSeen: current
        )
        list.append(device)
        return .paired(device)
    }

    /// Tạo mã cho Bộ điều khiển (Companion, kịch bản; N11.2b) từ Cài đặt: không cần mã ghép, quyền Điều khiển đầy đủ,
    /// tính vào trần ``Limits/maxDevices``. `nil` khi đã đủ. Mã hiện một lần để chép.
    public func createController(name: String?) -> RemoteDevice? {
        guard list.count < limits.maxDevices else {
            return nil
        }
        let current = now()
        let device = RemoteDevice(
            id: hex(randomBytes(8)), token: hex(randomBytes(32)),
            name: RemoteDevice.cleanName(name ?? UIText.t("Bộ điều khiển")),
            role: .operator, pairedAt: current, lastSeen: current, kind: .controller)
        list.append(device)
        return device
    }

    private func recordWrong(from address: String, at current: Date) {
        wrongGlobal += 1
        let count = (wrongByAddress[address] ?? 0) + 1
        wrongByAddress[address] = count
        if count >= limits.attemptsPerAddress {
            blockedUntil[address] = current.addingTimeInterval(limits.blockDuration)
        }
        if wrongGlobal >= limits.attemptsGlobal {
            open = nil
            closedByGuesses = true
        }
        // Giữ bảng đếm có trần: bỏ địa chỉ hết chặn khi bảng lớn.
        if wrongByAddress.count > 256 {
            wrongByAddress = wrongByAddress.filter { blockedUntil[$0.key] != nil }
        }
        if blockedUntil.count > 256 {
            blockedUntil = blockedUntil.filter { $0.value > current }
        }
    }

    // MARK: - Thiết bị

    /// Thiết bị mang mã này, nếu còn ghép. Cập nhật "lần cuối thấy".
    public func authenticate(token: String) -> RemoteDevice? {
        guard RemoteDevice.isWellFormedToken(token) else {
            return nil
        }
        var found: Int?
        for index in list.indices where ConstantTime.equal(list[index].token, token) {
            found = index
        }
        guard let found else {
            return nil
        }
        list[found].lastSeen = now()
        return list[found]
    }

    public var devices: [RemoteDevice] { list }

    /// Nạp danh sách đã lưu. Bỏ mục mã sai dạng, trùng mã hay trùng id; giữ tối đa `maxDevices`. Trả số mục bị bỏ.
    @discardableResult
    public func load(_ saved: [RemoteDevice]) -> Int {
        var kept: [RemoteDevice] = []
        for var device in saved where RemoteDevice.isWellFormedToken(device.token) {
            guard kept.count < limits.maxDevices,
                !kept.contains(where: { $0.id == device.id || $0.token == device.token })
            else {
                continue
            }
            device.name = RemoteDevice.cleanName(device.name)
            kept.append(device)
        }
        list = kept
        return saved.count - kept.count
    }

    /// Gỡ một thiết bị. Trả `false` nếu không có.
    @discardableResult
    public func revoke(id: String) -> Bool {
        let before = list.count
        list.removeAll { $0.id == id }
        return list.count != before
    }

    public func revokeAll() {
        list = []
    }

    @discardableResult
    public func setRole(_ role: RemoteRole, for id: String) -> Bool {
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            return false
        }
        list[index].role = role
        return true
    }

    @discardableResult
    public func rename(_ id: String, to name: String) -> Bool {
        guard let index = list.firstIndex(where: { $0.id == id }) else {
            return false
        }
        list[index].name = RemoteDevice.cleanName(name)
        return true
    }

    private func hex(_ bytes: [UInt8]) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0x0f)])
        }
        return String(decoding: out, as: UTF8.self)
    }
}
