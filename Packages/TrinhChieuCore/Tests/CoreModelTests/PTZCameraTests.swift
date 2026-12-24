import Foundation
import Testing

@testable import CoreModel

/// TV.4 PR 1: camera PTZ là thiết bị ngoài `.visca`, lệnh VISCA, Vị trí nhớ; đọc khoan dung.
@Suite("Camera PTZ: thiết bị, lệnh, Vị trí nhớ")
struct PTZCameraTests {
    static let cameraID = UUID(uuidString: "00000000-0000-0000-0000-00000000C001") ?? UUID()

    @Test("Thiết bị VISCA khứ hồi kèm Nguồn vào và Vị trí nhớ")
    func deviceRoundTrip() throws {
        let device = ExternalDevice(
            id: Self.cameraID, name: "Camera bục giảng", link: VISCAProfile.ptzOpticsTCP.link(host: "192.168.1.60"),
            inputSourceID: InputSourceID("camera-a"),
            ptzPresets: [
                PTZPreset(number: 2, name: "Toàn cảnh"), PTZPreset(number: 1, name: "Bục giảng", thumbnail: "p1.jpg"),
            ])
        let data = try JSONEncoder().encode(device)
        let decoded = try JSONDecoder().decode(ExternalDevice.self, from: data)
        #expect(decoded == device)
        #expect(decoded.ptzPresets.map(\.number) == [1, 2])
        #expect(decoded.link == .visca(host: "192.168.1.60", port: 5678, transport: .tcp, framing: .raw))
        #expect(decoded.isPTZCamera)
    }

    @Test("Thiếu cổng, kiểu nối, kiểu khung, hay giá trị lạ: lấy cấu hình Sony")
    func lenientLink() throws {
        let json =
            #"{"id":"00000000-0000-0000-0000-00000000C001","name":"A","link":{"type":"visca","host":"10.0.0.5","transport":"quic","framing":7}}"#
        let device = try JSONDecoder().decode(ExternalDevice.self, from: Data(json.utf8))
        #expect(device.link == .visca(host: "10.0.0.5", port: 52381, transport: .udp, framing: .sonyHeader))
    }

    @Test("Thiết bị không phải camera bỏ Vị trí nhớ và Nguồn vào")
    func nonCameraDropsPresets() {
        let device = ExternalDevice(
            name: "Máy chiếu", link: .pjlink(host: "10.0.0.2", port: 4352), inputSourceID: InputSourceID("camera-a"),
            ptzPresets: [PTZPreset(number: 1, name: "x")])
        #expect(device.ptzPresets.isEmpty)
        #expect(device.inputSourceID == nil)
        // Bản mã hoá của thiết bị cũ không thêm khoá mới.
        let text = String(decoding: (try? JSONEncoder().encode(device)) ?? Data(), as: UTF8.self)
        #expect(!text.contains("ptzPresets"))
        #expect(!text.contains("inputSourceID"))
    }

    @Test("Vị trí nhớ: kẹp số, trùng số giữ mục sau, tên trống có tên mặc định, tên tệp lạ bị bỏ")
    func presetNormalization() {
        let presets = PTZPreset.normalized([
            PTZPreset(number: 300, name: "Xa"), PTZPreset(number: -4, name: "  "), PTZPreset(number: 5, name: "Cũ"),
            PTZPreset(number: 5, name: "Mới", thumbnail: "../../etc/passwd"),
        ])
        #expect(presets.map(\.number) == [0, 5, 127])
        #expect(presets[0].name == "Vị trí 0")
        #expect(presets[1].name == "Mới")
        #expect(presets[1].thumbnail == nil)
        #expect(PTZPreset(number: 1, name: "a", thumbnail: ".an").thumbnail == nil)
        #expect(PTZPreset(number: 1, name: "a", thumbnail: "a\u{7}b.jpg").thumbnail == nil)
        #expect(PTZPreset(number: 1, name: String(repeating: "x", count: 90)).name.count == PTZPreset.maxNameLength)
    }

    @Test("Danh sách Vị trí nhớ hỏng một mục: bỏ riêng mục đó")
    func lossyPresets() throws {
        let json = #"""
            {"id":"00000000-0000-0000-0000-00000000C001","name":"A",
             "link":{"type":"visca","host":"10.0.0.5","port":52381,"transport":"udp","framing":"sonyHeader"},
             "ptzPresets":[{"number":1,"name":"Bục"},{"number":"hai"},{"name":"thiếu số"},{"number":3}]}
            """#
        let device = try JSONDecoder().decode(ExternalDevice.self, from: Data(json.utf8))
        #expect(device.ptzPresets.map(\.number) == [1, 3])
    }

    @Test("Tối đa 4 camera PTZ trong danh sách; thiết bị khác không bị tính")
    func cameraLimit() throws {
        var devices = (0..<6).map { index in
            ExternalDevice(name: "Camera \(index)", link: VISCAProfile.sony.link(host: "10.0.0.\(10 + index)"))
        }
        devices.insert(ExternalDevice(name: "Wing", link: .osc(host: "10.0.0.2", port: 2223)), at: 2)
        let list = ExternalDevice.decodeList(try JSONEncoder().encode(devices))
        #expect(list.filter(\.isPTZCamera).count == ExternalDevice.maxPTZCameras)
        #expect(list.contains { $0.name == "Wing" })
    }

    @Test("Bản cũ (không biết visca) đọc danh sách: bỏ riêng camera, giữ thiết bị khác")
    func olderListReaderSkipsCamera() throws {
        let json = #"""
            [{"id":"00000000-0000-0000-0000-00000000C001","name":"Cam","link":{"type":"onvif","host":"1"}},
             {"id":"00000000-0000-0000-0000-00000000C002","name":"Máy chiếu","link":{"type":"pjlink","host":"10.0.0.2"}}]
            """#
        let list = ExternalDevice.decodeList(Data(json.utf8))
        #expect(list.map(\.name) == ["Máy chiếu"])
    }

    @Test("Lệnh VISCA: kẹp tốc độ và số, khứ hồi JSON, câu tóm tắt, chỉ gọi vị trí và về giữa an toàn từ xa")
    func commands() throws {
        #expect(VISCACommand.move(pan: -99, tilt: 50).validated == .move(pan: -24, tilt: 20))
        #expect(VISCACommand.zoom(speed: 12).validated == .zoom(speed: 8))
        #expect(VISCACommand.recallPreset(999).validated == .recallPreset(127))
        let all: [VISCACommand] = [
            .recallPreset(3), .savePreset(4), .home, .move(pan: 5, tilt: -2), .zoom(speed: -3), .stop,
        ]
        let data = try JSONEncoder().encode(all.map { DeviceCommand.visca($0) })
        #expect(try JSONDecoder().decode([DeviceCommand].self, from: data) == all.map { .visca($0) })
        #expect(DeviceCommand.visca(.recallPreset(3)).summary == "Camera: gọi vị trí nhớ 3")
        #expect(all.filter(\.isRemoteSafe) == [.recallPreset(3), .home])
        // Số lạ trong tệp được kẹp khi đọc.
        let json = #"{"type":"visca","visca":{"type":"recallPreset","number":4000}}"#
        #expect(try JSONDecoder().decode(DeviceCommand.self, from: Data(json.utf8)) == .visca(.recallPreset(127)))
    }

    @Test("Đường nối VISCA chỉ nhận lệnh VISCA")
    func accepts() {
        let link = VISCAProfile.sony.link(host: "10.0.0.5")
        #expect(link.accepts(.visca(.home)))
        #expect(!link.accepts(.pjlink(.powerOn)))
        #expect(!ExternalDevice.Link.osc(host: "a", port: 1).accepts(.visca(.home)))
    }

    @Test("Cấu hình chọn sẵn theo hãng và nhận lại từ cổng, kiểu nối, kiểu khung")
    func profiles() {
        for profile in VISCAProfile.allCases {
            #expect(
                VISCAProfile.matching(port: profile.port, transport: profile.transport, framing: profile.framing)
                    == profile)
        }
        #expect(VISCAProfile.matching(port: 9000, transport: .udp, framing: .raw) == nil)
    }
}
