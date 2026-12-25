import Foundation
import Testing

@testable import CoreModel

private func person(_ id: UInt32, _ name: String, video: Bool = true, talking: Bool = false) -> ZoomParticipant {
    ZoomParticipant(id: id, displayName: name, hasVideo: video, isTalking: talking)
}

private func ms(_ value: Int) -> Duration {
    .milliseconds(value)
}

@Suite("Luồng Zoom (TZ.6): người dự, mã nguồn, mã hoá")
struct ZoomRosterTests {
    @Test("Tên hiện được làm sạch: bỏ ký tự điều khiển, cắt 80 ký tự, tên 10.000 ký tự không sập")
    func cleansNames() {
        let long = String(repeating: "Mục sư An ", count: 1_000)
        #expect(person(1, long).displayName.count == ZoomParticipant.maxNameLength)
        #expect(person(2, "  An\u{0}\u{7}\u{202E} Singapore\n").displayName == "An Singapore")
    }

    @Test("Mã người dự, mã màn chia sẻ trùng thì giữ phần tử đầu")
    func dedupes() {
        let roster = ZoomRoster(
            participants: [person(1, "A"), person(1, "B"), person(2, "C")],
            shares: [ZoomShareSource(id: 5, ownerID: 1), ZoomShareSource(id: 5, ownerID: 2)])
        #expect(roster.participants.map(\.displayName) == ["A", "C"])
        #expect(roster.shares.count == 1 && roster.latestShare?.ownerID == 1)
    }

    @Test("Đọc danh sách khoan dung: phần tử hỏng bị bỏ, phần còn lại vẫn đọc")
    func lossyDecode() throws {
        let json = """
            {"participants":[{"id":1,"displayName":"An"},{"displayName":"không mã"},{"id":-4}],
             "shares":[{"id":9,"ownerID":1},{"id":"x"}]}
            """
        let roster = try JSONDecoder().decode(ZoomRoster.self, from: Data(json.utf8))
        #expect(roster.participants.map(\.id) == [1])
        #expect(roster.participants.first?.hasVideo == false)
        #expect(roster.shares == [ZoomShareSource(id: 9, ownerID: 1)])
        let back = try JSONDecoder().decode(ZoomRoster.self, from: JSONEncoder().encode(roster))
        #expect(back == roster)
    }

    @Test("Mã Nguồn vào của luồng Zoom đi hai chiều; khe sai số không có mã")
    func feedIDs() {
        for feed in ZoomFeed.all {
            #expect(feed.inputID?.zoomFeed == feed)
            #expect(InputSourceID.zoomFeed(feed) == feed.inputID)
        }
        #expect(InputSourceID("zoom-slot-3").zoomFeed == .slot(3))
        #expect(ZoomFeed.slot(0).inputID == nil && ZoomFeed.slot(5).isValid == false)
        #expect(InputSourceID.zoomWindow.zoomFeed == nil)
        #expect(InputSourceID("zoom-slot-9").zoomFeed == nil)
    }

    @Test("Nguồn vào loại luồng Zoom mã hoá được; khe sai số trong tệp thì bỏ riêng nguồn đó")
    func inputSourceKind() throws {
        let source = InputSource(id: .zoomFeed(.stage), name: "Sân khấu Zoom", kind: .zoomFeed(.stage))
        let slot = InputSource(id: .zoomFeed(.slot(2)), name: "Khe 2", kind: .zoomFeed(.slot(2)))
        let list = InputSourceList(sources: [source, slot])
        let data = try JSONEncoder().encode(list)
        #expect(try JSONDecoder().decode(InputSourceList.self, from: data) == list)
        #expect(WindowMatcher.bestMatch(for: .zoomFeed(.speaker), among: []) == nil)

        let broken = """
            {"sources":[{"id":"zoom-slot-7","name":"Khe 7","kind":{"type":"zoomFeed","feed":{"type":"slot","slot":7}}},
            {"id":"zoom-share","name":"Chia sẻ","kind":{"type":"zoomFeed","feed":{"type":"share"}}}]}
            """
        let decoded = try JSONDecoder().decode(InputSourceList.self, from: Data(broken.utf8))
        #expect(decoded.sources.map(\.kind) == [.zoomFeed(.share)])
    }
}

@Suite("Luồng Zoom (TZ.6): người đang nói có quán tính")
struct ActiveSpeakerTrackerTests {
    func roster(_ talking: Set<UInt32>, present: [UInt32] = [1, 2, 3]) -> ZoomRoster {
        ZoomRoster(participants: present.map { person($0, "Người \($0)", talking: talking.contains($0)) })
    }

    @Test("Chưa có ai thì người đầu tiên nói được chọn ngay")
    func firstTalker() {
        var tracker = ActiveSpeakerTracker()
        #expect(tracker.observe(roster([]), now: ms(0)) == nil)
        #expect(tracker.observe(roster([2]), now: ms(100)) == 2)
    }

    @Test("Người khác phải nói liên tục 1,5 giây mới đổi; người đang chọn im thì vẫn giữ")
    func inertia() {
        var tracker = ActiveSpeakerTracker()
        tracker.observe(roster([1]), now: ms(0))
        tracker.observe(roster([2]), now: ms(1_000))
        #expect(tracker.observe(roster([2]), now: ms(2_400)) == 1)
        #expect(tracker.observe(roster([2]), now: ms(2_500)) == 2)
        #expect(tracker.observe(roster([]), now: ms(10_000)) == 2)
    }

    @Test("Ngắt quãng ngắn giữa các từ vẫn tính là nói liên tục; im lâu hơn thì tính lại từ đầu")
    func pauses() {
        var tracker = ActiveSpeakerTracker()
        tracker.observe(roster([1]), now: ms(0))
        tracker.observe(roster([3]), now: ms(1_000))
        tracker.observe(roster([]), now: ms(1_300))
        tracker.observe(roster([3]), now: ms(1_600))
        #expect(tracker.observe(roster([3]), now: ms(2_500)) == 3)

        var reset = ActiveSpeakerTracker()
        reset.observe(roster([1]), now: ms(0))
        reset.observe(roster([3]), now: ms(1_000))
        reset.observe(roster([]), now: ms(1_500))
        reset.observe(roster([3]), now: ms(1_600))
        #expect(reset.observe(roster([3]), now: ms(2_600)) == 1)
        #expect(reset.observe(roster([3]), now: ms(3_100)) == 3)
    }

    @Test("Nhiều người cùng đủ điều kiện thì người nói lâu nhất thắng")
    func longestWins() {
        var tracker = ActiveSpeakerTracker()
        tracker.observe(roster([1]), now: ms(0))
        tracker.observe(roster([2]), now: ms(100))
        tracker.observe(roster([2, 3]), now: ms(500))
        #expect(tracker.observe(roster([2, 3]), now: ms(2_200)) == 2)
    }

    @Test("Hai người cùng nói: hình không nhảy qua lại; người đang chọn im thì mới sang người kia (N7)")
    func twoTalkersDoNotFlip() {
        var tracker = ActiveSpeakerTracker()
        tracker.observe(roster([1]), now: ms(0))
        var picks: [UInt32?] = []
        for step in 1...100 {
            let pick = tracker.observe(roster([1, 2]), now: ms(step * 100))
            if picks.last != pick { picks.append(pick) }
        }
        // Người 2 chen vào nói lâu thì được lên một lần, sau đó giữ.
        #expect(picks == [1, 2])
        // Người 2 im quá quãng ngắt: trả hình cho người 1 vẫn đang nói.
        for step in 101...110 {
            tracker.observe(roster([1]), now: ms(step * 100))
        }
        #expect(tracker.current == 1)
        // Người 2 nói lại từ đầu đủ lâu thì lại được lên.
        for step in 111...130 {
            tracker.observe(roster([1, 2]), now: ms(step * 100))
        }
        #expect(tracker.current == 2)
    }

    @Test("Không bao giờ chọn chính Cầu nối hay Cầu nối khác của Hệ thống")
    func neverSelf() {
        var tracker = ActiveSpeakerTracker(excluded: [3])
        var people = [person(1, "Oneway Studio", talking: true), person(3, "Oneway Studio 2", talking: true)]
        people[0].isSelf = true
        #expect(tracker.observe(ZoomRoster(participants: people), now: ms(0)) == nil)
        #expect(tracker.observe(ZoomRoster(participants: people), now: ms(5_000)) == nil)
    }

    @Test("Người đang chọn rời phòng: đổi ngay sang người đang nói, không ai nói thì về nil")
    func speakerLeaves() {
        var tracker = ActiveSpeakerTracker()
        tracker.observe(roster([1]), now: ms(0))
        tracker.observe(roster([1, 2]), now: ms(100))
        #expect(tracker.observe(roster([2], present: [2, 3]), now: ms(200)) == 2)
        #expect(tracker.observe(roster([], present: [3]), now: ms(300)) == nil)
    }

    @Test("Đồng hồ lùi không làm sập hay đổi người bừa")
    func clockBackwards() {
        var tracker = ActiveSpeakerTracker()
        tracker.observe(roster([1]), now: ms(5_000))
        tracker.observe(roster([2]), now: ms(6_000))
        #expect(tracker.observe(roster([2]), now: ms(1_000)) == 1)
    }
}

@Suite("Luồng Zoom (TZ.6): gán người vào khe")
struct ZoomSlotAssignmentsTests {
    @Test("Mã còn trong phòng thì theo mã, kể cả khi người đó đổi tên giữa buổi")
    func followsID() {
        var slots = ZoomSlotAssignments()
        slots.assign(person(7, "iPhone"), to: 1)
        let renamed = ZoomRoster(participants: [person(7, "Mục sư An, Singapore"), person(8, "iPhone")])
        #expect(slots.resolve(with: renamed) == [1: 7])
        slots.refresh(with: renamed)
        #expect(slots[1]?.displayName == "Mục sư An, Singapore")
    }

    @Test("Rời rồi vào lại với mã mới: khớp lại theo tên hiện")
    func rejoin() {
        var slots = ZoomSlotAssignments()
        slots.assign(person(7, "Chị Hoa"), to: 2)
        #expect(slots.resolve(with: ZoomRoster(participants: [person(9, "Anh Bình")])) == [:])
        let back = ZoomRoster(participants: [person(9, "Anh Bình"), person(12, "Chị Hoa")])
        #expect(slots.resolve(with: back) == [2: 12])
    }

    @Test("Hai người trùng tên: mỗi khe một người, khe nhỏ giành trước, không trỏ hai khe vào một người")
    func duplicateNames() {
        var slots = ZoomSlotAssignments()
        slots.assign(person(1, "iPad"), to: 1)
        slots.assign(person(2, "iPad"), to: 3)
        let rejoined = ZoomRoster(participants: [person(20, "iPad"), person(21, "iPad")])
        #expect(slots.resolve(with: rejoined) == [1: 20, 3: 21])
        let oneLeft = ZoomRoster(participants: [person(2, "iPad")])
        #expect(slots.resolve(with: oneLeft) == [3: 2])
    }

    @Test("Gán một người vào khe khác thì rời khe cũ; khe sai số và chính Cầu nối bị bỏ qua")
    func moves() {
        var slots = ZoomSlotAssignments()
        slots.assign(person(5, "An"), to: 1)
        slots.assign(person(5, "An"), to: 4)
        slots.assign(person(6, "Bình"), to: 9)
        var me = person(1, "Oneway Studio")
        me.isSelf = true
        slots.assign(me, to: 2)
        #expect(slots.entries.keys.sorted() == [4])
        slots.clear(slot: 4)
        #expect(slots.entries.isEmpty)
    }

    @Test("Khứ hồi JSON; JSON hỏng về rỗng; khe sai số và phần tử hỏng bị bỏ")
    func coding() throws {
        var slots = ZoomSlotAssignments()
        slots.assign(person(5, "An"), to: 1)
        slots.assign(person(6, "Bình"), to: 2)
        let data = try JSONEncoder().encode(slots)
        #expect(ZoomSlotAssignments.decodeOrEmpty(data) == slots)
        #expect(ZoomSlotAssignments.decodeOrEmpty(Data("{không phải json".utf8)).entries.isEmpty)
        #expect(ZoomSlotAssignments.decodeOrEmpty(nil).entries.isEmpty)
        let messy = """
            {"slots":[{"slot":0,"displayName":"A"},{"slot":2,"displayName":"B"},{"slot":2,"displayName":"C"},{"x":1}]}
            """
        let decoded = ZoomSlotAssignments.decodeOrEmpty(Data(messy.utf8))
        #expect(decoded.entries.count == 1 && decoded[2]?.displayName == "B" && decoded[2]?.participantID == nil)
    }
}

@Suite("Luồng Zoom (TZ.6): ngân sách luồng và cách nhận")
struct ZoomStreamBudgetTests {
    @Test("Số luồng dùng được theo buổi đo 2026-12-10: 720p trần riêng 2, ngân sách chung 360p 5, 180p 17, 90p 38")
    func usable() {
        let budget = ZoomStreamBudget.measured
        #expect(budget.usableStreams(of: .p720) == 2)
        #expect(budget.usableStreams(of: .p360) == 5)
        #expect(budget.usableStreams(of: .p180) == 17)
        #expect(budget.usableStreams(of: .p90) == 38)
        #expect(budget.usableStreams(of: .p1080) == 0)
        #expect(budget.cost(.p720) == 0 && budget.cap(.p720) == 2 && budget.cap(.p180) == nil)
        #expect(!budget.fits([.init(.p720, 3)]))
        #expect(!budget.fits([.init(.p1080, 1)]))
        var spare = ZoomStreamBudget(
            sharedCapacity: [.p360: 5, .p180: 17, .p90: 38], separateCaps: [.p720: 2], keepsSpareStream: true)
        #expect(spare.usableStreams(of: .p720) == 1 && spare.usableStreams(of: .p180) == 16)
        spare.keepsSpareStream = false
        #expect(spare == .measured)
    }

    @Test("Mọi tổ hợp đạt trong buổi đo đều vừa, mọi tổ hợp bị Zoom từ chối đều không vừa")
    func matchesMeasurements() {
        let budget = ZoomStreamBudget.measured
        let accepted: [[ZoomStreamBudget.ResolutionCount]] = [
            [.init(.p360, 5)], [.init(.p180, 17)], [.init(.p90, 25)],
            [.init(.p180, 10), .init(.p90, 15)],
            [.init(.p720, 1), .init(.p180, 9), .init(.p90, 15)],
            [.init(.p720, 2), .init(.p180, 9), .init(.p90, 14)],
            [.init(.p720, 2), .init(.p360, 2), .init(.p90, 21)],
        ]
        let rejected: [[ZoomStreamBudget.ResolutionCount]] = [
            [.init(.p180, 11), .init(.p90, 14)],
            [.init(.p720, 2), .init(.p360, 3), .init(.p90, 20)],
            [.init(.p720, 3), .init(.p90, 21)],
            [.init(.p360, 6)], [.init(.p180, 18)],
        ]
        for combination in accepted {
            #expect(budget.fits(combination), "\(combination)")
        }
        for combination in rejected {
            #expect(!budget.fits(combination), "\(combination)")
        }
    }

    @Test("Mặc định là ba người dự, lưới 25 ô ở 180p; các con số vẫn là tham số")
    func standardConfig() {
        let config = ZoomReceiveConfig.standard
        #expect(config == .threeBridges180p)
        #expect(config.maxGridTiles == 25 && config.gridResolution == .p180)
        #expect(config.bridges == [.main, .grid(1), .grid(2)])
        let names = config.bridges.map { $0.participantName(base: "Oneway Studio") }
        #expect(names == ["Oneway Studio", "Oneway Studio 2", "Oneway Studio 3"])
        #expect(config.gridFits())
        #expect(ZoomReceiveConfig.sixteenTiles180p.gridFits())
        #expect(ZoomReceiveConfig.twoBridges90p.gridFits())
        #expect(ZoomReceiveConfig.gridBridgesNeeded(maxGridTiles: 25, gridResolution: .p180) == 2)
        #expect(ZoomReceiveConfig(maxGridTiles: 99, gridResolution: .p180, gridBridgeCount: -1).maxGridTiles == 25)
    }

    @Test("Đọc cách nhận khoan dung: thiếu hay hỏng trường nào thì lấy mặc định")
    func configDecoding() throws {
        let json = #"{"maxGridTiles":16,"gridResolution":"x","gridBridgeCount":1}"#
        let config = try JSONDecoder().decode(ZoomReceiveConfig.self, from: Data(json.utf8))
        #expect(config.maxGridTiles == 16 && config.gridResolution == .p180 && config.gridBridgeCount == 1)
        let back = try JSONDecoder().decode(ZoomReceiveConfig.self, from: JSONEncoder().encode(config))
        #expect(back == config)
    }

    @Test("Zoom từ chối thì hạ đúng trần: 720p hạ trần riêng, cỡ khác hạ ngân sách chung, không dưới một luồng 90p")
    func rejection() {
        var budget = ZoomStreamBudget.measured
        budget.recordRejection(resolution: .p180, attempted: [.init(.p720, 2), .init(.p180, 14)])
        #expect(budget.limitUnits == budget.units([.init(.p180, 14)]) - 1)
        #expect(budget.usableStreams(of: .p180) == 13)
        #expect(budget.usableStreams(of: .p720) == 2)
        budget.recordRejection(resolution: .p720, attempted: [.init(.p720, 2), .init(.p90, 3)])
        #expect(budget.usableStreams(of: .p720) == 1)
        #expect(budget.usableStreams(of: .p180) == 13)
        budget.recordRejection(attemptedUnits: 0)
        #expect(budget.usableStreams(of: .p90) == 1)
        budget.forgetRejections()
        #expect(budget == .measured)
    }

    @Test("Cỡ vừa ô theo chiều cao, chặn trong khoảng cho phép")
    func fitting() {
        #expect(ZoomResolution.fitting(height: 170) == .p180)
        #expect(ZoomResolution.fitting(height: 360) == .p360)
        #expect(ZoomResolution.fitting(height: 2_000) == .p720)
        #expect(ZoomResolution.fitting(height: .nan) == .p90)
        #expect(ZoomResolution.p360.lower == .p180 && ZoomResolution.p90.lower == nil)
    }
}
