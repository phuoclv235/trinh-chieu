import Foundation
import Testing

@testable import CoreModel

/// TV.4 PR 3c: Kiểm tra trước buổi nhóm báo camera PTZ không trả lời.
@Suite("Kiểm tra trước buổi nhóm: camera PTZ")
@MainActor
struct PTZPreflightTests {
    static let camera = UUID(uuidString: "00000000-0000-0000-0000-0000000000C1") ?? UUID()
    static let projector = UUID(uuidString: "00000000-0000-0000-0000-0000000000C2") ?? UUID()
    static let macroID = UUID(uuidString: "00000000-0000-0000-0000-0000000000C3") ?? UUID()

    func provider(entry: [SlideAction], macro: [SlideAction] = []) -> (InMemoryContentProvider, ServicePlan) {
        let provider = InMemoryContentProvider()
        provider.externalDevices[Self.camera] = ExternalDevice(
            id: Self.camera, name: "Camera bục giảng",
            link: .visca(host: "192.168.1.40", port: 52381, transport: .udp, framing: .sonyHeader))
        provider.externalDevices[Self.projector] = ExternalDevice(
            id: Self.projector, name: "Máy chiếu", link: .pjlink(host: "192.168.1.30", port: 4352))
        provider.macros[Self.macroID] = Macro(id: Self.macroID, name: "Góc mở đầu", steps: macro)
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let deck = UUID(uuidString: "00000000-0000-0000-0000-0000000000D1") ?? UUID()
        provider.presentations[deck] = Presentation(
            id: deck, kind: .generic, title: "Bộ", createdAt: created, modifiedAt: created, groups: [])
        let plan = ServicePlan(
            title: "Chúa Nhật", date: "2026-12-27",
            items: [.presentation(PlanPresentationItem(presentationID: deck, entryActions: entry))])
        provider.plans[plan.id] = plan
        return (provider, plan)
    }

    @Test("Chỉ camera PTZ có hành động VISCA mới được kiểm, tính cả bước Thao tác nhanh, mỗi camera một lần")
    func devices() {
        let (none, nonePlan) = provider(entry: [.sendDeviceCommand(device: Self.projector, .pjlink(.powerOn))])
        #expect(PreflightContent.capture(plan: nonePlan, provider: none).ptzDevices.isEmpty)

        let (both, plan) = provider(
            entry: [
                .sendDeviceCommand(device: Self.camera, .visca(.recallPreset(2))), .runMacro(Self.macroID),
            ],
            macro: [.sendDeviceCommand(device: Self.camera, .visca(.home))])
        #expect(PreflightContent.capture(plan: plan, provider: both).ptzDevices == [Self.camera])

        let (macroOnly, macroPlan) = provider(
            entry: [.runMacro(Self.macroID)], macro: [.sendDeviceCommand(device: Self.camera, .visca(.home))])
        #expect(PreflightContent.capture(plan: macroPlan, provider: macroOnly).ptzDevices == [Self.camera])
    }

    @Test("Camera không trả lời: Nên sửa, nêu tên; trả lời đủ thì không báo")
    func finding() async throws {
        let content = PreflightContent(plan: ServicePlan(title: "Chúa Nhật", date: "2026-12-27"), items: [])
        var facts = PreflightMachineFacts()
        #expect(try await MachineFactsCheck(facts: facts).run(content).isEmpty)
        facts.silentPTZCameras = ["Camera bục giảng", "Camera ban hát"]
        let found = try await MachineFactsCheck(facts: facts).run(content)
        #expect(found.map(\.kind) == [.ptzNoAnswer])
        #expect(found.first?.severity == .shouldFix)
        #expect(found.first?.subject == "Camera bục giảng, Camera ban hát")
    }

    @Test("Trang web bật tiếng mà tiếng chưa tới đường tiếng clip: Nên sửa")
    func webAudio() async throws {
        let content = PreflightContent(plan: ServicePlan(title: "Chúa Nhật", date: "2026-12-27"), items: [])
        var facts = PreflightMachineFacts()
        facts.webPageAudioProblem = "chưa được phép thu âm thanh"
        let found = try await MachineFactsCheck(facts: facts).run(content)
        #expect(found.map(\.kind) == [.webPageAudioMissing])
        #expect(found.first?.severity == .shouldFix)
    }
}
