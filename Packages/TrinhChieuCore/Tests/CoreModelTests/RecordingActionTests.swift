import Foundation
import Testing

@testable import CoreModel

@MainActor @Suite("TG.2: bắt đầu, dừng ghi hình theo mục")
struct RecordingActionTests {
    // MARK: - Định dạng tệp

    @Test("Hai hành động khứ hồi JSON; trần thiếu, sai kiểu là mặc định, ngoài khoảng thì kẹp")
    func coding() throws {
        let actions: [SlideAction] = [.startRecording(maxMinutes: 150), .stopRecording]
        let data = try JSONEncoder().encode(actions)
        #expect(try JSONDecoder().decode([SlideAction].self, from: data) == actions)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""maxMinutes":150"#) && text.contains(#""type":"stopRecording""#))

        func decode(_ json: String) throws -> SlideAction {
            try JSONDecoder().decode(SlideAction.self, from: Data(json.utf8))
        }
        #expect(try decode(#"{"type":"startRecording"}"#) == .startRecording(maxMinutes: 180))
        #expect(try decode(#"{"type":"startRecording","maxMinutes":"x"}"#) == .startRecording(maxMinutes: 180))
        #expect(try decode(#"{"type":"startRecording","maxMinutes":2}"#).validated == .startRecording(maxMinutes: 10))
        #expect(
            try decode(#"{"type":"startRecording","maxMinutes":9999}"#).validated == .startRecording(maxMinutes: 480))
        #expect(SlideAction.stopRecording.validated == .stopRecording)
        #expect(SlideAction.startRecording(maxMinutes: 1).command() == nil)
    }

    @Test("Tệp có hành động ghi hình: bản đọc khoan dung giữ phần còn lại khi gặp loại lạ")
    func lossyNeighbours() throws {
        let json = #"[{"type":"startRecording","maxMinutes":120},{"type":"future"},{"type":"stopRecording"}]"#
        let decoded = try JSONDecoder().decode([LossyAction].self, from: Data(json.utf8)).compactMap(\.value)
        #expect(decoded == [.startRecording(maxMinutes: 120), .stopRecording])
    }

    @Test("Dùng được ở trang, mục và Thao tác nhanh; không vào khoá trả lại khi rời mục")
    func normalized() {
        let actions: [SlideAction] = [.startRecording(maxMinutes: 90), .stopRecording]
        #expect(SlideAction.normalizedForSlide(actions).actions == actions)
        #expect(SlideAction.normalizedForItem(actions).actions == actions)
        #expect(actions.allSatisfy { $0.restoreKeys(macro: { _ in nil }).isEmpty })
        #expect(actions.map(\.recordingMark) == [true, false])
        #expect(SlideAction.setMediaMuted(true).recordingMark == nil)
    }

    @Test("Sửa trần phút ở danh sách hành động: kẹp khoảng nhận, hành động khác giữ nguyên")
    func editMinutes() {
        var actions: [SlideAction] = [.stopRecording, .startRecording(maxMinutes: 180)]
        ItemActionsEditing.setRecordingMinutes(90, at: 1, in: &actions)
        #expect(actions[1] == .startRecording(maxMinutes: 90))
        ItemActionsEditing.setRecordingMinutes(5, at: 1, in: &actions)
        #expect(actions[1] == .startRecording(maxMinutes: 10))
        ItemActionsEditing.setRecordingMinutes(90, at: 0, in: &actions)
        ItemActionsEditing.setRecordingMinutes(90, at: 7, in: &actions)
        #expect(actions[0] == .stopRecording)
    }

    // MARK: - Bộ điều khiển

    @Test("Vào mục gọi nơi nhận kèm trần đã kẹp và mã mục; Dừng gọi nơi nhận; trạng thái không đổi")
    func controllerCallsSink() {
        let world = ItemWorld(a: [.startRecording(maxMinutes: 5)], b: [.stopRecording])
        let sink = CapturingRecordingActionSink()
        world.controller.recordingSink = sink
        world.enter(world.itemA)
        world.enter(world.itemB)
        #expect(sink.calls == [.start(maxMinutes: 10, itemID: world.itemA), .stop])
        #expect(world.state.failedActions.isEmpty)
    }

    @Test("Tập dượt, xem trước, công tắc hành động tắt, chưa nối nơi nhận: không ghi, không báo lỗi")
    func controllerSkips() {
        let world = ItemWorld(a: [.startRecording(maxMinutes: 60)], macroSteps: [.stopRecording])
        let sink = CapturingRecordingActionSink()
        world.controller.recordingSink = sink
        world.enter(world.itemA, runActions: false)
        world.controller.send(.setRehearsal(true))
        world.enter(world.itemA)
        world.controller.send(.runMacro(world.macroID))
        #expect(sink.calls.isEmpty)
        world.controller.send(.setRehearsal(false))
        world.controller.send(.runMacro(world.macroID))
        #expect(sink.calls == [.stop])

        let detached = ItemWorld(a: [.startRecording(maxMinutes: 60)])
        detached.enter(detached.itemA)
        #expect(detached.state.failedActions.isEmpty)
    }

    // MARK: - Bộ canh

    @Test("Bắt đầu khi đang ghi không mở tệp mới; Dừng không dừng bản ghi bấm tay")
    func guardOwnership() {
        var guardian = RecordingActionGuard()
        let r1 = guardian.actionStop()
        #expect(r1 == .ignore(.notRecording))
        guardian.manualStarted()
        let r2 = guardian.actionStart(maxMinutes: 60, itemID: nil, now: 0)
        #expect(r2 == .ignore(.alreadyRecording))
        let r3 = guardian.actionStop()
        #expect(r3 == .ignore(.manualRecording))
        #expect(guardian.owner == .manual)
        guardian.recordingEnded()
        let item = UUID()
        let r4 = guardian.actionStart(maxMinutes: 60, itemID: item, now: 100)
        #expect(r4 == .start)
        #expect(guardian.run?.itemID == item)
        guardian.manualStarted()
        #expect(guardian.run != nil)
        let r5 = guardian.actionStart(maxMinutes: 60, itemID: nil, now: 200)
        #expect(r5 == .ignore(.alreadyRecording))
        let r6 = guardian.actionStop()
        #expect(r6 == .stop)
        #expect(guardian.owner == nil)
    }

    @Test("Báo trước 5 phút một lần, Ghi thêm 30 phút cho báo lại, chạm trần thì dừng")
    func guardCap() {
        var guardian = RecordingActionGuard()
        _ = guardian.actionStart(maxMinutes: 10, itemID: nil, now: 0)
        #expect(guardian.nextDeadline == 300)
        let r7 = guardian.tick(now: 299)
        #expect(r7 == nil)
        let r8 = guardian.tick(now: 300)
        #expect(r8 == .warn(minutesLeft: 5))
        let r9 = guardian.tick(now: 400)
        #expect(r9 == nil)
        #expect(guardian.nextDeadline == 600)
        let r10 = guardian.extend(now: 500)
        #expect(r10)
        #expect(guardian.run?.stopAt == Double(600 + 1800))
        let r11 = guardian.tick(now: 2_100)
        #expect(r11 == .warn(minutesLeft: 5))
        let r12 = guardian.tick(now: 2_400)
        #expect(r12 == .stopAtCap)
        #expect(guardian.owner == nil)
        let r13 = guardian.extend(now: 2_500)
        #expect(!r13)
        let r14 = guardian.tick(now: 9_999)
        #expect(r14 == nil)
    }

    @Test("Ghi thêm không vượt tổng 720 phút")
    func guardExtendLimit() {
        var guardian = RecordingActionGuard()
        _ = guardian.actionStart(maxMinutes: 480, itemID: nil, now: 0)
        var count = 0
        while guardian.extend(now: 0) {
            count += 1
        }
        #expect(count == 8)
        #expect(guardian.run?.stopAt == Double(720 * 60))
    }

    @Test("10.000 chuỗi sự kiện ngẫu nhiên: không dừng bản ghi tay, không dừng sớm, không quá tổng tối đa")
    func guardRandom() {
        var generator = GuardRandom(seed: 0x7472_6e67)
        for _ in 0..<10_000 {
            var guardian = RecordingActionGuard()
            var now = 0.0
            var recording = false
            var manual = false
            for _ in 0..<40 {
                now += Double(Int.random(in: 0...1_200, using: &generator))
                let before = guardian
                switch Int.random(in: 0..<6, using: &generator) {
                case 0:
                    let result = guardian.actionStart(
                        maxMinutes: Int.random(in: -10...900, using: &generator), itemID: nil, now: now)
                    #expect((result == .start) == !recording)
                    if result == .start {
                        recording = true
                        manual = false
                    }
                case 1:
                    let result = guardian.actionStop()
                    if result == .stop {
                        #expect(recording && !manual)
                        recording = false
                    }
                case 2:
                    if !recording {
                        guardian.manualStarted()
                        recording = true
                        manual = true
                    }
                case 3:
                    guardian.recordingEnded()
                    recording = false
                case 4:
                    guardian.extend(now: now)
                default:
                    let effect = guardian.tick(now: now)
                    if effect == .stopAtCap {
                        #expect(!manual)
                        #expect(now >= (before.run?.stopAt ?? .infinity))
                        recording = false
                    }
                }
                if let run = guardian.run {
                    #expect(!manual)
                    #expect(run.stopAt - run.startedAt <= Double(RecordingActionGuard.maxTotalMinutes) * 60)
                    #expect(run.stopAt - run.startedAt >= 10 * 60)
                }
                #expect((guardian.owner == .manual) == (recording && manual))
            }
        }
    }

    // MARK: - Kiểm trước buổi

    @Test("Bắt đầu mà không có Dừng phía sau: một điểm Nên sửa ở mục mở; có Dừng thì không báo")
    func preflight() async throws {
        let plan = ServicePlan(title: "Chúa Nhật", date: "2026-12-20")
        func item(_ index: Int, _ marks: [Bool]) -> PreflightContent.Item {
            let id = fixedID(1800 + index)
            return PreflightContent.Item(
                index: index, item: .header(PlanHeaderItem(id: id, title: "Mục \(index)")), sequence: nil, media: [],
                missingThemes: [], recordingMarks: marks)
        }
        func run(_ items: [PreflightContent.Item]) async throws -> [PreflightFinding] {
            try await RecordingActionCheck().run(PreflightContent(plan: plan, items: items))
        }
        #expect(try await run([item(0, [true]), item(1, []), item(2, [false])]).isEmpty)
        #expect(try await run([item(0, [true, false])]).isEmpty)
        let open = try await run([item(0, [true]), item(1, [true]), item(2, [])])
        #expect(open.map(\.kind) == [.recordingStartWithoutStop])
        #expect(open.first?.planItemID == fixedID(1800) && open.first?.severity == .shouldFix)
        let reopened = try await run([item(0, [true, false]), item(1, [false, true])])
        #expect(reopened.first?.planItemID == fixedID(1801))
        #expect(try await run([item(0, [false])]).isEmpty)
    }

    @Test("Chụp dữ liệu kiểm: tính hành động khi vào mục và bước Thao tác nhanh")
    func preflightCapture() throws {
        let world = ItemWorld(
            a: [.startRecording(maxMinutes: 60)], c: [.runMacro(fixedID(1710))], macroSteps: [.stopRecording])
        let plan = try #require(world.library.provider.plans[world.planID])
        let content = PreflightContent.capture(plan: plan, provider: world.library.provider)
        #expect(content.items.map(\.recordingMarks) == [[true], [], [false], []])
        #expect(Preflight.contentChecks.contains { $0 is RecordingActionCheck })
    }
}

/// SplitMix64: cùng hạt giống thì cùng chuỗi trên mọi máy.
private struct GuardRandom: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
