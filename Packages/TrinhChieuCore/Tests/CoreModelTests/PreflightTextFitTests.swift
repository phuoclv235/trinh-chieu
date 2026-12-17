import Foundation
import Testing

@testable import CoreModel

@Suite("Kiểm tra trước buổi nhóm: chữ tràn, chế độ màn, CPU (TD.8 PR 3)")
@MainActor
struct PreflightTextFitTests {
    private func machine(_ facts: PreflightMachineFacts) async throws -> [PreflightFinding] {
        let fixture = try PreflightFixture()
        let content = PreflightContent.capture(plan: fixture.plan(), provider: fixture.provider)
        return try await MachineFactsCheck(facts: facts).run(content)
    }

    private func songPlan(_ fixture: PreflightFixture) -> ServicePlan {
        let slides = [
            Slide(id: fixedID(431), elements: [.text(TextElement(slot: .body, text: "Ngắn"))]),
            Slide(
                id: fixedID(432),
                elements: [
                    .text(TextElement(slot: .body, text: "Dài lắm")),
                    .text(TextElement(frame: PixelRect(x: 0, y: 0, width: 400, height: 100), text: "Ô tự do")),
                    .text(TextElement(slot: .body, text: "   ")),
                ]),
            Slide(id: fixedID(433), elements: [.text(TextElement(slot: .body, text: "Lời chính\n//\nLyrics"))]),
        ]
        let label = GroupLabel(kind: .verse, number: 1)
        let song = fixture.presentation(430, groups: [SlideGroup(id: fixedID(434), label: label, slides: slides)])
        return ServicePlan(
            id: fixedID(300), title: "Chúa Nhật", date: "2026-12-06",
            items: [
                .presentation(PlanPresentationItem(id: fixedID(435), presentationID: song.id)),
                .note(PlanNoteItem(id: fixedID(436), text: "Ghi chú")),
            ])
    }

    @Test("Gom ô chữ: đúng số trang, bỏ ô rỗng, ô theo khung mẫu và ô tự do giữ khung riêng")
    func textBoxes() throws {
        let fixture = try PreflightFixture()
        let boxes = PreflightContent.textBoxes(plan: songPlan(fixture), provider: fixture.provider)
        #expect(boxes.allSatisfy { $0.itemID == fixedID(435) })
        #expect(boxes.filter { $0.slideNumber == 1 }.count == 1)
        // Trang 2: ô theo khung mẫu và ô tự do; ô chỉ có khoảng trắng bị bỏ.
        let second = boxes.filter { $0.slideNumber == 2 }
        #expect(second.count == 2)
        #expect(second.contains { $0.size == PixelSize(width: 400, height: 100) && $0.block.string == "Ô tự do" })
        #expect(boxes.contains { $0.slideNumber == 3 })
    }

    @Test("Chữ tràn: mỗi trang tràn một điểm Nên sửa, gắn với mục, tên bài kèm số trang")
    func overflow() async throws {
        let fixture = try PreflightFixture()
        let plan = songPlan(fixture)
        let boxes = PreflightContent.textBoxes(plan: plan, provider: fixture.provider)
        let content = PreflightContent.capture(plan: plan, provider: fixture.provider)
        // Bộ đo giả: chữ "Dài lắm" và "Ô tự do" (cùng trang 2) tràn; trang 2 chỉ báo một lần.
        let check = TextOverflowCheck(boxes: boxes) { block, _ in
            block.string != "Ngắn" && !block.string.contains("Lời") && block.string != "Lyrics"
        }
        let found = try await check.run(content)
        #expect(found.count == 1)
        #expect(found.first?.kind == .textOverflow)
        #expect(found.first?.severity == .shouldFix)
        #expect(found.first?.planItemID == fixedID(435))
        #expect(found.first?.subject.hasSuffix("\u{1F}2") == true)
        // Không gì tràn: sạch.
        #expect(try await TextOverflowCheck(boxes: boxes) { _, _ in false }.run(content).isEmpty)
    }

    @Test("Màn đầu ra dưới 50 Hz hoặc khác tỉ lệ khung vẽ: Nên sửa; đúng thì không báo")
    func outputModes() async throws {
        var facts = PreflightMachineFacts()
        facts.outputModes = [
            .init(
                role: "Đầu ra chính", screen: "LED", pixelSize: PixelSize(width: 3840, height: 2160), refreshRate: 30),
            .init(
                role: "Màn hình nhắc", screen: "DELL", pixelSize: PixelSize(width: 1920, height: 1200), refreshRate: 60,
                canvas: PixelSize(width: 1920, height: 1080)),
            // Khung vẽ nhỏ hơn nhưng cùng tỉ lệ: lõi dựng hình co vừa, không báo. 50 Hz là đủ.
            .init(
                role: "Cửa sổ phát", screen: "HDMI", pixelSize: PixelSize(width: 3840, height: 2160), refreshRate: 50,
                canvas: PixelSize(width: 1920, height: 1080)),
        ]
        let found = try await machine(facts)
        #expect(found.map(\.kind) == [.outputLowRefresh, .outputResolutionMismatch])
        #expect(found.allSatisfy { $0.severity == .shouldFix && $0.planItemID == nil })
        #expect(found.first?.subject == "Đầu ra chính\u{1F}LED\u{1F}30")
        #expect(found.last?.subject == "Màn hình nhắc\u{1F}DELL\u{1F}1920×1200\u{1F}1920×1080")
    }

    @Test("Ứng dụng khác trên 50% CPU: Biết thôi, nặng nhất trước")
    func busyCPU() async throws {
        var facts = PreflightMachineFacts()
        facts.processLoads = [
            .init(name: "Chrome Helper", percent: 72.4), .init(name: "Zoom", percent: 50),
            .init(name: "Xcode", percent: 130),
        ]
        let found = try await machine(facts)
        #expect(found.map(\.subject) == ["Xcode\u{1F}130", "Chrome Helper\u{1F}72"])
        #expect(found.allSatisfy { $0.kind == .busyCPU && $0.severity == .info })
    }
}
