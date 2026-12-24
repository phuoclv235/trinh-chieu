import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// N11.5: thiết bị ngoài, lệnh ra thiết bị.
@Suite("Thiết bị ngoài và lệnh ra thiết bị")
@MainActor
struct ExternalDeviceTests {
    @Test("Ô nhập thành đường nối; địa chỉ, cổng sai thì không thêm được")
    func links() {
        #expect(
            ExternalDeviceText.link(kind: .pjlink, host: " 192.168.1.30 ", port: "4352", midiDevice: "")
                == .pjlink(host: "192.168.1.30", port: 4352))
        #expect(
            ExternalDeviceText.link(kind: .osc, host: "192.168.1.40", port: "2223", midiDevice: "")
                == .osc(host: "192.168.1.40", port: 2223))
        #expect(ExternalDeviceText.link(kind: .osc, host: "", port: "2223", midiDevice: "") == nil)
        #expect(ExternalDeviceText.link(kind: .osc, host: "a b", port: "2223", midiDevice: "") == nil)
        #expect(ExternalDeviceText.link(kind: .pjlink, host: "x", port: "70000", midiDevice: "") == nil)
        #expect(ExternalDeviceText.link(kind: .midi, host: "", port: "", midiDevice: " Wing ") == .midi(device: "Wing"))
        #expect(ExternalDeviceText.address(.osc(host: "10.0.0.2", port: 8000)) == "10.0.0.2:8000")
    }

    @Test("Camera PTZ: chỉ địa chỉ mạng nội bộ; kiểu nối, kiểu khung lấy theo Hãng hay Tự nhập")
    func ptzLinks() {
        #expect(
            ExternalDeviceText.link(kind: .ptz, host: " 192.168.1.60 ", port: "52381", midiDevice: "")
                == .visca(host: "192.168.1.60", port: 52381, transport: .udp, framing: .sonyHeader))
        #expect(
            ExternalDeviceText.link(
                kind: .ptz, host: "10.0.0.9", port: "5678", midiDevice: "", transport: .tcp, framing: .raw)
                == VISCAProfile.ptzOpticsTCP.link(host: "10.0.0.9"))
        #expect(ExternalDeviceText.link(kind: .ptz, host: "203.0.113.9", port: "52381", midiDevice: "") == nil)
        #expect(ExternalDeviceText.link(kind: .ptz, host: "192.168.1.60", port: "0", midiDevice: "") == nil)
        #expect(ExternalDeviceText.profileTitle(nil) == "Tự nhập")
    }

    @Test("Bảng Điều khiển camera: mũi tên bàn phím thành hướng quay, phím khác bỏ qua")
    func ptzKeys() {
        #expect(PTZControlSheet.direction(.leftArrow) == .left)
        #expect(PTZControlSheet.direction(.upArrow) == .up)
        #expect(PTZControlSheet.direction(.space) == nil)
    }

    @Test("Câu hành động: tên thiết bị, lệnh; thiết bị không có trên máy thì báo bỏ qua")
    func actionLines() {
        #expect(
            ExternalDeviceText.actionLine(.pjlink(.powerOn), deviceName: "Máy chiếu phòng phụ")
                == "Gửi Bật tới Máy chiếu phòng phụ")
        let osc = DeviceCommand.osc(OSCMessage("/ch/25/mix/on", [.int(0)]))
        #expect(ExternalDeviceText.actionLine(osc, deviceName: "Bàn trộn") == "Gửi /ch/25/mix/on 0 tới Bàn trộn")
        #expect(ExternalDeviceText.actionLine(osc, deviceName: nil).contains("không có trên máy này"))
    }

    @Test("Tham số OSC từ ô nhập: đúng kiểu thì nhận, sai thì không thêm được")
    func oscArguments() {
        typealias Draft = DeviceCommandSheet.ArgumentDraft
        #expect(
            DeviceCommandSheet.oscArguments([Draft(kind: .int, text: "0"), Draft(kind: .float, text: "0,75")])
                == [.int(0), .float(0.75)])
        #expect(DeviceCommandSheet.oscArguments([Draft(kind: .bool, text: "đúng")]) == [.bool(true)])
        #expect(DeviceCommandSheet.oscArguments([Draft(kind: .int, text: "abc")]) == nil)
        #expect(DeviceCommandSheet.oscArguments([Draft(kind: .string, text: "Giảng")]) == [.string("Giảng")])
    }

    @Test("Cài đặt: danh sách thiết bị đọc khoan dung, mục hỏng chỉ mất mục đó")
    func settingsDecode() throws {
        let good = ExternalDevice(name: "Máy chiếu", link: .pjlink(host: "192.168.1.30", port: 4352))
        let json = """
            {"externalDevices": [\(String(decoding: try JSONEncoder().encode(good), as: UTF8.self)),
              {"id": "x", "name": 3}, {"id": "\(UUID().uuidString)", "name": "Lạ", "link": {"type": "visca"}}]}
            """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.externalDevices == [good])
        #expect(!settings.oscInbound.enabled)
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).externalDevices.isEmpty)
    }

    @Test("Bộ gửi: thiết bị không có hay sai loại lệnh thì trả false để ghi failedActions")
    func dispatcherRejects() {
        let dispatcher = DeviceCommandDispatcher()
        let projector = ExternalDevice(name: "Máy chiếu", link: .pjlink(host: "127.0.0.1", port: 4352))
        dispatcher.update([projector])
        #expect(!dispatcher.send(.pjlink(.powerOn), to: UUID()))
        #expect(!dispatcher.send(.osc(OSCMessage("/a")), to: projector.id))
    }
}
