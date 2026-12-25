import Foundation
import Testing

@testable import CoreModel

/// N11.2: lệnh ra thiết bị, Sự kiện phát ra.
@Suite("Lệnh ra thiết bị: mã hoá, chạy trong Thao tác nhanh")
struct DeviceCommandTests {
    static let projector = UUID(uuidString: "00000000-0000-0000-0000-00000000B001") ?? UUID()
    static let wing = UUID(uuidString: "00000000-0000-0000-0000-00000000B002") ?? UUID()
    static let macroID = UUID(uuidString: "00000000-0000-0000-0000-00000000B0C0") ?? UUID()

    static let steps: [SlideAction] = [
        .sendDeviceCommand(device: projector, .pjlink(.powerOn)),
        .setStageMessage("Bắt đầu"),
        .sendDeviceCommand(device: wing, .osc(OSCMessage("/ch/01/mix/on", [.int(0)]))),
    ]

    @Test("SlideAction khứ hồi với lệnh ra thiết bị mọi loại")
    func roundTrip() throws {
        let actions: [SlideAction] =
            Self.steps + [
                .sendDeviceCommand(
                    device: Self.wing, .midi(MIDIOutMessage(.controlChange, channel: 2, number: 20, value: 64))),
                .sendDeviceCommand(device: Self.projector, .pjlink(.shutter(true))),
                .sendDeviceCommand(device: Self.projector, .pjlink(.input(31))),
            ]
        let data = try JSONEncoder().encode(actions)
        #expect(try JSONDecoder().decode([SlideAction].self, from: data) == actions)
    }

    @Test("Bản cũ gặp loại hành động lạ: bỏ riêng bước đó, Thao tác nhanh vẫn đọc")
    func olderVersionSkipsUnknown() throws {
        let json = #"""
            {"schemaVersion":1,"id":"00000000-0000-0000-0000-00000000B0C0","name":"Bắt đầu","steps":[
              {"type":"setStageMessage","text":"A"},
              {"type":"guiLenhVisca","device":"00000000-0000-0000-0000-00000000B001"},
              {"type":"sendDeviceCommand","device":"00000000-0000-0000-0000-00000000B001","command":{"type":"dmx"}}
            ]}
            """#
        let macro = try JSONDecoder().decode(Macro.self, from: Data(json.utf8))
        #expect(macro.steps == [.setStageMessage("A")])
    }

    @Test("Lệnh không gửi được bị bỏ khi đọc")
    func validation() {
        func valid(_ command: DeviceCommand) -> Bool {
            SlideAction.sendDeviceCommand(device: Self.wing, command).validated != nil
        }
        #expect(valid(.osc(OSCMessage("/a", [.int(1)]))))
        #expect(!valid(.osc(OSCMessage("a"))))
        #expect(!valid(.osc(OSCMessage("/a b"))))
        #expect(!valid(.osc(OSCMessage("/a", Array(repeating: .null, count: 9)))))
        #expect(!valid(.osc(OSCMessage("/a", [.float(.nan)]))))
        #expect(!valid(.osc(OSCMessage("/a", [.string(String(repeating: "x", count: 201))]))))
        #expect(!valid(.pjlink(.input(5))))
        #expect(MIDIOutMessage(.note, channel: 20, number: 200, value: 255).bytes == [0x9F, 127, 127])
        #expect(MIDIOutMessage(.programChange, number: 4).bytes == [0xC0, 4])
        #expect(DeviceCommand.pjlink(.powerOn).summary == "Máy chiếu: bật")
        #expect(DeviceCommand.osc(OSCMessage("/x", [.int(1), .string("a")])).summary == "OSC /x 1 “a”")
    }

    @MainActor struct World {
        let library = SampleLibrary()
        let sink = RecordingSink()
        let devices: RecordingDeviceCommandSink
        let controller: ShowController

        init(known: Set<UUID>, attachSink: Bool = true) {
            library.provider.macros[DeviceCommandTests.macroID] = Macro(
                id: DeviceCommandTests.macroID, name: "Bắt đầu buổi nhóm", steps: DeviceCommandTests.steps)
            devices = RecordingDeviceCommandSink(knownDevices: known)
            controller = ShowController(
                provider: library.provider, sink: sink, resolver: SceneResolver(), log: InMemoryServiceLog(),
                clock: FakeClock(), deviceSink: attachSink ? devices : nil)
        }
    }

    @Test("Thao tác nhanh gọi nơi nhận đúng thứ tự; không đổi trạng thái trình chiếu ngoài bước khác")
    @MainActor func macroSendsInOrder() {
        let world = World(known: [Self.projector, Self.wing])
        let before = world.controller.state
        world.controller.send(.runMacro(Self.macroID))
        #expect(world.devices.sent.map(\.device) == [Self.projector, Self.wing])
        #expect(world.devices.sent.first?.command == .pjlink(.powerOn))
        #expect(world.controller.state.failedActions.isEmpty)
        var expected = before
        expected.stageMessage = "Bắt đầu"
        #expect(world.controller.state.stageMessage == expected.stageMessage)
    }

    @Test("Thiết bị không có trên máy, hay máy chưa có nơi nhận: ghi failedActions, bước khác vẫn chạy")
    @MainActor func missingDevice() {
        let world = World(known: [Self.projector])
        world.controller.send(.runMacro(Self.macroID))
        #expect(world.devices.sent.count == 1)
        #expect(world.controller.state.failedActions == [Self.steps[2]])
        #expect(world.controller.state.stageMessage == "Bắt đầu")

        let detached = World(known: [Self.projector, Self.wing], attachSink: false)
        detached.controller.send(.runMacro(Self.macroID))
        #expect(detached.controller.state.failedActions.count == 2)
    }

    @Test("P26: hành động lưu chỉ gọi vị trí nhớ, về giữa; lưu vị trí nhớ, quay tay bị bỏ và ghi failedActions")
    @MainActor func storedCameraCommandsAreRecallOnly() {
        let world = World(known: [Self.projector])
        let save = SlideAction.sendDeviceCommand(device: Self.projector, .visca(.savePreset(3)))
        let move = SlideAction.sendDeviceCommand(device: Self.projector, .visca(.move(pan: 5, tilt: 0)))
        let recall = SlideAction.sendDeviceCommand(device: Self.projector, .visca(.recallPreset(3)))
        world.library.provider.macros[Self.macroID] = Macro(
            id: Self.macroID, name: "Camera", steps: [save, move, recall])
        world.controller.send(.runMacro(Self.macroID))
        #expect(world.devices.sent.map(\.command) == [.visca(.recallPreset(3))])
        #expect(world.controller.state.failedActions == [save, move])
    }

    @Test("Tập dượt: không gửi lệnh ra ngoài, không phải lỗi")
    @MainActor func rehearsal() {
        let world = World(known: [Self.projector, Self.wing])
        world.controller.send(.setRehearsal(true))
        world.controller.send(.runMacro(Self.macroID))
        #expect(world.devices.sent.isEmpty)
        #expect(world.controller.state.failedActions.isEmpty)
    }

    @Test("Danh sách thiết bị đọc khoan dung; Link nhận đúng loại lệnh")
    func deviceList() throws {
        let devices = [
            ExternalDevice(id: Self.projector, name: "Máy chiếu phụ", link: .pjlink(host: "192.168.1.30", port: 4352)),
            ExternalDevice(
                id: Self.wing, name: "Wing", link: .osc(host: "192.168.1.40", port: 2223), receivesEvents: true),
        ]
        var list = try JSONSerialization.jsonObject(with: try JSONEncoder().encode(devices)) as? [Any] ?? []
        // Loại lạ (bản mới hơn thêm vào) bị bỏ qua; `visca` nay là loại hợp lệ (TV.4).
        list.append(["id": UUID().uuidString, "name": "?", "link": ["type": "dmx-nghe-thuat", "host": "x"]])
        list.append(["rác"])
        list.append(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(devices[0])))
        let decoded = ExternalDevice.decodeList(try JSONSerialization.data(withJSONObject: list))
        #expect(decoded == devices)
        #expect(
            ExternalDevice(name: "x", link: .pjlink(host: "a", port: 1), receivesEvents: true).receivesEvents == false)
        #expect(devices[0].link.accepts(.pjlink(.powerOff)))
        #expect(!devices[0].link.accepts(.osc(OSCMessage("/a"))))
    }
}

@Suite("Sự kiện phát ra: so hai trạng thái")
struct ShowEventDeriverTests {
    static let plan = UUID()
    static let item = UUID()

    static func live(_ index: Int, item: UUID = item) -> LivePosition {
        LivePosition(
            source: .planItem(planID: plan, itemID: item), slideIndex: index, slideID: UUID(),
            wentLiveAt: Date(timeIntervalSince1970: 0))
    }

    @Test("Đổi trang, đổi mục, xoá lớp, đóng băng, khoá, đồng hồ")
    func pairs() {
        let lookup = ShowEventDeriver.Lookup(slideCount: { _ in 5 }, itemTitle: { _ in "Thánh ca 1" })
        var old = ShowState()
        var new = old
        new.live = Self.live(0)
        var events = ShowEventDeriver.events(from: old, to: new, lookup: lookup)
        #expect(
            events == [
                .itemChanged(id: Self.item, title: "Thánh ca 1"),
                .slideChanged(index: 0, count: 5, itemTitle: "Thánh ca 1"),
            ])
        old = new
        new.live = Self.live(1)
        new.isFrozen = true
        new.isLocked = true
        events = ShowEventDeriver.events(from: old, to: new, lookup: lookup)
        #expect(
            events == [
                .slideChanged(index: 1, count: 5, itemTitle: "Thánh ca 1"), .freezeChanged(true), .lockChanged(true),
            ])
        #expect(ShowEventDeriver.events(from: new, to: new).isEmpty)
    }

    @Test("Chuỗi 10.000 trạng thái ngẫu nhiên: không sập; không đổi thì không có sự kiện")
    func randomWalk() {
        var random = SystemRandomNumberGenerator()
        var state = ShowState()
        for _ in 0..<10_000 {
            var next = state
            switch Int.random(in: 0..<5, using: &random) {
            case 0: next.live = Self.live(Int.random(in: 0..<4, using: &random))
            case 1: next.isFrozen.toggle()
            case 2: next.isLocked.toggle()
            case 3: next.live = nil
            default: break
            }
            let events = ShowEventDeriver.events(from: state, to: next)
            if next == state { #expect(events.isEmpty) }
            state = next
        }
    }

    @Test("Sự kiện khứ hồi JSON phẳng")
    func json() throws {
        let events: [ShowEvent] = [
            .slideChanged(index: 2, count: nil, itemTitle: "A"), .itemChanged(id: nil, title: nil),
            .layerCleared(.clip),
            .layerSet(.overlay), .lookChanged(.program, name: "Giảng"), .freezeChanged(false), .lockChanged(true),
            .recordingChanged(true), .timerChanged(slot: 1, running: true), .mediaEnded(.background),
        ]
        let data = try JSONEncoder().encode(events)
        #expect(try JSONDecoder().decode([ShowEvent].self, from: data) == events)
        #expect(
            String(decoding: try JSONEncoder().encode(ShowEvent.freezeChanged(true)), as: UTF8.self).contains(
                "\"type\":\"freeze\""))
    }
}
