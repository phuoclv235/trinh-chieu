import CorruptCorpus
import Foundation
import Testing

@testable import CoreModel

@Suite("Kiểm tra trước buổi nhóm: nhóm Máy (TD.8 PR 2)")
@MainActor
struct PreflightMachineTests {
    private func run(
        _ facts: PreflightMachineFacts, fonts: [PreflightFontUse] = []
    ) async throws -> [PreflightFinding] {
        let fixture = try PreflightFixture()
        let content = PreflightContent.capture(plan: fixture.plan(), provider: fixture.provider)
        return try await MachineFactsCheck(facts: facts, fonts: fonts).run(content)
    }

    @Test("Máy sạch: không có điểm nào")
    func cleanMachine() async throws {
        var facts = PreflightMachineFacts()
        facts.installedFonts = ["Be Vietnam Pro"]
        facts.freeDiskBytes = 50_000_000_000
        let found = try await run(facts, fonts: [PreflightFontUse(family: "be vietnam pro", itemIDs: [fixedID(302)])])
        #expect(found.isEmpty)
    }

    @Test("Đầu ra, âm thanh, quyền Ghi màn hình: mức Chặn")
    func blockingFacts() async throws {
        var facts = PreflightMachineFacts()
        facts.unattachedOutputs = [.init(role: "Đầu ra chính", screen: "HDMI 2")]
        facts.unavailableOutputs = [.init(role: "Màn hình nhắc", screen: "DELL")]
        facts.sharedScreens = ["DELL"]
        facts.missingAudioDevice = "Wing USB"
        facts.needsScreenCapture = true
        facts.hasScreenCapturePermission = false
        let found = try await run(facts)
        #expect(
            found.map(\.kind) == [
                .outputUnattached, .outputUnavailable, .outputSharedScreen, .audioDeviceMissing, .screenCaptureDenied,
            ])
        #expect(found.allSatisfy { $0.severity == .blocking && $0.planItemID == nil })
        // Quyền đã cấp, hoặc không dùng nguồn bắt hình: không báo.
        facts.hasScreenCapturePermission = true
        #expect(try await run(facts).contains { $0.kind == .screenCaptureDenied } == false)
    }

    @Test("Camera cần dùng mà chưa cắm: mức Nên sửa, mỗi camera một điểm (TV.1)")
    func missingCamera() async throws {
        var facts = PreflightMachineFacts()
        facts.missingCameras = ["Máy giữa", "Webcam"]
        let found = try await run(facts)
        #expect(found.map(\.kind) == [.cameraMissing, .cameraMissing])
        #expect(found.map(\.subject) == ["Máy giữa", "Webcam"])
        #expect(found.allSatisfy { $0.severity == .shouldFix && $0.planItemID == nil })
    }

    @Test("Chương trình chưa có bản sao lưu mới (TS.4): mức Nên sửa, một điểm")
    func backupMissing() async throws {
        var facts = PreflightMachineFacts()
        #expect(try await run(facts).contains { $0.kind == .backupMissing } == false)
        facts.backupMissing = "Chưa có bản nào"
        let found = try await run(facts).filter { $0.kind == .backupMissing }
        #expect(found.count == 1)
        #expect(found.first?.severity == .shouldFix)
        #expect(found.first?.subject == "Chưa có bản nào")
    }

    @Test("Phiên dịch chỉ kiểm khi đang dùng: thiếu khoá, không mạng, mất micro")
    func interpretation() async throws {
        var facts = PreflightMachineFacts()
        facts.missingInterpretationKeys = ["gemini"]
        facts.isOnline = false
        facts.missingMicrophone = "Wing USB"
        #expect(try await run(facts).isEmpty)
        facts.interpretationInUse = true
        let found = try await run(facts)
        #expect(
            found.map(\.kind) == [.interpretationKeyMissing, .interpretationOffline, .interpretationMicrophoneMissing])
        #expect(found.first?.subject == "gemini")
    }

    @Test("Phông thiếu: một điểm Nên sửa cho mỗi mục dùng phông; chưa đọc được danh sách phông thì bỏ qua")
    func missingFonts() async throws {
        let use = PreflightFontUse(family: "Be Vietnam Pro", itemIDs: [fixedID(302), fixedID(303)])
        var facts = PreflightMachineFacts()
        #expect(try await run(facts, fonts: [use]).isEmpty)
        facts.installedFonts = ["Helvetica"]
        let found = try await run(facts, fonts: [use])
        #expect(found.map(\.kind) == [.missingFont, .missingFont])
        #expect(found.map(\.planItemID) == [fixedID(302), fixedID(303)])
        #expect(found.allSatisfy { $0.severity == .shouldFix && $0.subject == "Be Vietnam Pro" })
    }

    @Test("Đĩa dưới 2 GB, máy nóng, chạy pin: mức Biết thôi")
    func infoFacts() async throws {
        var facts = PreflightMachineFacts()
        facts.freeDiskBytes = 1_500_000_000
        facts.isHot = true
        facts.isOnBattery = true
        let found = try await run(facts)
        #expect(found.map(\.kind) == [.lowDiskSpace, .thermalPressure, .onBattery])
        #expect(found.allSatisfy { $0.severity == .info })
        facts.freeDiskBytes = PreflightMachineFacts.lowDiskThreshold
        #expect(try await run(facts).contains { $0.kind == .lowDiskSpace } == false)
    }

    @Test("Chia sẻ hình (TX.1): không mở được là Nên sửa, có app nhận là Biết thôi")
    func sharedOutputFacts() async throws {
        var facts = PreflightMachineFacts()
        #expect(try await run(facts).isEmpty)
        facts.failedSharedOutputs = ["Lời trong suốt", "Màn LED"]
        facts.receivingSharedOutputs = 1
        let found = try await run(facts)
        #expect(found.map(\.kind) == [.sharedOutputFailed, .sharedOutputReceiving])
        #expect(found.map(\.severity) == [.shouldFix, .info])
        #expect(found.first?.subject == "Lời trong suốt, Màn LED")
        #expect(found.last?.subject == "1")
    }

    @Test("Máy con (TM.5): mất liên lạc chỉ báo một điểm Chặn; khác bản Chặn; thiếu media, phông Nên sửa")
    func nodeFacts() async throws {
        var facts = PreflightMachineFacts()
        facts.nodes = [
            .init(name: "Máy sảnh", offline: true, incompatible: true, missingMedia: 3, missingFonts: ["Lora"]),
            .init(name: "Máy phụ", offline: false, incompatible: true, missingMedia: 2, missingFonts: ["Lora", "A"]),
            .init(name: "Máy trẻ", offline: false, incompatible: false, missingMedia: 0, missingFonts: []),
        ]
        let found = try await run(facts)
        #expect(found.map(\.kind) == [.nodeOffline, .nodeVersion, .nodeMissingMedia, .nodeMissingFonts])
        #expect(found.map(\.severity) == [.blocking, .blocking, .shouldFix, .shouldFix])
        #expect(found.map(\.subject) == ["Máy sảnh", "Máy phụ", "Máy phụ\u{1F}2", "Máy phụ\u{1F}Lora, A"])
    }

    @Test("Phòng phụ (TM.18): dòng đưa vào nguyên mức, giữ thứ tự bảng, đọc lại đúng")
    func farRooms() async throws {
        var facts = PreflightMachineFacts()
        let rows = [
            PreflightExternalFinding(source: "Mẫu", order: 2, title: "Đồng hồ", detail: "Lệch", severity: .info),
            PreflightExternalFinding(source: "Mẫu", order: 10, title: "Chống ngủ", detail: "Có", severity: .info),
        ]
        facts.farRooms = rows
        let found = try await run(facts)
        #expect(found.map(\.kind) == [.farRoom, .farRoom])
        #expect(PreflightReport.sorted(found.reversed(), itemOrder: [:]).map(PreflightExternalFinding.init) == rows)
        let odd = PreflightExternalFinding(PreflightFinding(kind: .farRoom, severity: .info, subject: "Mẫu"))
        #expect(odd.source == "Mẫu" && odd.title.isEmpty && odd.detail.isEmpty)
    }

    @Test("Phông của chương trình: lấy kiểu ô mẫu đã áp phần đè, mỗi mục một lần, bỏ phông hệ thống")
    func fontUsage() throws {
        let fixture = try PreflightFixture()
        let styled = TextStyleOverride(fontFamily: "Be Vietnam Pro")
        let slides = [
            Slide(id: fixedID(421), elements: [.text(TextElement(slot: .body, text: "A", style: styled))]),
            Slide(id: fixedID(422), elements: [.text(TextElement(slot: .body, text: "B", style: styled))]),
            Slide(
                id: fixedID(423),
                elements: [.text(TextElement(slot: .body, text: "C", style: TextStyleOverride(fontFamily: "system")))]),
        ]
        let label = GroupLabel(kind: .verse, number: 1)
        let song = fixture.presentation(420, groups: [SlideGroup(id: fixedID(424), label: label, slides: slides)])
        let plan = ServicePlan(
            id: fixedID(300), title: "Chúa Nhật", date: "2026-12-06",
            items: [
                .presentation(PlanPresentationItem(id: fixedID(425), presentationID: song.id)),
                .note(PlanNoteItem(id: fixedID(426), text: "Ghi chú")),
            ])
        let fonts = PreflightContent.fonts(plan: plan, provider: fixture.provider)
        let vietnam = fonts.first { $0.family == "Be Vietnam Pro" }
        #expect(vietnam?.itemIDs == [fixedID(425)])
        #expect(fonts.contains { $0.family.lowercased() == "system" } == false)
    }

    @Test("Gộp báo cáo Máy vào báo cáo Nội dung: bỏ trùng, sắp lại theo mức nặng")
    func merging() {
        let content = PreflightReport(
            findings: [PreflightFinding(kind: .overPlannedTime, severity: .info, subject: "10:42")],
            checkedAt: Date(timeIntervalSince1970: 1), itemCount: 5)
        let machine = PreflightReport(
            findings: [
                PreflightFinding(kind: .audioDeviceMissing, severity: .blocking, subject: "Wing"),
                PreflightFinding(kind: .overPlannedTime, severity: .info, subject: "10:42"),
            ],
            checkedAt: Date(timeIntervalSince1970: 2), itemCount: 0)
        let merged = content.merging(machine, itemOrder: [:])
        #expect(merged.findings.map(\.kind) == [.audioDeviceMissing, .overPlannedTime])
        #expect(merged.checkedAt == content.checkedAt)
        #expect(merged.itemCount == 5)
    }

    @Test("Thời hạn từng tệp: xong trước hạn trả kết quả; treo không nhận huỷ thì trả nil đúng hạn")
    func deadline() async {
        // Thread Sanitizer chậm 5 đến 15 lần và bể luồng bị test khác chiếm: nhân mọi hạn với hệ số thời gian
        // (docs/nhat-ky-loi-ci.md CI-14). Chạy thường hệ số là 1, giữ nguyên số cũ.
        let factor = CorpusBudget.timeFactor
        // Việc nhanh trả ngay, nên hạn rộng không làm test chậm; hạn 5 giây từng thua khi bể luồng bị chiếm cả
        // bước test (CI-14, PR 445: test chạy 98 giây).
        let quick = await Preflight.withDeadline(.seconds(60 * factor)) { 42 }
        #expect(quick == 42)
        let clock = ContinuousClock()
        let start = clock.now
        let hung: Int? = await Preflight.withDeadline(.milliseconds(100)) {
            // Kẹt một giây (nhân hệ số), không nhận huỷ (như một bộ giải mã treo).
            usleep(UInt32(1_000_000 * factor))
            return 1
        }
        // `nil` chứng minh hạn (đồng hồ Dispatch) thắng trước khi việc treo trả 1. Thời gian đo được còn gồm cả lúc
        // chờ bể luồng hợp tác gọi lại test này, mà các test khác chạy song song có thể giữ vài giây trên máy CI
        // (CI-14: đo 3,13 giây dù hạn bắn ở 0,1 giây). Nên chỉ chặn trường hợp treo hẳn.
        #expect(hung == nil)
        #expect(clock.now - start < .seconds(30 * factor))
    }
}
