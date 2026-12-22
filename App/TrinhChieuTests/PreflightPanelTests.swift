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

    @Test("TD.8 PR 3: chữ tràn ghi số trang, màn dưới 50 Hz, ứng dụng chiếm CPU")
    func pr3Lines() {
        let overflow = PreflightFinding(
            kind: .textOverflow, severity: .shouldFix, planItemID: UUID(), subject: "Chúa Là Đá\u{1F}3")
        #expect(PreflightText.subLine(overflow, itemNumber: 4) == "Chúa Là Đá · trang 3 · mục 4")
        let refresh = PreflightFinding(
            kind: .outputLowRefresh, severity: .shouldFix, subject: "Đầu ra chính\u{1F}LED\u{1F}30")
        let group = PreflightGroup(kind: .outputLowRefresh, severity: .shouldFix, findings: [refresh])
        #expect(PreflightText.lines(for: group).title == "Màn “LED” chạy 30 Hz")
        #expect(PreflightText.groupAction(.outputLowRefresh) == .openOutputSettings)
        let busy = PreflightFinding(kind: .busyCPU, severity: .info, subject: "Xcode\u{1F}130")
        let busyGroup = PreflightGroup(kind: .busyCPU, severity: .info, findings: [busy])
        #expect(PreflightText.lines(for: busyGroup).title == "“Xcode” đang dùng 130% CPU")
    }

    @Test("Phòng phụ (TM.18): một dòng hiện thẳng, nhiều dòng mỗi kết quả một hàng, hai phòng thì ghi tên")
    func farRoomLines() {
        func group(_ rows: [PreflightExternalFinding]) -> PreflightGroup {
            PreflightGroup(kind: .farRoom, severity: .info, findings: rows.map { $0.finding(.farRoom) })
        }
        let clock = PreflightExternalFinding(
            source: "Phòng A", order: 2, title: "Đồng hồ", detail: "Lệch.", severity: .info)
        let awake = PreflightExternalFinding(
            source: "Phòng A", order: 10, title: "Chống ngủ", detail: "Có thể ngủ.", severity: .shouldFix)
        let other = PreflightExternalFinding(
            source: "Phòng B", order: 0, title: "Đang nối", detail: "Chưa nối.", severity: .blocking)
        let one = PreflightText.lines(for: group([clock]))
        #expect(one.title == "Phòng phụ “Phòng A”: Đồng hồ")
        #expect(one.detail == "Lệch.")
        let two = PreflightText.lines(for: group([clock, awake]))
        #expect(two.title == "Phòng phụ “Phòng A”: 2 điểm cần xem")
        #expect(two.detail == "Đồng hồ: Lệch.\nChống ngủ: Có thể ngủ.")
        let rooms = PreflightText.lines(for: group([other, clock]))
        #expect(rooms.title == "Phòng phụ: 2 điểm cần xem")
        #expect(rooms.detail == "Phòng B · Đang nối: Chưa nối.\nPhòng A · Đồng hồ: Lệch.")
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
