import Foundation
import Testing

@testable import CoreModel

/// Thư viện mẫu kèm tệp media thật trên đĩa và một chương trình sạch (TD.8).
@MainActor final class PreflightFixture {
    let library = SampleLibrary()
    let directory: URL
    let video: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("PreflightTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        video = directory.appendingPathComponent("video.mp4")
        try Data(repeating: 7, count: 64).write(to: video)
        library.provider.mediaURLs[library.media] = video
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    var provider: InMemoryContentProvider { library.provider }

    /// Chương trình sạch: tiêu đề, bài hát, Kinh Thánh, video, ghi chú.
    func cleanItems() -> [ServicePlanItem] {
        [
            .header(PlanHeaderItem(id: fixedID(301), title: "Thờ phượng")),
            .presentation(PlanPresentationItem(id: fixedID(302), presentationID: library.song.id)),
            .scripture(PlanScriptureItem(id: fixedID(303), reference: "Giăng 3:16", translation: "vi1925")),
            .media(PlanMediaItem(id: fixedID(304), mediaID: library.media)),
            .note(PlanNoteItem(id: fixedID(305), text: "Mời Hội Thánh đứng")),
        ]
    }

    func plan(_ extra: [ServicePlanItem] = [], start: String? = nil) -> ServicePlan {
        ServicePlan(
            id: fixedID(300), title: "Chúa Nhật", date: "2026-12-06", plannedStart: start,
            items: cleanItems() + extra)
    }

    func report(
        _ extra: [ServicePlanItem] = [], looks: [OutputTarget: UUID] = [:], start: String? = nil,
        end: String? = nil, preflight: Preflight = Preflight()
    ) async -> PreflightReport {
        await preflight.run(
            plan: plan(extra, start: start), provider: provider, looks: looks, translations: ["vi1925"],
            plannedEnd: end, now: Date(timeIntervalSince1970: 1_800_000_000))
    }

    func presentation(_ number: Int, groups: [SlideGroup]) -> Presentation {
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let presentation = Presentation(
            id: fixedID(number), kind: .generic, title: "Bài \(number)", createdAt: created, modifiedAt: created,
            groups: groups)
        provider.presentations[presentation.id] = presentation
        return presentation
    }
}

/// Đếm số lần hỏi và số lần trả lời của ổ giả treo (test R4).
final class HungVolumeLog: @unchecked Sendable {
    private let lock = NSLock()
    private var asks = 0
    private var answers = 0

    func asked() { lock.withLock { asks += 1 } }
    func answer() { lock.withLock { answers += 1 } }
    var counts: (asked: Int, answered: Int) { lock.withLock { (asks, answers) } }
}

/// Phép kiểm treo mãi, không nhận huỷ.
/// Đồng hồ hẹn giờ giả cho `Preflight`: mỗi lần chờ treo tới khi test gọi ``fireAll()`` hoặc tác vụ bị huỷ (phép kiểm
/// xong trước hạn thì đồng hồ của nó bị huỷ).
final class ManualSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var registered = 0
    private var pending: [Int: CheckedContinuation<Void, Never>] = [:]
    private var cancelled: Set<Int> = []
    private var waiters: [(registered: Int, active: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func sleep(_ duration: Duration) async {
        let id = locked {
            registered += 1
            return registered
        }
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let resumeNow = locked {
                    if cancelled.contains(id) {
                        return true
                    }
                    pending[id] = continuation
                    return false
                }
                if resumeNow {
                    continuation.resume()
                }
                notify()
            }
        } onCancel: {
            let continuation = locked {
                cancelled.insert(id)
                return pending.removeValue(forKey: id)
            }
            continuation?.resume()
            notify()
        }
    }

    /// Chờ tới khi đã có `registered` lần chờ và còn đúng `active` lần chưa xong.
    func wait(registered: Int, active: Int) async {
        await withCheckedContinuation { continuation in
            locked {
                waiters.append((registered, active, continuation))
            }
            notify()
        }
    }

    /// Cho mọi lần chờ còn treo hết hạn ngay.
    func fireAll() {
        let all = locked {
            let values = Array(pending.values)
            pending.removeAll()
            return values
        }
        for continuation in all {
            continuation.resume()
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private func notify() {
        let ready = locked {
            // Lần chờ chưa huỷ đều đã treo (không còn lần nào đang trên đường vào), đúng `active` lần.
            let settled = registered - cancelled.count == pending.count
            let isReady = { (waiter: (registered: Int, active: Int, continuation: CheckedContinuation<Void, Never>)) in
                settled && waiter.registered <= self.registered && waiter.active == self.pending.count
            }
            let matched = waiters.filter(isReady)
            waiters.removeAll(where: isReady)
            return matched.map(\.continuation)
        }
        for continuation in ready {
            continuation.resume()
        }
    }
}

struct HangingCheck: PreflightCheck {
    let name = "hang"
    static let parked = ParkedContinuations()

    func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        await withCheckedContinuation { continuation in
            Self.parked.keep(continuation)
        }
        return []
    }
}

/// Giữ các continuation không bao giờ tiếp tục, để chúng không bị giải phóng (tránh cảnh báo rò).
final class ParkedContinuations: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [CheckedContinuation<Void, Never>] = []

    func keep(_ continuation: CheckedContinuation<Void, Never>) {
        lock.lock()
        items.append(continuation)
        lock.unlock()
    }
}

struct ThrowingCheck: PreflightCheck {
    struct Failure: Error {}
    let name = "throw"

    func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        throw Failure()
    }
}

@MainActor @Suite("Kiểm tra trước buổi nhóm (TD.8)")
struct PreflightTests {
    func kinds(_ report: PreflightReport) -> [PreflightFinding.Kind] {
        report.findings.map(\.kind)
    }

    @Test("Chương trình sạch: báo cáo rỗng")
    func cleanPlan() async throws {
        let fixture = try PreflightFixture()
        let report = await fixture.report()
        #expect(report.findings.isEmpty, "\(report.findings)")
        #expect(report.worst == nil && report.itemCount == 5)
    }

    @Test("Bài bị xoá: một dòng Chặn, trỏ đúng mục")
    func missingDocument() async throws {
        let fixture = try PreflightFixture()
        let item = ServicePlanItem.presentation(PlanPresentationItem(id: fixedID(310), presentationID: fixedID(999)))
        let report = await fixture.report([item])
        #expect(kinds(report) == [.missingDocument])
        #expect(report.findings.first?.planItemID == fixedID(310))
        #expect(report.worst == .blocking)
    }

    @Test("Media không có trong thư viện, kể cả nhạc của mục")
    func missingMedia() async throws {
        let fixture = try PreflightFixture()
        let audio = PlanItemAudio(mediaID: "888888888888", autoPlay: true, loop: false)
        let item = ServicePlanItem.presentation(
            PlanPresentationItem(id: fixedID(310), presentationID: fixture.library.song.id, audio: audio))
        let report = await fixture.report([item])
        #expect(kinds(report) == [.missingMedia])
        #expect(report.findings.first?.subject == "888888888888")
    }

    @Test("Tệp media thiếu hoặc 0 byte (ổ NAS chưa gắn)")
    func missingMediaFile() async throws {
        let fixture = try PreflightFixture()
        let empty = fixture.directory.appendingPathComponent("rong.mp4")
        try Data().write(to: empty)
        fixture.provider.mediaURLs["777777777777"] = empty
        fixture.provider.mediaURLs["666666666666"] = fixture.directory.appendingPathComponent("mat.mp4")
        let report = await fixture.report([
            .media(PlanMediaItem(id: fixedID(310), mediaID: "777777777777")),
            .media(PlanMediaItem(id: fixedID(311), mediaID: "666666666666")),
        ])
        #expect(kinds(report) == [.missingMediaFile, .missingMediaFile])
        let lost = fixture.directory.appendingPathComponent("mat.mp4")
        #expect(report.findings.map(\.subject) == [empty.path, lost.path])
        #expect(report.grouped().count == 1)
    }

    @Test("Dò lỗi R4: ổ NAS không trả lời thì phép kiểm tệp vẫn xong trong thời hạn, mọi tệp trên ổ đó báo thiếu")
    func hangingVolumeFinishes() async throws {
        let fixture = try PreflightFixture()
        let hung = (0..<5).map { URL(fileURLWithPath: "/Volumes/NAS-treo/clip-\($0).mp4") }
        var items: [ServicePlanItem] = []
        for (index, url) in hung.enumerated() {
            let id = MediaID("55555555555\(index)")
            fixture.provider.mediaURLs[id] = url
            items.append(.media(PlanMediaItem(id: fixedID(320 + index), mediaID: id)))
        }
        // Ổ treo chỉ trả lời khi test cho phép (sau khi đã có báo cáo). Không đo đồng hồ: dưới tải của cả bộ test, bể
        // luồng async bị các test khác chiếm làm phép kiểm bắt đầu trễ 20 giây trở lên trên máy 2 nhân (đã đo 26/12,
        // CI-51), dù mã không chờ ổ. Điều cần kiểm là báo cáo ra trước khi ổ trả lời và đọc ổ treo đúng một lần.
        let release = DispatchSemaphore(value: 0)
        let answered = HungVolumeLog()
        let check = MediaFileCheck(timeout: 0.2) { url in
            if url.path.hasPrefix("/Volumes/NAS-treo") {
                answered.asked()
                release.wait()
                answered.answer()
            }
            return MediaFileCheck.fileSize(url)
        }
        let report = await fixture.report(items, preflight: Preflight(checks: [check], perCheckTimeout: .seconds(300)))
        #expect(answered.counts.asked == 1)
        #expect(answered.counts.answered == 0)
        #expect(report.findings.filter { $0.kind == .missingMediaFile }.map(\.subject) == hung.map(\.path))
        release.signal()
    }

    @Test("Dò lỗi R6: nền ảnh, video của mẫu trình bày được đưa vào kiểm tệp")
    func themeBackgroundChecked() async throws {
        let fixture = try PreflightFixture()
        var theme = fixture.provider.defaultTheme
        theme.id = fixedID(889)
        theme.background = .media("444444444444")
        fixture.provider.themes[theme.id] = theme
        fixture.provider.mediaURLs["444444444444"] = fixture.directory.appendingPathComponent("nen-mat.mp4")
        let item = ServicePlanItem.presentation(
            PlanPresentationItem(id: fixedID(330), presentationID: fixture.library.song.id, themeID: theme.id))
        let report = await fixture.report([item])
        #expect(kinds(report) == [.missingMediaFile])
    }

    @Test("Hai tệp thiếu cùng tên ở hai thư mục trong một mục: hai điểm cần xem")
    func missingFilesWithSameName() async throws {
        let fixture = try PreflightFixture()
        let first = fixture.directory.appendingPathComponent("a/intro.mp4")
        let second = fixture.directory.appendingPathComponent("b/intro.mp4")
        fixture.provider.mediaURLs["777777777777"] = first
        fixture.provider.mediaURLs["666666666666"] = second
        let audio = PlanItemAudio(mediaID: "666666666666")
        let report = await fixture.report([
            .media(PlanMediaItem(id: fixedID(310), mediaID: "777777777777", audio: audio))
        ])
        #expect(report.findings.map(\.subject) == [first.path, second.path])
    }

    @Test("Kinh Thánh: bản dịch chưa nhập; địa chỉ không phân giải được")
    func scripture() async throws {
        let fixture = try PreflightFixture()
        let report = await fixture.report([
            .scripture(PlanScriptureItem(id: fixedID(310), reference: "John 3:16", translation: "kjv")),
            .scripture(PlanScriptureItem(id: fixedID(311), reference: "Giăng 99:1", translation: "vi1925")),
        ])
        #expect(kinds(report) == [.missingTranslation, .unresolvedReference])
        #expect(report.findings.map(\.subject) == ["kjv", "Giăng 99:1"])
    }

    @Test("Bài không có trang; trang có ô chữ rỗng toàn bộ")
    func emptyContent() async throws {
        let fixture = try PreflightFixture()
        let empty = fixture.presentation(400, groups: [])
        let blank = Slide(id: fixedID(411), elements: [.text(TextElement(slot: .body, text: "  \n"))])
        let label = GroupLabel(kind: .verse, number: 1)
        let withBlank = fixture.presentation(401, groups: [SlideGroup(id: fixedID(410), label: label, slides: [blank])])
        let report = await fixture.report([
            .presentation(PlanPresentationItem(id: fixedID(310), presentationID: empty.id)),
            .presentation(PlanPresentationItem(id: fixedID(311), presentationID: withBlank.id)),
        ])
        #expect(kinds(report) == [.emptyPresentation, .emptyTextBox])
        #expect(report.worst == .shouldFix)
    }

    @Test("Mẫu, Cảnh đầu ra không còn")
    func missingThemeAndLook() async throws {
        let fixture = try PreflightFixture()
        let item = PlanPresentationItem(
            id: fixedID(310), presentationID: fixture.library.song.id, themeID: fixedID(888))
        let builtIn = OutputLook.builtIns(canvas: .fullHD)[0].id
        let report = await fixture.report(
            [.presentation(item)], looks: [.program: fixedID(777), .broadcast: builtIn])
        #expect(kinds(report) == [.missingTheme, .missingLook])
        #expect(report.findings.last?.planItemID == nil)
    }

    @Test("Cảnh đầu ra tự tạo có vùng Nguồn vào mà máy không có: Nên sửa; bố cục dựng sẵn không tính")
    func missingInputSource() async throws {
        let fixture = try PreflightFixture()
        let lost = InputSourceID("capture-mat")
        let regions = [
            LookRegion(component: .input(lost)), LookRegion(component: .input(.zoomWindow)),
            LookRegion(component: .input(lost), frame: UnitRect(x: 0, y: 0, width: 0.5, height: 1)),
            LookRegion(component: .slide),
        ]
        let look = OutputLook(id: fixedID(760), name: "Hai nguồn", canvasSize: .fullHD, regions: regions)
        fixture.provider.looks[look.id] = look
        fixture.provider.inputs[.zoomWindow] = InputRef(id: .zoomWindow)
        let builtIn = OutputLook.builtIns(canvas: .fullHD)[0].id
        let report = await fixture.report(looks: [.program: look.id, .broadcast: look.id, .stage: builtIn])
        #expect(kinds(report) == [.missingInput, .missingInput])
        // Mỗi đầu ra một dòng, mang tên Cảnh để bảng chỉ đúng chỗ (Phuoc 31/12).
        let subjects = Set(report.findings.map(\.subject))
        for target in [OutputTarget.program, .broadcast] {
            let expected = PreflightContent.MissingInput(
                target: target, lookID: look.id, lookName: "Hai nguồn", inputID: lost, regionID: regions[0].id)
            #expect(subjects.contains(expected.subject))
        }
        #expect(report.findings.allSatisfy { $0.severity == .shouldFix })
        // Nguồn Zoom chưa có hình (Zoom chưa mở) không phải nguồn thiếu (Mac Studio thử PR 687).
        fixture.provider.inputs.removeValue(forKey: .zoomWindow)
        #expect(await fixture.report(looks: [.program: look.id]).findings.count == 1)
        #expect(await fixture.report(looks: [.program: builtIn]).findings.isEmpty)
    }

    @Test("Ô Nguồn vào đang ẩn trong Cảnh không cần nguồn có trên máy")
    func hiddenInputRegionIgnored() async throws {
        let fixture = try PreflightFixture()
        var hidden = LookRegion(component: .input(.mainCamera))
        hidden.visible = false
        let look = OutputLook(
            id: fixedID(761), name: "Camera ẩn", canvasSize: .fullHD, regions: [hidden, LookRegion(component: .slide)])
        fixture.provider.looks[look.id] = look
        #expect(await fixture.report(looks: [.broadcast: look.id]).findings.isEmpty)
    }

    @Test("Kết quả đầy đủ lấy phần Nội dung mới, giữ dòng nhóm Máy")
    func replacingContentKeepsMachineFindings() {
        let old = PreflightReport(
            findings: [
                PreflightFinding(kind: .missingInput, severity: .shouldFix, subject: "cu"),
                PreflightFinding(kind: .backupMissing, severity: .shouldFix, subject: "Chưa có bản nào"),
                PreflightFinding(kind: .outputUnattached, severity: .blocking, subject: "LED"),
            ], checkedAt: Date(timeIntervalSince1970: 0), itemCount: 3)
        let fresh = PreflightReport(
            findings: [PreflightFinding(kind: .emptyPresentation, severity: .shouldFix, subject: "Bài")],
            checkedAt: Date(timeIntervalSince1970: 60), itemCount: 4)
        let merged = old.replacingContent(with: fresh)
        #expect(merged.findings.map(\.kind) == [.outputUnattached, .backupMissing, .emptyPresentation])
        #expect(merged.checkedAt == fresh.checkedAt)
        #expect(merged.itemCount == 4)
        #expect(PreflightFinding.Kind.lightingOff.isContent)
        #expect(!PreflightFinding.Kind.backupMissing.isContent)
    }

    @Test("Thời lượng dự kiến vượt giờ kết thúc: Biết thôi, kèm giờ kết thúc tính được")
    func overPlannedTime() async throws {
        let fixture = try PreflightFixture()
        let long = ServicePlanItem.note(PlanNoteItem(id: fixedID(310), text: "Giảng", plannedDuration: 5_400))
        let over = await fixture.report([long], start: "09:00", end: "10:00")
        #expect(kinds(over) == [.overPlannedTime])
        #expect(over.findings.first?.subject == "10:30")
        #expect(await fixture.report([long], start: "09:00", end: "11:00").findings.isEmpty)
        #expect(await fixture.report([long], start: "9h", end: "10:00").findings.isEmpty)
        #expect(await fixture.report([long], start: "23:00", end: "00:15").kinds == [.overPlannedTime])
    }

    @Test("Vòng trước giờ nhóm chưa có giờ bắt đầu: Nên sửa, gắn mục; có giờ thì im")
    func loopWithoutPlannedStart() async throws {
        let fixture = try PreflightFixture()
        let loop = ServicePlanItem.presentation(
            PlanPresentationItem(id: fixedID(320), presentationID: fixture.library.song.id, atPlannedStart: .wait))
        let missing = await fixture.report([loop])
        #expect(kinds(missing) == [.loopWithoutPlannedStart])
        #expect(missing.findings.first?.severity == .shouldFix)
        #expect(missing.findings.first?.planItemID == fixedID(320))
        #expect(await fixture.report([loop], start: "09:00").findings.isEmpty)
        #expect(await fixture.report([loop], start: "9h").kinds == [.loopWithoutPlannedStart])
        #expect(await fixture.report([]).findings.isEmpty)
    }

    @Test("Phép kiểm treo vô hạn và phép kiểm ném lỗi: mỗi cái một dòng, báo cáo vẫn đủ, đúng hạn")
    func isolatesFailingChecks() async throws {
        let fixture = try PreflightFixture()
        let checks: [any PreflightCheck] = Preflight.contentChecks + [HangingCheck(), ThrowingCheck()]
        let sleeper = ManualSleeper()
        var preflight = Preflight(checks: checks, perCheckTimeout: .milliseconds(300))
        preflight.sleep = { await sleeper.sleep($0) }
        let item = ServicePlanItem.presentation(PlanPresentationItem(id: fixedID(310), presentationID: fixedID(999)))
        let content = PreflightContent.capture(
            plan: fixture.plan([item]), provider: fixture.provider, translations: ["vi1925"])
        let configured = preflight
        let running = Task.detached { await configured.run(content, now: Date()) }
        // Đúng hạn theo đồng hồ giả, không theo thời gian tường: mọi phép kiểm đã hẹn giờ, mọi phép xong (kể cả phép
        // ném lỗi) đã huỷ đồng hồ của mình, chỉ còn đồng hồ của phép treo. Cho nó hết hạn thì báo cáo phải về.
        await sleeper.wait(registered: checks.count, active: 1)
        sleeper.fireAll()
        let report = await running.value
        #expect(kinds(report) == [.missingDocument, .checkIncomplete, .checkIncomplete])
        #expect(Set(report.findings.dropFirst().map(\.subject)) == ["hang", "throw"])
    }

    @Test("Sắp xếp: mức nặng trước, rồi theo thứ tự mục; gộp theo loại")
    func ordering() async throws {
        let fixture = try PreflightFixture()
        let empty = fixture.presentation(400, groups: [])
        let report = await fixture.report(
            [
                .presentation(PlanPresentationItem(id: fixedID(310), presentationID: empty.id)),
                .presentation(PlanPresentationItem(id: fixedID(311), presentationID: fixedID(998))),
                .media(PlanMediaItem(id: fixedID(312), mediaID: "555555555555")),
                .presentation(PlanPresentationItem(id: fixedID(313), presentationID: fixedID(997))),
            ], looks: [.program: fixedID(777)])
        let expected: [PreflightFinding.Kind] = [
            .missingDocument, .missingMedia, .missingDocument, .emptyPresentation, .missingLook,
        ]
        #expect(kinds(report) == expected)
        let groups = report.grouped()
        #expect(groups.map(\.kind) == [.missingDocument, .missingMedia, .emptyPresentation, .missingLook])
        #expect(groups.first?.findings.count == 2)
        #expect(groups.map(\.severity) == [.blocking, .blocking, .shouldFix, .shouldFix])
    }

    @Test("Khứ hồi JSON; id ổn định qua hai lần chạy")
    func codingAndStableIDs() async throws {
        let fixture = try PreflightFixture()
        let extra: [ServicePlanItem] = [
            .presentation(PlanPresentationItem(id: fixedID(310), presentationID: fixedID(999))),
            .media(PlanMediaItem(id: fixedID(311), mediaID: "555555555555")),
        ]
        let first = await fixture.report(extra)
        let second = await fixture.report(extra)
        #expect(first.findings.map(\.id) == second.findings.map(\.id))
        let data = try JSONEncoder().encode(first)
        #expect(try JSONDecoder().decode(PreflightReport.self, from: data) == first)
    }

    @Test("Chương trình chưa lưu vào thư viện: tra thẳng theo nội dung mục")
    func unsavedPlan() async throws {
        let fixture = try PreflightFixture()
        let plan = ServicePlan(title: "Nháp", date: "2026-12-06", items: fixture.cleanItems())
        let report = await Preflight().run(
            plan: plan, provider: fixture.provider, translations: ["vi1925"], now: Date())
        #expect(report.findings.isEmpty, "\(report.findings)")
    }

    @Test("Bản đang soạn khác bản đã lưu: kiểm bản đang soạn")
    func editedPlanIsChecked() async throws {
        let fixture = try PreflightFixture()
        fixture.provider.plans[fixedID(300)] = fixture.plan()
        // Bản đã lưu trỏ tới bài hát có trang; bản đang soạn đổi mục đó sang một bài không có trang nào.
        let empty = fixture.presentation(400, groups: [])
        var edited = fixture.plan()
        edited.items[1] = .presentation(PlanPresentationItem(id: fixedID(302), presentationID: empty.id))
        let report = await Preflight().run(
            plan: edited, provider: fixture.provider, translations: ["vi1925"], now: Date())
        #expect(report.findings.map(\.kind) == [.emptyPresentation])
        // Bản đang kiểm đúng là bản đã lưu: vẫn sạch.
        let saved = await Preflight().run(
            plan: fixture.plan(), provider: fixture.provider, translations: ["vi1925"], now: Date())
        #expect(saved.findings.isEmpty, "\(saved.findings)")
    }

    @Test("Chương trình sinh ngẫu nhiên: không sập, kết quả đã sắp, id không trùng")
    func randomPlans() async throws {
        let fixture = try PreflightFixture()
        var rng = FuzzRandom(seed: 8_008)
        let medias: [MediaID] = [fixture.library.media, "555555555555", "abc"]
        let presentations = [fixture.library.song.id, fixture.library.short.id, fixedID(999)]
        let references = ["Giăng 3:16", "", "Giăng 99:1", "\u{0}"]
        for round in 0..<200 {
            var items: [ServicePlanItem] = []
            for index in 0..<Int.random(in: 0...12, using: &rng) {
                let id = fixedID(10_000 + round * 100 + index)
                let duration: Double? = rng.pick([nil, 0, -5, 600, .infinity, .nan, 1e300])
                switch Int.random(in: 0..<5, using: &rng) {
                case 0:
                    items.append(.header(PlanHeaderItem(id: id, title: "", plannedDuration: duration)))
                case 1:
                    let audioID = rng.pick(medias)
                    let audio = rng.chance(30) ? PlanItemAudio(mediaID: audioID, autoPlay: true, loop: true) : nil
                    let themeID = rng.chance(20) ? fixedID(888) : nil
                    items.append(
                        .presentation(
                            PlanPresentationItem(
                                id: id, presentationID: rng.pick(presentations), themeID: themeID,
                                plannedDuration: duration, audio: audio)))
                case 2:
                    let translation = rng.pick(["vi1925", "kjv", ""])
                    items.append(
                        .scripture(
                            PlanScriptureItem(
                                id: id, reference: rng.pick(references), translation: translation,
                                plannedDuration: duration)))
                case 3:
                    items.append(.media(PlanMediaItem(id: id, mediaID: rng.pick(medias), plannedDuration: duration)))
                default:
                    items.append(.note(PlanNoteItem(id: id, text: "", plannedDuration: duration)))
                }
            }
            let start = rng.pick([nil, "09:00", "25:99", "23:59", ":"])
            let plan = ServicePlan(title: "Ngẫu nhiên", date: "", plannedStart: start, items: items)
            let report = await Preflight().run(
                plan: plan, provider: fixture.provider, translations: rng.chance(50) ? ["vi1925"] : nil,
                plannedEnd: rng.pick([nil, "10:00", "00:00", "x"]), now: Date())
            let ids = report.findings.map(\.id)
            #expect(Set(ids).count == ids.count)
            #expect(report.findings == PreflightReport.sorted(report.findings, itemOrder: report.itemOrder(plan)))
            #expect(!report.findings.contains { $0.kind == .checkIncomplete })
        }
    }
}

extension PreflightReport {
    var kinds: [PreflightFinding.Kind] { findings.map(\.kind) }

    func itemOrder(_ plan: ServicePlan) -> [UUID: Int] {
        Dictionary(plan.items.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
}
