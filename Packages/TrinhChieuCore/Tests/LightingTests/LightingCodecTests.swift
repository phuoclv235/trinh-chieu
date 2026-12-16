import Foundation
import Testing

@testable import Lighting

private let fixturesDirectory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
    .appendingPathComponent("Fixtures")

private func json(_ text: String) -> Data { Data(text.utf8) }

private let rigID = "00000000-0000-4000-8000-000000000001"
private let fixtureA = "00000000-0000-4000-8000-0000000000A1"
private let profileID = "6C1A0000-0000-4000-8000-000000000003"
private let modeID = "6C1A0000-0000-4000-8001-000000030001"

@Suite("Đọc ghi tệp đèn")
struct LightingCodecTests {
    @Test("Giàn mẫu đọc rồi ghi lại không đổi")
    func rigRoundTrip() throws {
        let rig = SampleRig.make()
        let data = try LightingCodec.encode(rig)
        let decoded = try LightingCodec.decodeRig(data)
        #expect(decoded.value == rig)
        #expect(decoded.notes.isEmpty)
        #expect(decoded.migratedFrom == nil)
        #expect(try LightingCodec.encode(decoded.value) == data)
    }

    @Test("Ảnh chụp JSON của giàn mẫu khớp tệp trong Fixtures")
    func rigSnapshot() throws {
        let data = try LightingCodec.encode(SampleRig.make())
        let url = fixturesDirectory.appendingPathComponent("sample-rig.json")
        if ProcessInfo.processInfo.environment["LIGHTING_UPDATE_SNAPSHOTS"] == "1" {
            try data.write(to: url)
        }
        let expected = try Data(contentsOf: url)
        #expect(
            String(decoding: data, as: UTF8.self) == String(decoding: expected, as: UTF8.self),
            "Chạy lại với LIGHTING_UPDATE_SNAPSHOTS=1 nếu cố ý đổi định dạng (nhớ thêm bước chuyển đổi).")
        // Tệp trong kho đọc được không ghi chú.
        #expect(try LightingCodec.decodeRig(expected).notes.isEmpty)
    }

    @Test("Mọi loại dựng sẵn đọc rồi ghi lại không đổi")
    func profileRoundTrip() throws {
        for profile in BuiltInProfiles.all {
            let decoded = try LightingCodec.decodeProfile(LightingCodec.encode(profile))
            #expect(decoded.value == profile)
            #expect(decoded.notes.isEmpty)
        }
    }

    @Test("Đủ ba kiểu đích xuất, khoảng có tên, nguồn loại đèn qua vòng mã hoá")
    func everyCaseRoundTrip() throws {
        let destinations: [OutputDestination] = [
            .sacn(universe: 7, unicastHost: "2.0.0.10", priority: 150),
            .sacn(universe: 1, unicastHost: nil, priority: 100),
            .artNet(host: "2.255.255.255", portAddress: 32_767),
            .enttecPro(serial: "EN123", port: 2),
        ]
        var rig = LightRig(id: testID(1), name: "Đủ kiểu")
        rig.routes = destinations.enumerated().map {
            OutputRoute(id: testID(50 + $0), universe: $0 + 1, destination: $1)
        }
        rig.routes[1].isEnabled = false
        #expect(try LightingCodec.decodeRig(LightingCodec.encode(rig)).value == rig)

        let sources: [ProfileSource] = [
            .builtIn, .user, .openFixtureLibrary(key: "chauvet-dj/slimpar-pro-h-usb"), .gdtf(fixtureTypeID: "ABC"),
        ]
        for (index, source) in sources.enumerated() {
            let channel = ChannelDefinition(
                attribute: .gobo, head: 1, offset: 0, fineOffset: 1, defaultValue: 0.25, highlightValue: 0.5,
                snaps: true, inverted: true,
                ranges: [
                    ChannelRange(from: 0, to: 9, name: "Mở", kind: .fixed),
                    ChannelRange(from: 10, to: 255, name: "Gobo 1"),
                ])
            let profile = FixtureProfile(
                id: testID(70 + index), manufacturer: "Hãng", name: "Đầu quay",
                modes: [
                    FixtureMode(id: testID(80), name: "2 kênh", channelCount: 2, headCount: 2, channels: [channel])
                ],
                source: source, notes: "Ghi chú")
            #expect(try LightingCodec.decodeProfile(LightingCodec.encode(profile)).value == profile)
        }
    }

    @Test("Trường lạ ở cấp tệp và thuộc tính lạ sống sót qua đọc rồi ghi")
    func unknownFieldsSurvive() throws {
        let text = """
            {"schemaVersion":1,"id":"\(profileID)","manufacturer":"","name":"Lạ","source":{"kind":"user"},"notes":"",
             "futureField":{"a":[1,2.5,true,null,"x"]},"modes":[{"id":"\(modeID)","name":"m","channelCount":1,
             "channels":[{"attribute":"laserPower","offset":0}]}]}
            """
        let decoded = try LightingCodec.decodeProfile(json(text))
        #expect(decoded.value.modes[0].channels[0].attribute.rawValue == "laserPower")
        #expect(!decoded.value.modes[0].channels[0].attribute.isKnown)
        #expect(decoded.value.modes[0].channels[0].attribute.family == .control)
        #expect(decoded.value.unknownFields["futureField"] != nil)
        let again = try LightingCodec.decodeProfile(LightingCodec.encode(decoded.value))
        #expect(again.value == decoded.value)
        let written = String(decoding: try LightingCodec.encode(again.value), as: UTF8.self)
        #expect(written.contains("\"futureField\""))
        #expect(written.contains("laserPower"))

        let rigText = """
            {"schemaVersion":1,"id":"\(rigID)","name":"G","fixtures":[],"groups":[],"routes":[],"scenes2":[1]}
            """
        let rig = try LightingCodec.decodeRig(json(rigText))
        #expect(rig.value.unknownFields["scenes2"] == .array([.number(1)]))
        #expect(String(decoding: try LightingCodec.encode(rig.value), as: UTF8.self).contains("\"scenes2\""))
    }

    @Test("Phần tử hỏng bị bỏ riêng, số ngoài khoảng bị kẹp, trường sai kiểu lấy mặc định")
    func lenientDecoding() throws {
        let text = """
            {"schemaVersion":1,"id":"\(rigID)","name":42,
             "fixtures":[
               {"id":"\(fixtureA)","number":1,"name":"A","profileID":"\(profileID)","modeID":"\(modeID)",
                "address":{"universe":0,"channel":900},"invertPan":"có"},
               {"id":"không phải mã","number":2,"profileID":"\(profileID)","modeID":"\(modeID)"},
               {"number":3},
               7
             ],
             "groups":{"sai":"kiểu"},
             "routes":[{"id":"\(fixtureA)","universe":1,"destination":{"kind":"midi"}},
                       {"id":"\(fixtureA)","universe":1,"destination":{"kind":"sacn","universe":1,"priority":999}}]}
            """
        let decoded = try LightingCodec.decodeRig(json(text))
        let rig = decoded.value
        #expect(rig.name == "")
        #expect(rig.fixtures.count == 1)
        #expect(rig.fixtures[0].address == DMXAddress(universe: 1, channel: 512))
        #expect(rig.fixtures[0].invertPan == false)
        #expect(rig.groups.isEmpty)
        #expect(rig.routes.count == 1)
        #expect(rig.routes[0].destination == .sacn(universe: 1, unicastHost: nil, priority: 200))
        let kinds = decoded.notes.map(\.kind)
        #expect(kinds.filter { $0 == .droppedElement }.count == 4)
        #expect(kinds.filter { $0 == .clampedValue }.count == 3)
        #expect(kinds.contains(.defaultedField))
        #expect(decoded.notes.contains { $0.path == "fixtures.0.address.channel" })
        #expect(decoded.notes.allSatisfy { !$0.message.isEmpty })
    }

    @Test("Tệp không ghi phiên bản coi là 1 kèm ghi chú")
    func missingSchemaVersion() throws {
        let decoded = try LightingCodec.decodeRig(json("{\"id\":\"\(rigID)\"}"))
        #expect(decoded.value.schemaVersion == 1)
        #expect(decoded.notes.map(\.kind) == [.missingSchemaVersion])
    }

    @Test("Tệp của bản mới hơn bị từ chối, không đọc nửa chừng")
    func newerSchemaRefused() {
        #expect(throws: LightingCodecError.newerSchema(found: 2, supported: 1)) {
            try LightingCodec.decodeRig(json("{\"schemaVersion\":2,\"id\":\"\(rigID)\"}"))
        }
        #expect(throws: LightingCodecError.invalidSchemaVersion) {
            try LightingCodec.decodeProfile(json("{\"schemaVersion\":\"1\",\"id\":\"\(rigID)\"}"))
        }
        #expect(throws: LightingCodecError.invalidSchemaVersion) {
            try LightingCodec.decodeProfile(json("{\"schemaVersion\":1.5,\"id\":\"\(rigID)\"}"))
        }
        #expect(throws: LightingCodecError.notAnObject) { try LightingCodec.decodeRig(json("[1]")) }
        #expect(throws: LightingCodecError.notAnObject) { try LightingCodec.decodeRig(json("{\"id\":")) }
        #expect(throws: (any Error).self) { try LightingCodec.decodeRig(json("{\"schemaVersion\":1}")) }
        let message = LightingCodecError.newerSchema(found: 3, supported: 1).errorDescription ?? ""
        #expect(message.contains("mới hơn"))
    }

    @Test("Mọi lỗi đọc có lời tiếng Việt")
    func errorMessages() {
        let errors: [LightingCodecError] = [
            .notAnObject, .invalidSchemaVersion, .newerSchema(found: 2, supported: 1), .unreadable("thiếu mã"),
        ]
        for error in errors { #expect((error.errorDescription ?? "").hasPrefix("Tệp đèn")) }
    }

    @Test("Địa chỉ in theo kiểu bàn đèn và so thứ tự theo đường rồi kênh")
    func addressFormatting() {
        #expect(DMXAddress(universe: 1, channel: 1).description == "1.001")
        #expect(DMXAddress(universe: 2, channel: 512).description == "2.512")
        #expect(DMXAddress(universe: 1, channel: 512) < DMXAddress(universe: 2, channel: 1))
        #expect(DMXAddress(universe: 0, channel: 0) == DMXAddress(universe: 1, channel: 1))
    }
}
