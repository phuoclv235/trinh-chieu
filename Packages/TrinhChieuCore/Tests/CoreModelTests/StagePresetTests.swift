import Foundation
import Testing

@testable import CoreModel

// Sân khấu Zoom (TZ.10 PR 2): Bố cục sân khấu đã lưu, chọn tiếng, hình rõ dần khi luồng tới.

private func guest(_ id: UInt32, _ name: String, video: Bool = true) -> ZoomParticipant {
    ZoomParticipant(id: id, displayName: name, hasVideo: video)
}

private func tileIDs(_ ids: [UInt32]) -> [StageTileID] {
    ids.map { StageTileID.participant($0) }
}

@Suite("Sân khấu Zoom (TZ.10): Bố cục sân khấu")
struct StagePresetTests {
    @Test("Lưu rồi gọi lại ở buổi sau (mã mới): đúng thứ tự, ẩn, tiêu điểm, bố cục theo tên")
    func roundTripByName() {
        var today = StageState()
        today.update(
            roster: ZoomRoster(participants: [guest(1, "An"), guest(2, "Bình"), guest(3, "Chi"), guest(4, "Dũng")]),
            speaker: nil)
        today.move(.participant(4), to: 0)
        today.setHidden(.participant(2), true)
        today.spotlight(.participant(3))
        today.stripEdge = .right
        let preset = today.preset(name: "Phỏng vấn")
        #expect(preset.order == ["Dũng", "An", "Bình", "Chi"])
        #expect(preset.hidden == ["Bình"] && preset.spotlit == ["Chi"] && preset.layout == .spotlightStrip)

        var nextWeek = StageState()
        nextWeek.update(
            roster: ZoomRoster(
                participants: [guest(30, "Chi"), guest(31, "Khách"), guest(32, "An"), guest(33, "Bình")]
            ),
            speaker: nil)
        nextWeek.apply(preset)
        #expect(nextWeek.order == tileIDs([32, 33, 30, 31]))
        #expect(nextWeek.hidden == [.participant(33)])
        #expect(nextWeek.spotlit == [.participant(30)])
        #expect(nextWeek.layout == .spotlightStrip && nextWeek.stripEdge == .right)

        // "Dũng" chưa vào phòng: vào sau thì về đúng chỗ đầu.
        nextWeek.update(
            roster: ZoomRoster(
                participants: [
                    guest(30, "Chi"), guest(31, "Khách"), guest(32, "An"), guest(33, "Bình"), guest(34, "Dũng"),
                ]
            ),
            speaker: nil)
        #expect(nextWeek.order.first == .participant(34))
    }

    @Test("Đang khoá: gọi bố cục không làm hiện người mới vào")
    func applyWhileLocked() {
        var stage = StageState()
        stage.update(roster: ZoomRoster(participants: [guest(1, "An"), guest(2, "Bình")]), speaker: nil)
        stage.lock()
        let withNewcomer = ZoomRoster(participants: [guest(1, "An"), guest(2, "Bình"), guest(3, "Mới")])
        stage.update(roster: withNewcomer, speaker: nil)
        stage.apply(StagePreset(name: "Hai người", order: ["Bình", "An"]))
        #expect(stage.visibleTiles == tileIDs([2, 1]))
    }

    @Test("Tên bố cục: làm sạch, rỗng thành tên mặc định, trùng thì thêm số; tối đa 50 bố cục")
    func bookNamesAndLimit() {
        var book = StagePresetBook()
        let first = StagePreset(name: "  Lưới\n")
        #expect(first.name == "Lưới")
        #expect(StagePreset(name: " ").name == "Bố cục sân khấu")
        book.save(first)
        book.save(StagePreset(name: "Lưới"))
        #expect(book.presets.map(\.name) == ["Lưới", "Lưới 2"])
        var renamed = first
        renamed.name = "Lưới 2"
        book.save(renamed)
        #expect(book.presets.map(\.name) == ["Lưới 2 2", "Lưới 2"])
        for index in 0..<60 {
            book.save(StagePreset(name: "Bố cục \(index)"))
        }
        #expect(book.presets.count == StagePresetBook.maxPresets)
        book.remove(first.id)
        #expect(book[first.id] == nil && book.presets.count == StagePresetBook.maxPresets - 1)
    }

    @Test("Mã hoá hai chiều; đọc khoan dung: bố cục hỏng bị bỏ, bố cục lạ về Lưới, tên trùng trong danh sách bị bỏ")
    func coding() throws {
        let preset = StagePreset(
            name: "Tiêu điểm Mục sư", layout: .spotlight, order: ["Mục sư An", "An", "An", ""], hidden: ["Khách"],
            spotlit: ["Mục sư An"], followsSpeaker: true)
        #expect(preset.order == ["Mục sư An", "An"])
        let book = StagePresetBook(presets: [preset])
        let data = try JSONEncoder().encode(book)
        #expect(try JSONDecoder().decode(StagePresetBook.self, from: data) == book)

        let json = """
            {"schemaVersion":1,"presets":[
              {"id":"8D0B1E2A-1111-4C3B-9A55-0F6E8C1D2A01","name":"Mới","layout":"hologram","order":"sai kiểu"},
              {"name":"không mã"},
              {"id":"8D0B1E2A-1111-4C3B-9A55-0F6E8C1D2A01","name":"trùng mã"}
            ]}
            """
        let lenient = try JSONDecoder().decode(StagePresetBook.self, from: Data(json.utf8))
        #expect(lenient.presets.count == 1)
        #expect(lenient.presets.first?.layout == .grid && lenient.presets.first?.order == [])
    }
}

@Suite("Sân khấu Zoom (TZ.10): chọn tiếng và hình rõ dần")
struct StageAudioTests {
    private let area = PixelRect(x: 0, y: 0, width: 1920, height: 900)

    private func roster() -> ZoomRoster {
        ZoomRoster(
            participants: [
                guest(1, "An"), guest(2, "Bình"), guest(3, "Chi"),
                ZoomParticipant(id: 9, displayName: "Oneway Studio", isSelf: true),
            ],
            shares: [ZoomShareSource(id: 50, ownerID: 2)])
    }

    @Test("Bốn cách chọn tiếng; người tắt tiếng tay và Cầu nối không bao giờ được nghe")
    func modes() {
        var stage = StageState()
        stage.update(roster: roster(), speaker: 3)
        stage.setHidden(.participant(1), true)
        let grid = StageLayoutSolver.solve(stage, in: area)

        #expect(StageAudioPolicy().audibleParticipants(roster: roster(), frame: grid, speaker: 3) == [1, 2, 3])
        #expect(
            StageAudioPolicy(mode: .onStage).audibleParticipants(roster: roster(), frame: grid, speaker: 3) == [2, 3])
        #expect(
            StageAudioPolicy(mode: .featured).audibleParticipants(roster: roster(), frame: grid, speaker: 3) == [2, 3])
        #expect(StageAudioPolicy(mode: .speaker).audibleParticipants(roster: roster(), frame: grid, speaker: 3) == [3])
        #expect(StageAudioPolicy(mode: .speaker).audibleParticipants(roster: roster(), frame: grid, speaker: 9).isEmpty)

        stage.spotlight(.participant(2))
        let spot = StageLayoutSolver.solve(stage, in: area)
        let featured = StageAudioPolicy(mode: .featured, muted: [3])
        #expect(featured.audibleParticipants(roster: roster(), frame: spot, speaker: 3) == [2])
        #expect(
            StageAudioPolicy(muted: [2]).audibleParticipants(roster: roster(), frame: spot, speaker: 3, excluded: [1])
                == [3])
    }

    @Test("L22: chỉ màn chia sẻ trên Sân khấu (người chia sẻ ẩn khung): vẫn nghe người chia sẻ")
    func shareOwnerIsAudible() {
        var stage = StageState()
        stage.update(roster: roster(), speaker: nil)
        stage.setHidden(.participant(2), true)
        let grid = StageLayoutSolver.solve(stage, in: area)
        #expect(grid.targets.contains { $0.id == .share(50) })
        #expect(
            StageAudioPolicy(mode: .onStage).audibleParticipants(roster: roster(), frame: grid, speaker: nil).contains(
                2))
    }

    @Test("Hình rõ dần 0,2 giây khi khung đầu tới; hoà sang luồng nét 0,15 giây; đồng hồ lùi không sập")
    func videoFade() {
        let start = Duration.seconds(100)
        #expect(StageVideoFade.videoOpacity(firstFrame: nil, now: start) == 0)
        #expect(StageVideoFade.videoOpacity(firstFrame: start, now: start + .milliseconds(100)) == 0.5)
        #expect(StageVideoFade.videoOpacity(firstFrame: start, now: start + .seconds(1)) == 1)
        #expect(StageVideoFade.videoOpacity(firstFrame: start, now: start - .seconds(1)) == 0)
        #expect(abs(StageVideoFade.upgradeMix(sharpFrame: start, now: start + .milliseconds(75)) - 0.5) < 1e-9)
        #expect(StageVideoFade.upgradeMix(sharpFrame: nil, now: start) == 0)
    }
}
