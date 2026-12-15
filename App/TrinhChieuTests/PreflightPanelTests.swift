import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Kiểm tra trước buổi nhóm trên Mac (TD.8 PR 2)")
@MainActor
struct PreflightPanelTests {
    @Test("Mọi loại điểm đều có câu tiếng Việt và biểu tượng")
    func everyKindHasText() {
        for kind in PreflightFinding.Kind.allCases {
            let group = PreflightGroup(
                kind: kind, severity: .info,
                findings: [PreflightFinding(kind: kind, severity: .info, subject: "Đầu ra chính\u{1F}HDMI 2")])
            let lines = PreflightText.lines(for: group)
            #expect(!lines.title.isEmpty && !lines.detail.isEmpty, "\(kind)")
            #expect(!PreflightText.icon(kind).isEmpty)
        }
    }

    @Test("Đầu ra chưa gắn: tách tên đầu ra và tên màn; dòng con hiện tên tệp và số mục")
    func outputAndSubLine() {
        let subject = "Đầu ra chính\u{1F}HDMI 2"
        let finding = PreflightFinding(kind: .outputUnattached, severity: .blocking, subject: subject)
        let group = PreflightGroup(kind: .outputUnattached, severity: .blocking, findings: [finding])
        #expect(PreflightText.lines(for: group).title == "Màn “HDMI 2” chưa gắn")
        let file = PreflightFinding(
            kind: .missingMediaFile, severity: .blocking, planItemID: UUID(), subject: "/Volumes/NAS/Clip Báp-têm.mp4")
        #expect(PreflightText.subLine(file, itemNumber: 6) == "Clip Báp-têm.mp4 · mục 6")
    }

    @Test("Chưa mở chương trình: đèn rỗng, bấm Kiểm tra không làm gì")
    func noPlan() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        #expect(environment.preflight.lampState(for: nil).checked == false)
        environment.preflight.runFull(environment)
        #expect(environment.preflight.phase == .idle)
        #expect(environment.preflight.isPanelShown == false)
        #expect(environment.isScreenBusy == false)
    }

    @Test("Giải mã thử: tệp văn bản đổi đuôi .mp4 báo không giải mã được, không treo")
    func corruptVideo() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("preflight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fake = directory.appendingPathComponent("hong.mp4")
        try Data("không phải video".utf8).write(to: fake)
        #expect(await MediaDecodeCheck.probe(fake) == .failed)
        let image = directory.appendingPathComponent("hong.png")
        try Data("không phải ảnh".utf8).write(to: image)
        #expect(await MediaDecodeCheck.probe(image) == .failed)
    }
}
