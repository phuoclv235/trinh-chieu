import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.11: lệnh thiết bị khi nhận quyền")
struct StandbyDeviceStepTests {
    private static let switcher = ExternalDevice(name: "Bộ chuyển HDMI", link: .midi(device: "Bộ chuyển"))
    private static let mixer = ExternalDevice(name: "Bàn trộn", link: .osc(host: "192.168.1.40", port: 2223))
    private static let projector = ExternalDevice(
        name: "Máy chiếu phụ", link: .pjlink(host: "192.168.1.41", port: 4352))
    private static let program = DeviceCommand.midi(MIDIOutMessage(.programChange, number: 1))
    private static let scene = DeviceCommand.osc(OSCMessage("/scene/recall", [.int(12)]))

    @Test("Tệp cũ không có khoảng chờ đọc là gửi ngay; số lạ kẹp về lựa chọn; gửi ngay thì không ghi trường mới")
    func coding() throws {
        let id = UUID()
        func decode(_ extra: String) throws -> StandbyDeviceStep {
            let json =
                "{\"device\":\"\(id.uuidString)\",\"command\":{\"type\":\"pjlink\",\"pjlink\":{\"type\":\"powerOn\"}}"
                + extra + "}"
            return try JSONDecoder().decode(StandbyDeviceStep.self, from: Data(json.utf8))
        }
        let old = try decode("")
        #expect(old == StandbyDeviceStep(device: id, command: .pjlink(.powerOn)))
        #expect(old.delaySeconds == 0)
        let delays = try [-5, 1, 4, 10, 99].map { try decode(",\"delaySeconds\":\($0)").delaySeconds }
        #expect(delays == [0, 1, 5, 10, 10])
        #expect(try decode(",\"delaySeconds\":\"x\"").delaySeconds == 0)

        let plain = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        #expect(!plain.contains("delaySeconds"))
        var waiting = old
        waiting.delaySeconds = 4
        #expect(waiting.delaySeconds == 5)
        #expect(try JSONDecoder().decode(StandbyDeviceStep.self, from: JSONEncoder().encode(waiting)) == waiting)
    }

    @Test("Chạy chuỗi: đúng thứ tự, đúng khoảng chờ, lệnh lỗi vẫn gửi tiếp lệnh sau")
    @MainActor func runs() async {
        let steps = [
            StandbyDeviceStep(device: Self.switcher.id, command: Self.program),
            StandbyDeviceStep(device: Self.mixer.id, command: Self.scene, delaySeconds: 3),
            StandbyDeviceStep(device: Self.projector.id, command: .pjlink(.powerOn), delaySeconds: 1),
        ]
        var log: [String] = []
        let failed = await StandbyStepRunner.run(
            steps, pause: { log.append("chờ \($0)") },
            send: { index, step in
                log.append("gửi \(index)")
                return step.device != Self.mixer.id
            })
        #expect(log == ["gửi 0", "chờ 3", "gửi 1", "chờ 1", "gửi 2"])
        #expect(failed == [1])
        #expect(await StandbyStepRunner.run([], send: { _, _ in false }).isEmpty)
    }

    @Test("Đóng hộp giữa chừng: thôi gửi phần còn lại")
    @MainActor func cancelled() async {
        let steps = [0, 10].map {
            StandbyDeviceStep(device: Self.mixer.id, command: Self.scene, delaySeconds: $0)
        }
        var sent = 0
        let task = Task { @MainActor in
            _ = await StandbyStepRunner.run(
                steps,
                send: { _, _ in
                    sent += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                    return true
                })
        }
        await task.value
        #expect(sent == 1)
    }

    @Test("Bảng Thêm lệnh: gom theo thiết bị, lệnh đã có thì đánh dấu, bỏ lệnh sai loại và thiết bị đã gỡ")
    func menu() throws {
        let used = StandbyStepGroup.commands(in: [
            .sendDeviceCommand(device: Self.mixer.id, Self.scene), .setMediaMuted(true),
            .sendDeviceCommand(device: Self.mixer.id, Self.scene),
            .sendDeviceCommand(device: Self.mixer.id, Self.program),
            .sendDeviceCommand(device: UUID(), Self.scene),
        ])
        #expect(used.count == 4)
        let slide = Slide(actions: [.sendDeviceCommand(device: Self.mixer.id, Self.scene)])
        let macro = Macro(name: "Mở màn", steps: [.sendDeviceCommand(device: Self.switcher.id, Self.program)])
        let group = SlideGroup(label: GroupLabel(kind: .verse), slides: [slide, slide])
        let presentation = Presentation(
            kind: .song, title: "Bài", createdAt: Date(), modifiedAt: Date(), groups: [group])
        let library = StandbyStepGroup.commands(
            presentations: [presentation], plans: [], templates: [], macros: [macro])
        #expect(library.map(\.command) == [Self.program, Self.scene])
        let steps = [
            StandbyDeviceStep(device: Self.mixer.id, command: Self.scene, delaySeconds: 2),
            StandbyDeviceStep(device: Self.projector.id, command: .pjlink(.input(32))),
        ]
        let groups = StandbyStepGroup.groups(
            devices: [Self.switcher, Self.mixer, Self.projector], used: used, steps: steps)
        #expect(groups.map(\.title) == ["Bàn trộn · OSC", "Máy chiếu phụ · PJLink"])
        let mixer = try #require(groups.first)
        #expect(mixer.items.map(\.title) == ["Gửi /scene/recall 12"])
        #expect(mixer.items.map(\.isAdded) == [true])
        let projector = try #require(groups.last)
        #expect(projector.items.count == 6)
        #expect(projector.items.filter(\.isAdded).map(\.title) == ["Chọn đầu vào số 2 (mã 32)"])
    }

    @Test("Chữ của một dòng lệnh")
    func rows() {
        #expect(StandbyText.stepTitle(Self.program, device: "Bộ chuyển HDMI") == "Bộ chuyển HDMI: Đổi chương trình 2")
        #expect(StandbyText.stepDetail(Self.program, link: Self.switcher.link) == "Program Change 2 · kênh 1")
        #expect(StandbyText.stepTitle(Self.scene, device: nil) == "Thiết bị đã gỡ: Gửi /scene/recall 12")
        #expect(StandbyText.stepDetail(Self.scene, link: Self.mixer.link) == "192.168.1.40:2223")
        #expect(StandbyText.stepCommand(.pjlink(.input(11))) == "Chọn đầu vào mã 11")
        #expect(StandbyDeviceStep.delayChoices.map(StandbyText.stepDelay).prefix(2) == ["Gửi ngay", "Chờ 1 giây"])
        #expect(StandbyText.deviceCommandSummary(count: 2, devices: ["Bàn trộn", "Bàn trộn"]) == "2 lệnh · Bàn trộn")
    }

    @Test("Kết quả gửi thử: MIDI, OSC nói rõ không báo lại; lỗi nào cũng nêu việc làm tiếp")
    func results() throws {
        let zone = try #require(TimeZone(secondsFromGMT: 7 * 3_600))
        let at = Date(timeIntervalSince1970: 1_800_000_000)
        func message(
            _ result: StandbyText.StepResult, _ command: DeviceCommand, _ device: ExternalDevice?
        ) -> StandbyText.StepMessage {
            StandbyText.stepMessage(result, command: command, device: device, timeZone: zone)
        }
        let midi = message(.sent(at: at), Self.program, Self.switcher)
        #expect(midi.isSent && midi.lead.isEmpty)
        #expect(
            midi.text == "Đã gửi lúc 15:00:00. MIDI không báo lại, bạn nhìn Bộ chuyển HDMI xem đã đổi chưa.")
        #expect(message(.sent(at: at), Self.scene, Self.mixer).text.contains("OSC không báo lại"))
        #expect(message(.sent(at: at), .pjlink(.powerOn), Self.projector).text.hasSuffix("báo đã nhận lệnh."))

        let lost = message(.failed(.unreachable), Self.scene, Self.mixer)
        #expect(!lost.isSent && lost.lead == "Chưa gửi được tới Bàn trộn.")
        #expect(lost.text.hasPrefix("Máy này không thấy 192.168.1.40 trong mạng. Xem thiết bị đã bật"))
        #expect(message(.failed(.notPlugged), Self.program, Self.switcher).text.contains("“Bộ chuyển”"))
        for fault in DeviceSendFault.allCases {
            let text = message(.failed(fault), Self.scene, nil).text
            let hasNextStep = text.contains("gửi thử lại") || text.contains("gỡ lệnh")
            #expect(hasNextStep, "\(fault)")
        }
    }
}
