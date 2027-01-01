import CoreModel
import Foundation
import Testing

@testable import ControlLink

@Suite("OSCAddressMap, OSCInboundPolicy: OSC vào")
struct OSCAddressMapTests {
    func resolve(_ address: String, _ arguments: [OSCArgument] = [], macros: [OSCAddressMap.MacroEntry] = [])
        -> OSCAddressMap.Resolution
    {
        OSCAddressMap.resolve(OSCMessage(address, arguments), macros: macros)
    }

    @Test("Mọi dòng của bảng địa chỉ")
    func table() {
        #expect(resolve("/trinhchieu/next") == .action(.next))
        #expect(resolve("/TrinhChieu/Previous") == .action(.previous))
        #expect(resolve("/trinhchieu/first") == .action(.firstSlide))
        #expect(resolve("/trinhchieu/slide", [.int(3)]) == .action(.goToSlide(index: 2)))
        #expect(resolve("/trinhchieu/slide", [.float(2)]) == .action(.goToSlide(index: 1)))
        #expect(resolve("/trinhchieu/clear/all") == .action(.clearAll))
        for (name, layer) in OSCAddressMap.layerNames {
            #expect(resolve("/trinhchieu/clear/\(name)") == .action(.clearLayer(layer)))
        }
        #expect(resolve("/trinhchieu/look", [.int(1)]) == .action(.look(0)))
        #expect(resolve("/trinhchieu/quick", [.int(9)]) == .action(.quickSlot(8)))
        #expect(resolve("/trinhchieu/quick/page", [.int(2)]) == .action(.quickPage(1)))
        for slot in 1...4 {
            #expect(resolve("/trinhchieu/timer/\(slot)/toggle") == .action(.toggleTimer(slot: slot - 1)))
        }
        #expect(
            resolve("/trinhchieu/message", [.string(" Mời Mục sư lên ")]) == .action(.setStageMessage("Mời Mục sư lên"))
        )
        #expect(resolve("/trinhchieu/message", [.string("")]) == .action(.setStageMessage(nil)))
        #expect(resolve("/trinhchieu/message") == .action(.setStageMessage(nil)))
        #expect(resolve("/trinhchieu/freeze") == .action(.toggleFreeze))
        #expect(resolve("/trinhchieu/audio/pause") == .action(.toggleAudioPause))
        #expect(resolve("/trinhchieu/record") == .action(.toggleRecording))
    }

    @Test("Lần nhả (0, F) bỏ qua; tham số sai kiểu, ngoài khoảng")
    func releaseAndInvalid() {
        #expect(resolve("/trinhchieu/next", [.float(0)]) == .release)
        #expect(resolve("/trinhchieu/next", [.bool(false)]) == .release)
        #expect(resolve("/trinhchieu/next", [.float(1)]) == .action(.next))
        #expect(resolve("/trinhchieu/slide", [.int(0)]) == .release)
        #expect(resolve("/trinhchieu/slide") == .invalidArgument)
        #expect(resolve("/trinhchieu/slide", [.string("3")]) == .invalidArgument)
        #expect(resolve("/trinhchieu/slide", [.int(-2)]) == .invalidArgument)
        #expect(resolve("/trinhchieu/slide", [.float(1.5)]) == .invalidArgument)
        #expect(resolve("/trinhchieu/message", [.int(5)]) == .invalidArgument)
        #expect(resolve("/trinhchieu/message", [.string(String(repeating: "a", count: 201))]) == .invalidArgument)
        #expect(resolve("/trinhchieu/timer/5/toggle") == .unmapped("/trinhchieu/timer/5/toggle"))
        #expect(resolve("/trinhchieu/clear/mask") == .unmapped("/trinhchieu/clear/mask"))
        #expect(resolve("/wing/ch/1/mute") == .unmapped("/wing/ch/1/mute"))
    }

    @Test("Thao tác nhanh theo tên (gộp dấu), theo mã; trùng tên lấy mục đầu")
    func macros() {
        let first = UUID()
        let second = UUID()
        let macros = [
            OSCAddressMap.MacroEntry(id: first, name: "Bắt đầu buổi nhóm"),
            OSCAddressMap.MacroEntry(id: second, name: "bat dau buoi nhom"),
        ]
        #expect(
            resolve("/trinhchieu/macro", [.string("BAT DAU buổi nhóm")], macros: macros) == .action(.runMacro(first)))
        #expect(
            resolve("/trinhchieu/macro", [.string(second.uuidString)], macros: macros) == .action(.runMacro(second)))
        #expect(resolve("/trinhchieu/macro", [.string("Kết thúc")], macros: macros) == .unknownMacro("Kết thúc"))
        #expect(resolve("/trinhchieu/macro") == .invalidArgument)
        #expect(OSCAddressMap.isAmbiguous("Bắt đầu buổi nhóm", in: macros))
    }

    @Test("Địa chỉ ngoài bảng: tra bảng gán, Bảng Sân khấu thắng khi mở; lần nhả bỏ")
    func boundAddresses() {
        let bindings = [
            ControlBinding(.osc("/wing/user/1"), .next),
            ControlBinding(.osc("/wing/user/1"), .stagePage(1), context: .stageBoard),
        ]
        let message = OSCMessage("/Wing/User/1/", [.int(1)])
        #expect(OSCAddressMap.action(for: message, bindings: bindings) == .action(.next))
        #expect(OSCAddressMap.action(for: message, stageBoardOpen: true, bindings: bindings) == .action(.stagePage(1)))
        #expect(OSCAddressMap.action(for: OSCMessage("/wing/user/1", [.int(0)]), bindings: bindings) == .release)
        #expect(OSCAddressMap.action(for: OSCMessage("/x"), bindings: bindings) == .unmapped("/x"))
    }

    @Test("Luật nhận: tắt, ngoài mạng, ngoài danh sách, vượt tốc độ, hành động không an toàn")
    func policy() {
        let isLocal: @Sendable (String) -> Bool = { $0.hasPrefix("192.168.") || $0 == "::1" }
        var policy = OSCInboundPolicy(settings: OSCInboundSettings(), isLocalAddress: isLocal)
        #expect(policy.admit(host: "192.168.1.5", at: 0) == .disabled)
        policy.settings.enabled = true
        #expect(policy.admit(host: "8.8.8.8", at: 0) == .notLocal)
        #expect(policy.admit(host: "192.168.1.5", at: 0) == .accept)
        policy.settings.allowedHosts = ["192.168.1.9"]
        #expect(policy.admit(host: "192.168.1.5", at: 0) == .notAllowed)
        #expect(policy.admit(host: "192.168.1.9", at: 0) == .accept)
        var accepted = 1
        for index in 1..<100 where policy.admit(host: "192.168.1.9", at: Double(index) * 0.005) == .accept {
            accepted += 1
        }
        #expect(accepted == OSCInboundPolicy.maxMessagesPerSecond)
        #expect(policy.admit(host: "192.168.1.9", at: 2) == .accept)
        // D13: trần theo thông điệp, không theo gói: bundle 64 thông điệp vượt trần thì bỏ cả gói.
        #expect(policy.admit(host: "192.168.1.9", at: 3, count: 64) == .rateLimited)
        #expect(policy.admit(host: "192.168.1.9", at: 3, count: 29) == .accept)
        #expect(policy.admit(host: "192.168.1.9", at: 3.1, count: 2) == .rateLimited)
        #expect(policy.admit(host: "192.168.1.9", at: 3.1, count: 1) == .accept)
        #expect(OSCInboundPolicy.permits(.next) == .accept)
        #expect(OSCInboundPolicy.permits(.toggleLock) == .unsafeAction)
        #expect(OSCInboundPolicy.permits(.clearLayer(.mask)) == .unsafeAction)
    }

    @Test("Luật nhận: đủ 64 địa chỉ không xoá bộ đếm của máy đang gửi (D13)")
    func policyHostTable() {
        var policy = OSCInboundPolicy(
            settings: OSCInboundSettings(enabled: true), isLocalAddress: { $0.hasPrefix("10.") })
        #expect(policy.admit(host: "10.0.0.1", at: 0, count: 30) == .accept)
        for index in 2...200 {
            _ = policy.admit(host: "10.0.\(index / 250).\(index % 250)", at: 0.5)
        }
        // Máy đầu vẫn bị chặn trong giây đó: bảng không bị xoá sạch.
        #expect(policy.admit(host: "10.0.0.1", at: 0.6) == .rateLimited)
        // Qua giây sau, máy im được bỏ khỏi bảng, máy mới nhận được.
        #expect(policy.admit(host: "10.9.9.9", at: 2) == .accept)
    }

    @Test("Cài đặt OSC: mặc định tắt, cổng 9300, giải mã khoan dung")
    func settings() throws {
        #expect(OSCInboundSettings().enabled == false)
        #expect(OSCInboundSettings().port == 9300)
        let decoded = try JSONDecoder().decode(
            OSCInboundSettings.self, from: Data(#"{"port":"x","enabled":true}"#.utf8))
        #expect(decoded.enabled)
        #expect(decoded.port == 9300)
    }
}
