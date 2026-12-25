import CoreModel
import Foundation
import Testing

@testable import ControlWeb

/// Đồng hồ giả.
final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 2_000_000)

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        value += seconds
        lock.unlock()
    }
}

/// Nguồn ngẫu nhiên giả: mỗi lần gọi trả byte khác nhau, đoán trước được.
final class FakeRandom: @unchecked Sendable {
    private let lock = NSLock()
    private var counter: UInt8 = 0

    func bytes(_ count: Int) -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return (0..<count).map { _ in
            counter &+= 37
            return counter
        }
    }
}

@Suite("Giai đoạn 5 X2: ghép thiết bị remote")
struct PairingRegistryTests {
    let clock = FakeClock()
    let random = FakeRandom()

    func makeRegistry(_ limits: PairingRegistry.Limits = .init()) -> PairingRegistry {
        let clock = clock
        let random = random
        return PairingRegistry(limits: limits, now: { clock.now }, randomBytes: { random.bytes($0) })
    }

    @Test("Ghép đúng mã: cấp mã thiết bị 64 hex, quyền Chỉ sang trang, mã ghép dùng một lần")
    func pairOnce() async {
        let registry = makeRegistry()
        let code = await registry.openCode()
        #expect(code.code.count == 6 && code.code.allSatisfy(\.isNumber))
        guard case .paired(let device) = await registry.pair(code: code.code, name: "iPhone GIA", from: "192.168.1.5")
        else {
            Issue.record("phải ghép được")
            return
        }
        #expect(device.role == .advance && device.name == "iPhone GIA")
        #expect(RemoteDevice.isWellFormedToken(device.token))
        #expect(await registry.authenticate(token: device.token)?.id == device.id)
        #expect(await registry.pair(code: code.code, name: nil, from: "192.168.1.6") == .noCode)
    }

    @Test("Hộp Ghép chọn quyền trước: thiết bị ghép nhận quyền của mã đang mở, đổi được khi mã còn mở (X5)")
    func pairingRole() async {
        let registry = makeRegistry()
        let code = await registry.openCode(role: .operator)
        #expect(await registry.pairingRole == .operator)
        await registry.setPairingRole(.advance)
        await registry.setPairingRole(.operator)
        guard case .paired(let device) = await registry.pair(code: code.code, name: "iPad", from: "192.168.1.5") else {
            Issue.record("phải ghép được")
            return
        }
        #expect(device.role == .operator)
        let next = await registry.openCode()
        guard case .paired(let other) = await registry.pair(code: next.code, name: nil, from: "192.168.1.6") else {
            Issue.record("phải ghép được")
            return
        }
        #expect(other.role == .advance)
    }

    @Test("Mã hết hạn sau 2 phút")
    func expiry() async {
        let registry = makeRegistry()
        let code = await registry.openCode()
        clock.advance(121)
        #expect(await registry.currentCode == nil)
        #expect(await registry.pair(code: code.code, name: nil, from: "10.0.0.2") == .noCode)
    }

    @Test("Sai 5 lần từ một địa chỉ: chặn 5 phút kể cả mã đúng; địa chỉ khác vẫn ghép được")
    func blockAddress() async {
        let registry = makeRegistry()
        let code = await registry.openCode()
        let wrong = code.code == "000000" ? "000001" : "000000"
        for _ in 0..<5 {
            #expect(await registry.pair(code: wrong, name: nil, from: "10.0.0.9") == .wrongCode)
        }
        guard case .blocked(let retry) = await registry.pair(code: code.code, name: nil, from: "10.0.0.9") else {
            Issue.record("phải bị chặn")
            return
        }
        #expect(retry == 300)
        clock.advance(60)
        guard case .paired = await registry.pair(code: code.code, name: nil, from: "10.0.0.10") else {
            Issue.record("địa chỉ khác phải ghép được")
            return
        }
    }

    @Test("Hết chặn sau 5 phút")
    func unblock() async {
        let registry = makeRegistry()
        let code = await registry.openCode()
        let wrong = code.code == "000000" ? "000001" : "000000"
        for _ in 0..<5 {
            _ = await registry.pair(code: wrong, name: nil, from: "10.0.0.9")
        }
        clock.advance(301)
        await registry.openCode()
        let fresh = await registry.currentCode?.code ?? ""
        guard case .paired = await registry.pair(code: fresh, name: nil, from: "10.0.0.9") else {
            Issue.record("phải ghép được sau khi hết chặn")
            return
        }
    }

    @Test("Sai 20 lần tổng cộng: huỷ mã đang mở")
    func globalLimit() async {
        let registry = makeRegistry()
        let code = await registry.openCode()
        let wrong = code.code == "000000" ? "000001" : "000000"
        for index in 0..<20 {
            _ = await registry.pair(code: wrong, name: nil, from: "10.0.1.\(index)")
        }
        #expect(await registry.currentCode == nil)
        #expect(await registry.pair(code: code.code, name: nil, from: "10.0.2.1") == .noCode)
        // D12: báo cho tầng ứng dụng là mã bị đóng vì đoán sai, để không tự mở mã mới; mở tay thì xoá cờ.
        #expect(await registry.closedByGuesses)
        _ = await registry.openCode()
        #expect(await registry.closedByGuesses == false)
    }

    @Test("Tối đa 8 thiết bị")
    func maxDevices() async {
        let registry = makeRegistry()
        for index in 0..<8 {
            let code = await registry.openCode()
            guard case .paired = await registry.pair(code: code.code, name: "Máy \(index)", from: "10.0.0.1") else {
                Issue.record("máy \(index) phải ghép được")
                return
            }
        }
        let code = await registry.openCode()
        #expect(await registry.pair(code: code.code, name: nil, from: "10.0.0.1") == .full)
    }

    @Test("Gỡ thiết bị: mã chết; đổi quyền, đổi tên")
    func manage() async {
        let registry = makeRegistry()
        let code = await registry.openCode()
        guard case .paired(let device) = await registry.pair(code: code.code, name: nil, from: "10.0.0.1") else {
            Issue.record("phải ghép được")
            return
        }
        #expect(device.name == RemoteDevice.defaultName)
        #expect(await registry.setRole(.operator, for: device.id))
        #expect(await registry.rename(device.id, to: "  iPad\n bục giảng  "))
        let updated = await registry.devices.first
        #expect(updated?.role == .operator && updated?.name == "iPad bục giảng")
        #expect(await registry.revoke(id: device.id))
        #expect(await registry.authenticate(token: device.token) == nil)
        #expect(await registry.revoke(id: device.id) == false)
    }

    @Test("Mã thiết bị sai dạng, rỗng, khác một ký tự: không xác thực")
    func authenticateRejects() async {
        let registry = makeRegistry()
        let code = await registry.openCode()
        guard case .paired(let device) = await registry.pair(code: code.code, name: nil, from: "10.0.0.1") else {
            Issue.record("phải ghép được")
            return
        }
        var changed = Array(device.token)
        changed[63] = changed[63] == "a" ? "b" : "a"
        for token in ["", "GIA", device.token.uppercased(), String(changed), device.token + "0"] {
            #expect(await registry.authenticate(token: token) == nil, "mã \(token.prefix(8))")
        }
    }

    @Test("Nạp danh sách đã lưu: bỏ mục hỏng, trùng; giữ tối đa 8")
    func load() async {
        let registry = makeRegistry()
        let date = clock.now
        let good = RemoteDevice(
            id: "a1", token: String(repeating: "ab", count: 32), name: "iPhone GIA", role: .operator, pairedAt: date,
            lastSeen: date)
        var bad = good
        bad.id = "a2"
        bad.token = "GIA"
        var duplicate = good
        duplicate.id = "a3"
        var many: [RemoteDevice] = [good, bad, duplicate]
        for index in 0..<10 {
            let token = String(format: "%064x", index + 1)
            many.append(
                RemoteDevice(id: "b\(index)", token: token, name: "", role: .advance, pairedAt: date, lastSeen: date))
        }
        let dropped = await registry.load(many)
        let devices = await registry.devices
        #expect(devices.count == 8)
        #expect(dropped == many.count - 8)
        #expect(devices.first?.id == "a1")
        #expect(devices.last?.name == RemoteDevice.defaultName)
    }
}

@Suite("Giai đoạn 5 X2: quyền, so mã, tên thiết bị")
struct RemoteRoleTests {
    @Test("Chỉ sang trang: chỉ next, previous; Điều khiển đầy đủ: theo danh sách cho phép")
    func roles() {
        #expect(RemoteRole.advance.allows(.next) && RemoteRole.advance.allows(.previous))
        #expect(!RemoteRole.advance.allows(.clearAll))
        #expect(RemoteRole.operator.allows(.clearAll))
        #expect(RemoteRole.operator.allows(.quickSlot(3)))
        for action: ControlAction in [.toggleLock, .toggleRehearsal, .cutLayer(.slide), .nudgeTransport(seconds: 5)] {
            #expect(!RemoteRole.operator.allows(action), "\(action)")
        }
        let long = String(repeating: "a", count: ControlAction.maximumMessageLength + 1)
        #expect(!RemoteRole.operator.allows(.setStageMessage(long)))
    }

    @Test("So mã thời gian hằng")
    func constantTime() {
        #expect(ConstantTime.equal("123456", "123456"))
        #expect(!ConstantTime.equal("123456", "123457"))
        #expect(!ConstantTime.equal("123456", "1234567"))
        #expect(ConstantTime.equal("", ""))
    }

    @Test("Tên thiết bị: bỏ ký tự điều khiển, cắt 40 ký tự")
    func names() {
        #expect(RemoteDevice.cleanName(nil) == RemoteDevice.defaultName)
        #expect(RemoteDevice.cleanName("\u{0}\u{7}  ") == RemoteDevice.defaultName)
        #expect(RemoteDevice.cleanName("Điện\tthoại\r\nMục sư") == "Điện thoại Mục sư")
        #expect(RemoteDevice.cleanName(String(repeating: "ư", count: 60)).count == 40)
    }
}
