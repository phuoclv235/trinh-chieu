import Foundation
import Testing

@testable import CoreModel

/// Thư viện mẫu thêm một ảnh, một tệp nhạc, một Thao tác nhanh; chương trình mẫu đang chạy.
@MainActor struct QuickWorld {
    let harness = ControllerHarness()
    let audio: MediaID = "fedcba987654"
    let image: MediaID = "0123456789ab"
    let missing: MediaID = "999999999999"
    let macroID = fixedID(810)

    init() {
        library.provider.mediaURLs[audio] = URL(fileURLWithPath: "/tmp/fedcba987654.mp3")
        library.provider.mediaURLs[image] = URL(fileURLWithPath: "/tmp/0123456789ab.png")
        library.provider.macros[macroID] = Macro(id: macroID, name: "Đếm ngược 5 phút", steps: [.startTimer(1)])
        controller.send(.loadPlan(planID: library.plan.id))
    }

    var library: SampleLibrary { harness.library }
    var controller: ShowController { harness.controller }
    var state: ShowState { harness.state }

    static func item(_ number: Int, _ target: QuickTarget) -> QuickItem {
        QuickItem(id: fixedID(820 + number), target: target)
    }

    func slots(_ board: QuickBoard, limit: Int = QuickBoardResolver.rowSize) -> [QuickBoardResolver.Slot] {
        QuickBoardResolver.slots(
            board: board, plan: library.plan, provider: library.provider, state: state, limit: limit)
    }

    func commands(_ target: QuickTarget) -> [ShowCommand] {
        let slot = QuickBoardResolver.Slot(
            index: 0, item: QuickItem(target: target), isPinned: true, isAvailable: true, isActive: false)
        return QuickBoardResolver.commands(for: slot, state: state, provider: library.provider)
    }

    /// Lệnh khi bấm một ô có cài đặt riêng (Khi phát hết, Bấm lần nữa).
    @discardableResult
    func tap(item: QuickItem) -> [ShowCommand] {
        let active = slots(QuickBoard(pinned: [item])).first?.isActive ?? false
        let slot = QuickBoardResolver.Slot(index: 0, item: item, isPinned: true, isAvailable: true, isActive: active)
        let commands = QuickBoardResolver.commands(for: slot, state: state, provider: library.provider)
        for command in commands {
            controller.send(command)
        }
        return commands
    }

    /// Bấm ô như giao diện: gửi lần lượt các lệnh.
    @discardableResult
    func tap(_ target: QuickTarget) -> [ShowCommand] {
        let commands = commands(target)
        for command in commands {
            controller.send(command)
        }
        return commands
    }
}

@Suite("TD.7: tệp Bảng bấm nhanh")
struct QuickBoardCodingTests {
    static let targets: [QuickTarget] = [
        .media("0123456789ab", layer: .overlay), .media("fedcba987654", layer: .audio),
        .media("abcdef012345", layer: .background), .slide(document: fixedID(1), slideID: fixedID(2)),
        .document(fixedID(3)), .macro(fixedID(4)),
    ]

    @Test("Khứ hồi đủ bốn loại ô và ba lớp media; tên trống không ghi ra")
    func roundTrip() throws {
        let items = Self.targets.enumerated().map { QuickItem(id: fixedID(10 + $0.offset), target: $0.element) }
        var board = QuickBoard(pinned: items)
        let titled = board.pinned.map { item in
            var copy = item
            copy.title = item.id == fixedID(10) ? "Logo Hội Thánh" : nil
            return copy
        }
        board.setPinned(titled)
        let data = try DocumentCoding.encode(board)
        #expect(try DocumentCoding.decode(QuickBoard.self, from: data) == board)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.components(separatedBy: "\"title\"").count == 2)
        #expect(QuickBoard.storedItemCount(in: data) == Self.targets.count)
    }

    @Test("Ô có đích lạ, thiếu trường, sai kiểu bị bỏ từng ô; tên sai kiểu là nil")
    func lenient() throws {
        let good = #"{"id":"00000000-0000-4000-8000-000000000001","target":{"type":"macro","macro":"\#(fixedID(5))"}}"#
        let document = #"{"type":"document","document":"\#(fixedID(6))"}"#
        let badTitle = #"{"id":"00000000-0000-4000-8000-000000000002","title":7,"target":\#(document)}"#
        let broken = [
            #"{"id":"00000000-0000-4000-8000-000000000003","target":{"type":"dance"}}"#,
            #"{"id":"00000000-0000-4000-8000-000000000004","target":{"type":"media","media":"0123456789ab"}}"#,
            #"{"id":"không phải mã","target":\#(document)}"#, #"{"target":\#(document)}"#, "3", "null",
        ]
        let json = #"{"schemaVersion":1,"pinned":[\#(([good, badTitle] + broken).joined(separator: ","))]}"#
        let data = Data(json.utf8)
        let board = try DocumentCoding.decode(QuickBoard.self, from: data)
        #expect(board.pinned.map(\.target) == [.macro(fixedID(5)), .document(fixedID(6))])
        #expect(board.pinned.last?.title == nil)
        #expect(QuickBoard.storedItemCount(in: data) == 8)

        for pinned in [#""x""#, "{}", "null"] {
            let odd = try DocumentCoding.decode(
                QuickBoard.self, from: Data(#"{"schemaVersion":1,"pinned":\#(pinned)}"#.utf8))
            #expect(odd.pinned.isEmpty)
        }
    }

    @Test("Media ẩn: khứ hồi, bỏ trùng, mã hỏng bỏ từng mã; bảng chưa ẩn gì không ghi trường mới; tệp cũ đọc được")
    func hiddenMediaCoding() throws {
        var board = QuickBoard(pinned: [QuickItem(id: fixedID(10), target: .macro(fixedID(4)))])
        let plain = String(decoding: try DocumentCoding.encode(board), as: UTF8.self)
        #expect(!plain.contains("hiddenMedia"))
        board.setHiddenMedia(["0123456789ab", "fedcba987654", "0123456789ab"])
        #expect(board.hiddenMedia == ["0123456789ab", "fedcba987654"])
        let data = try DocumentCoding.encode(board)
        #expect(try DocumentCoding.decode(QuickBoard.self, from: data) == board)

        let old = #"{"schemaVersion":1,"pinned":[]}"#
        #expect(try DocumentCoding.decode(QuickBoard.self, from: Data(old.utf8)).hiddenMedia.isEmpty)
        let mixed = #"{"schemaVersion":1,"pinned":[],"hiddenMedia":["0123456789ab",7,{"x":1}]}"#
        #expect(try DocumentCoding.decode(QuickBoard.self, from: Data(mixed.utf8)).hiddenMedia == ["0123456789ab"])
        let wrongType = #"{"schemaVersion":1,"pinned":[],"hiddenMedia":"abc"}"#
        #expect(try DocumentCoding.decode(QuickBoard.self, from: Data(wrongType.utf8)).hiddenMedia.isEmpty)

        board.setHiddenMedia((0..<(QuickBoard.maxHidden + 5)).map { MediaID(String(format: "%012x", $0)) })
        #expect(board.hiddenMedia.count == QuickBoard.maxHidden)
        #expect(board.hiddenMedia.last == MediaID(String(format: "%012x", QuickBoard.maxHidden + 4)))
    }

    @Test("Trần 36 ô; mã trùng giữ ô đầu; setPinned trả số ô bị bỏ")
    func capAndDuplicates() {
        let items = (0..<40).map { QuickItem(id: fixedID($0), target: .document(fixedID(100 + $0))) }
        var board = QuickBoard()
        #expect(board.setPinned(items) == 4)
        #expect(board.pinned.count == QuickBoard.maxPinned)
        let duplicate = QuickItem(id: fixedID(0), target: .macro(fixedID(1)))
        #expect(board.setPinned([items[0], duplicate, items[1]]) == 1)
        #expect(board.pinned.map(\.id) == [fixedID(0), fixedID(1)])
        #expect(board.pinned.first?.target == .document(fixedID(100)))
    }

    @Test("Chuyển từ media gắn sao: đúng thứ tự, bỏ trùng, lên lớp nền")
    func migrateStarred() {
        var counter = 0
        let board = QuickBoard.migrating(starred: ["b00000000001", "b00000000002", "b00000000001", "b00000000003"]) {
            counter += 1
            return fixedID(counter)
        }
        let expected: [QuickTarget] = [
            .media("b00000000001", layer: .background), .media("b00000000002", layer: .background),
            .media("b00000000003", layer: .background),
        ]
        #expect(board.pinned.map(\.target) == expected)
        #expect(board.pinned.map(\.id) == [fixedID(1), fixedID(2), fixedID(3)])
        #expect(QuickBoard.migrating(starred: []) == QuickBoard())
    }
}

@MainActor @Suite("TD.7: giải Bảng bấm nhanh")
struct QuickBoardResolverTests {
    @Test("Ô ghim trước đúng thứ tự, kể cả ô mất đích; media của chương trình lấp chỗ trống, không trùng ô ghim")
    func slotOrder() {
        let world = QuickWorld()
        let pinned = [
            QuickWorld.item(1, .macro(world.macroID)), QuickWorld.item(2, .media(world.missing, layer: .overlay)),
            QuickWorld.item(3, .media(world.image, layer: .overlay)),
        ]
        let slots = world.slots(QuickBoard(pinned: pinned))
        #expect(slots.map(\.index) == [0, 1, 2, 3])
        #expect(slots.prefix(3).map(\.item.id) == pinned.map(\.id))
        #expect(slots.prefix(3).map(\.item.target) == pinned.map(\.target))
        #expect(slots.map(\.isPinned) == [true, true, true, false])
        #expect(slots.map(\.isAvailable) == [true, false, true, true])
        #expect(slots.last?.item.target == .media(world.library.media, layer: .background))

        // Media của chương trình đã có ô ghim (dù lớp khác): không lấp lại.
        let withPlanMedia = pinned + [QuickWorld.item(4, .media(world.library.media, layer: .overlay))]
        let again = world.slots(QuickBoard(pinned: withPlanMedia))
        #expect(again.count == 4)
        #expect(again.allSatisfy { $0.isPinned })
    }

    @Test("Media đã ẩn (Phuoc 20/12): không lấp ô tự lấp; ghim tay thì vẫn hiện")
    func hiddenMediaSkipsAutofill() {
        let world = QuickWorld()
        let hidden = QuickBoard(hiddenMedia: [world.library.media])
        #expect(world.slots(hidden).isEmpty)
        let pinned = QuickBoard(
            pinned: [QuickWorld.item(1, .media(world.library.media, layer: .background))],
            hiddenMedia: [world.library.media])
        #expect(world.slots(pinned).map(\.isPinned) == [true])
    }

    @Test("Giới hạn ô: ô ghim chiếm trước; trang 1 đầy thì không tự lấp; giới hạn kẹp 0...36")
    func limits() {
        let world = QuickWorld()
        let pinned = (0..<12).map { QuickWorld.item($0, .document(world.library.song.id)) }
        let board = QuickBoard(pinned: pinned)
        #expect(world.slots(board).count == 9)
        #expect(world.slots(board).allSatisfy { $0.isPinned })
        #expect(world.slots(board, limit: 27).count == 12)
        #expect(world.slots(board, limit: 1_000).count == 12)
        #expect(world.slots(board, limit: -5).isEmpty)
        #expect(world.slots(QuickBoard(), limit: 9).count == 1)
    }

    @Test("Đích mất hoặc sai loại: ô không khả dụng, bấm không có lệnh")
    func unavailable() {
        let world = QuickWorld()
        let targets: [QuickTarget] = [
            .media(world.missing, layer: .background), .media(world.audio, layer: .overlay),
            .media(world.image, layer: .audio), .slide(document: fixedID(999), slideID: fixedID(1)),
            .slide(document: world.library.song.id, slideID: fixedID(20)), .document(fixedID(999)),
            .macro(fixedID(999)),
        ]
        let board = QuickBoard(pinned: targets.enumerated().map { QuickWorld.item($0.offset, $0.element) })
        let slots = world.slots(board, limit: 27)
        let pinnedSlots = slots.filter { $0.isPinned }
        #expect(pinnedSlots.allSatisfy { !$0.isAvailable })
        for slot in slots where slot.isPinned {
            let commands = QuickBoardResolver.commands(for: slot, state: world.state, provider: world.library.provider)
            #expect(commands.isEmpty)
        }
    }

    @Test("Bấm hai lần ô lớp phủ: lên rồi tắt; ô đang lên có dấu")
    func overlayToggle() {
        let world = QuickWorld()
        let target = QuickTarget.media(world.image, layer: .overlay)
        #expect(world.tap(target) == [.setLayerMedia(.overlay, world.image)])
        #expect(world.state.overlayMedia == world.image)
        let slot = world.slots(QuickBoard(pinned: [QuickWorld.item(1, target)])).first
        #expect(slot?.isActive == true)
        #expect(world.tap(target) == [.setLayerMedia(.overlay, nil)])
        #expect(world.state.overlayMedia == nil)
    }

    @Test("Ngăn media (T1.23): ngăn xếp tay thắng lớp của ô; video có tiếng chưa xếp lên Clip; ô Lớp phủ giữ Lớp phủ")
    func roleDecidesLayer() {
        let world = QuickWorld()
        let clip: MediaID = "aaaaaaaaaaaa"
        world.library.provider.mediaURLs[clip] = URL(fileURLWithPath: "/tmp/aaaaaaaaaaaa.mp4")
        let created = Date(timeIntervalSince1970: 1_764_151_200)
        world.library.provider.mediaInfos[clip] = MediaAssetInfo(
            id: clip, kind: .video, originalName: "Clip.mp4", fileExtension: "mp4", duration: 30,
            importedAt: created, hasAudio: true)
        let target = QuickTarget.media(clip, layer: .background)
        #expect(world.tap(target) == [.setLayerMedia(.clip, clip)])
        #expect(world.state.clipMedia == clip)
        #expect(world.slots(QuickBoard(pinned: [QuickWorld.item(1, target)])).first?.isActive == true)
        #expect(world.tap(target).isEmpty)

        world.library.provider.mediaInfos[world.image] = MediaAssetInfo(
            id: world.image, kind: .image, originalName: "Logo.png", fileExtension: "png", importedAt: created)
        #expect(world.commands(.media(world.image, layer: .overlay)) == [.setLayerMedia(.overlay, world.image)])
        world.library.provider.mediaInfos[world.image]?.role = .background
        #expect(world.commands(.media(world.image, layer: .overlay)) == [.setLayerMedia(.background, world.image)])
    }

    @Test("Bấm hai lần ô nhạc: phát lặp rồi mờ dần; đang mờ dần thì bấm lại là phát")
    func audioToggle() {
        let world = QuickWorld()
        let target = QuickTarget.media(world.audio, layer: .audio)
        #expect(world.tap(target) == [.playAudio(world.audio, loop: true)])
        #expect(world.state.audio?.mediaID == world.audio)
        let fade = world.state.settings.audioFadeDuration
        #expect(world.tap(target) == [.stopAudio(fade: fade)])
        #expect(world.state.audio?.fadeOutUntil != nil)
        #expect(world.commands(target) == [.playAudio(world.audio, loop: true)])
    }

    @Test("Ô nền, ô trang chiếu, ô bài đang lên: bấm lần hai không làm gì")
    func secondTapNoop() {
        let world = QuickWorld()
        let background = QuickTarget.media(world.image, layer: .background)
        #expect(world.tap(background) == [.setLayerMedia(.background, world.image)])
        #expect(world.tap(background).isEmpty)
        let slide = QuickTarget.slide(document: world.library.short.id, slideID: fixedID(20))
        #expect(world.tap(slide).count == 1)
        #expect(world.tap(slide).isEmpty)
        // Bài đang chiếu qua mục chương trình cũng là đang lên.
        world.controller.send(.goLive(world.library.planItem(202), slideIndex: 0))
        #expect(world.commands(.document(world.library.song.id)).isEmpty)
    }

    @Test("Ô trang chiếu chỉ đang lên khi đúng cả bộ trình chiếu: trùng mã trang ở bộ khác không tính")
    func slideActiveNeedsDocument() {
        let world = QuickWorld()
        world.tap(.slide(document: world.library.short.id, slideID: fixedID(20)))
        let same = QuickTarget.slide(document: world.library.short.id, slideID: fixedID(20))
        let other = QuickTarget.slide(document: world.library.song.id, slideID: fixedID(20))
        let provider = world.library.provider
        #expect(QuickBoardResolver.isActive(same, state: world.state, provider: provider))
        #expect(!QuickBoardResolver.isActive(other, state: world.state, provider: provider))
    }

    @Test("Ô Thao tác nhanh: chạy Thao tác nhanh mỗi lần bấm")
    func macro() {
        let world = QuickWorld()
        #expect(world.tap(.macro(world.macroID)) == [.runMacro(world.macroID)])
        #expect(world.commands(.macro(world.macroID)) == [.runMacro(world.macroID)])
    }

    @Test("Ô trang chiếu không đổi chương trình hay mục đang chọn; sang trang kế trở về đúng trang đang dở")
    func slideReturnsToPlan() {
        let world = QuickWorld()
        let item = world.library.planItem(202)
        world.controller.send(.selectItem(item))
        world.controller.send(.goLive(item, slideIndex: 1))
        #expect(world.state.live?.slideID == fixedID(2))

        let commands = world.tap(.slide(document: world.library.short.id, slideID: fixedID(20)))
        #expect(commands == [.goLive(.presentation(id: world.library.short.id, arrangementID: nil), slideIndex: 0)])
        #expect(world.state.live?.slideID == fixedID(20))
        #expect(world.state.activePlanID == world.library.plan.id)
        #expect(world.state.selected == item)
        #expect(world.state.planResume?.slideID == fixedID(2))

        #expect(world.controller.send(.next) == .applied)
        #expect(world.state.live?.source == item)
        #expect(world.state.live?.slideID == fixedID(2))
        #expect(world.state.planResume == nil)
    }

    @Test("Ô bài: lên trang đầu, sang trang kế đi trong bài, hết bài thì về trang chương trình đang dở")
    func songThenReturn() {
        let world = QuickWorld()
        let item = world.library.planItem(205)
        world.controller.send(.goLive(item, slideIndex: 0))
        world.tap(.document(world.library.song.id))
        var seen = [world.state.live?.slideID]
        for _ in 0..<4 {
            world.controller.send(.next)
            seen.append(world.state.live?.slideID)
        }
        // B2 tắt nên bỏ qua; sau B3 là trang của mục chương trình.
        let expected: [UUID?] = [fixedID(1), fixedID(2), fixedID(3), fixedID(5), fixedID(20)]
        #expect(seen == expected)
        #expect(world.state.live?.source == item)
    }

    @Test("Mục chương trình đã xoá: sang trang kế ở cuối nguồn ngoài chương trình bị bỏ qua, không đổi gì")
    func resumeTargetRemoved() {
        let world = QuickWorld()
        world.controller.send(.goLive(world.library.planItem(205), slideIndex: 0))
        world.tap(.slide(document: world.library.song.id, slideID: fixedID(5)))
        world.library.provider.presentations[world.library.short.id] = nil
        let before = world.state
        #expect(world.controller.send(.next) == .ignored(.atEnd))
        #expect(world.state == before)
    }

    @Test("Đổi chương trình thì quên trang đang dở")
    func loadPlanClearsResume() {
        let world = QuickWorld()
        world.controller.send(.goLive(world.library.planItem(202), slideIndex: 0))
        world.tap(.slide(document: world.library.short.id, slideID: fixedID(20)))
        #expect(world.state.planResume != nil)
        world.controller.send(.loadPlan(planID: world.library.plan.id))
        #expect(world.state.planResume != nil)
        world.controller.send(.loadPlan(planID: nil))
        #expect(world.state.planResume == nil)
        #expect(world.controller.send(.next) == .ignored(.atEnd))
    }

    @Test("Hàm cũ QuickMedia.items vẫn cho media chương trình rồi media gắn sao")
    func legacyQuickMedia() {
        let world = QuickWorld()
        let items = QuickMedia.items(
            plan: world.library.plan, provider: world.library.provider,
            starred: [world.image, world.library.media, world.audio, world.missing])
        #expect(items == [world.library.media, world.image])
    }
}

@Suite("Bảng bấm nhanh 4 trang (2027-01-01): vị trí ô, hình ô")
struct QuickBoardPagesTests {
    static func item(_ number: Int, at position: Int? = nil) -> QuickItem {
        QuickItem(id: fixedID(900 + number), target: .document(fixedID(950 + number)), position: position)
    }

    @Test(
        "Tệp cũ không có vị trí: xếp 0, 1, 2…; vị trí trùng, ngoài bảng xếp vào ô trống đầu tiên; mỗi trang dồn về đầu trang"
    )
    func legacyAndConflictingPositions() throws {
        let old = QuickBoard(pinned: [Self.item(1), Self.item(2), Self.item(3)])
        #expect(old.pinned.map(\.position) == [0, 1, 2])
        let mixed = QuickBoard(pinned: [
            Self.item(1, at: 20), Self.item(2, at: 20), Self.item(3, at: 99), Self.item(4, at: -1), Self.item(5, at: 0),
        ])
        #expect(mixed.pinned.map(\.id) == [fixedID(905), fixedID(902), fixedID(903), fixedID(904), fixedID(901)])
        #expect(mixed.pinned.map(\.position) == [0, 1, 2, 3, 18])

        let json =
            #"{"schemaVersion":1,"pinned":[{"id":"\#(fixedID(1))","position":"x","target":{"type":"macro","macro":"\#(fixedID(5))"}},{"id":"\#(fixedID(2))","position":14,"target":{"type":"macro","macro":"\#(fixedID(6))"}}]}"#
        let decoded = try DocumentCoding.decode(QuickBoard.self, from: Data(json.utf8))
        #expect(decoded.pinned.map(\.position) == [0, 9])
        #expect(decoded.autoFill)
    }

    @Test("Khứ hồi vị trí, hình ô, tắt tự lấp; bảng mặc định không ghi trường mới ngoài vị trí")
    func roundTripNewFields() throws {
        var board = QuickBoard(pinned: [
            QuickItem(
                id: fixedID(1), target: .macro(fixedID(2)), position: 30,
                appearance: QuickAppearance(color: "#1f618d", symbol: "music.note", image: "0123456789ab")),
            QuickItem(id: fixedID(3), target: .macro(fixedID(4)), position: 4, appearance: QuickAppearance()),
        ])
        let plain = String(decoding: try DocumentCoding.encode(board), as: UTF8.self)
        #expect(!plain.contains("autoFill"))
        #expect(plain.components(separatedBy: "\"appearance\"").count == 2)
        board.autoFill = false
        let data = try DocumentCoding.encode(board)
        let decoded = try DocumentCoding.decode(QuickBoard.self, from: data)
        #expect(decoded == board)
        #expect(!decoded.autoFill)
        #expect(decoded.item(at: 27)?.appearance?.color == "#1F618D")
        #expect(decoded.item(at: 0)?.appearance == nil)
    }

    @Test("Hình ô sai dạng: bỏ từng trường, không bỏ ô")
    func lenientAppearance() throws {
        #expect(QuickAppearance.validColor("12ab9F") == "#12AB9F")
        #expect(QuickAppearance.validColor("#12ab9") == nil)
        #expect(QuickAppearance.validColor("#zzzzzz") == nil)
        #expect(QuickAppearance.validSymbol("music.note") == "music.note")
        for bad in ["", ".a", "a.", "Music", "a b", "a/b", String(repeating: "a", count: 65)] {
            #expect(QuickAppearance.validSymbol(bad) == nil)
        }
        let json =
            ##"{"schemaVersion":1,"pinned":[{"id":"\##(fixedID(1))","appearance":{"color":"đỏ","symbol":"../x","image":7},"target":{"type":"macro","macro":"\##(fixedID(5))"}},{"id":"\##(fixedID(2))","appearance":"x","target":{"type":"macro","macro":"\##(fixedID(6))"}},{"id":"\##(fixedID(3))","appearance":{"color":"#00ff00","symbol":7},"target":{"type":"macro","macro":"\##(fixedID(7))"}}]}"##
        let board = try DocumentCoding.decode(QuickBoard.self, from: Data(json.utf8))
        #expect(board.pinned.count == 3)
        #expect(board.pinned[0].appearance == nil)
        #expect(board.pinned[1].appearance == nil)
        #expect(board.pinned[2].appearance == QuickAppearance(color: "#00FF00"))
    }

    @Test("Chèn ô đẩy các ô sau; kéo ô sang chỗ khác thì dồn rồi chèn; không có ô trống giữa; sửa ô giữ vị trí")
    func placeMoveUpdate() {
        var board = QuickBoard()
        do {
            let ok = board.place(Self.item(1), at: 5)
            #expect(ok)
        }
        #expect(board.item(at: 0)?.id == fixedID(901))
        do {
            let ok = board.place(Self.item(2), at: 0)
            #expect(ok)
        }
        #expect(board.pinned.map(\.id) == [fixedID(902), fixedID(901)])
        do {
            let ok = board.place(Self.item(1), at: 1)
            #expect(!ok)
        }
        do {
            let ok = board.place(Self.item(3), at: 36)
            #expect(!ok)
        }
        do {
            let ok = board.place(Self.item(3), at: 1)
            #expect(ok)
        }
        #expect(board.pinned.map(\.id) == [fixedID(902), fixedID(903), fixedID(901)])
        do {
            let ok = board.move(fixedID(901), to: 0)
            #expect(ok)
        }
        #expect(board.pinned.map(\.id) == [fixedID(901), fixedID(902), fixedID(903)])
        #expect(board.pinned.map(\.position) == [0, 1, 2])
        do {
            let ok = board.move(fixedID(902), to: 30)
            #expect(ok)
        }
        #expect(board.pinned.map(\.position) == [0, 1, 27])
        #expect(board.item(at: 1)?.id == fixedID(903))
        do {
            let ok = board.move(fixedID(999), to: 1)
            #expect(!ok)
        }
        do {
            let ok = board.move(fixedID(901), to: -1)
            #expect(!ok)
        }
        do {
            let ok = board.update(fixedID(902)) {
                $0.title = "Nhạc dạo"
                $0.position = 0
            }
            #expect(ok)
        }
        #expect(board.item(at: 27)?.title == "Nhạc dạo")
        #expect(board.items(onPage: 3).count == 1)

        var full = QuickBoard(pinned: (0..<9).map { Self.item($0, at: $0) } + [Self.item(20, at: 9)])
        do {
            let ok = full.place(Self.item(30), at: 3)
            #expect(!ok)
        }
        do {
            let ok = full.move(fixedID(920), to: 2)
            #expect(!ok)
        }
        do {
            let ok = full.move(fixedID(905), to: 10)
            #expect(ok)
        }
        #expect(full.items(onPage: 0).count == 8)
        #expect(full.items(onPage: 1).map(\.id) == [fixedID(920), fixedID(905)])
    }

    @Test("Trang và vị trí; ô trống đầu tiên ưu tiên trang đang mở, vòng lại; bảng đầy thì nil")
    func pagesAndFreePositions() {
        #expect(QuickBoard.slotCount == 36)
        #expect(QuickBoard.position(page: 1, column: 0) == 9)
        #expect(QuickBoard.position(page: 3, column: 8) == 35)
        #expect(QuickBoard.position(page: 4, column: 0) == nil)
        #expect(QuickBoard.position(page: 0, column: 9) == nil)
        #expect(QuickBoard.page(of: 17) == 1)
        #expect(QuickBoard.page(of: 36) == nil)
        var board = QuickBoard(pinned: (27..<36).map { Self.item($0, at: $0) })
        #expect(board.firstFreePosition(preferringPage: 3) == 0)
        #expect(board.firstFreePosition(preferringPage: 1) == 9)
        board.setPinned((0..<36).map { Self.item($0, at: $0) })
        #expect(board.firstFreePosition() == nil)
    }
}

@MainActor @Suite("Bảng bấm nhanh 4 trang: giải ô theo trang")
struct QuickBoardPageResolverTests {
    @Test("Ô ở đúng vị trí, dồn về đầu trang; tự lấp chỉ ô trống trang 1; tắt tự lấp thì không lấp")
    func pageSlots() {
        let world = QuickWorld()
        let macro = QuickItem(id: fixedID(1), target: .macro(world.macroID), position: 0)
        let later = QuickItem(id: fixedID(2), target: .macro(world.macroID), position: 12)  // dồn về 9
        var board = QuickBoard(pinned: [macro, later])
        let page1 = QuickBoardResolver.slots(
            board: board, plan: world.library.plan, provider: world.library.provider, state: world.state, page: 0)
        #expect(page1.map(\.index) == [0, 1])
        #expect(page1.map(\.isPinned) == [true, false])
        let page2 = QuickBoardResolver.slots(
            board: board, plan: world.library.plan, provider: world.library.provider, state: world.state, page: 1)
        #expect(page2.map(\.index) == [9])
        #expect(
            QuickBoardResolver.slots(
                board: board, plan: world.library.plan, provider: world.library.provider, state: world.state, page: 4
            ).isEmpty)
        #expect(world.slots(board, limit: QuickBoard.slotCount).map(\.index) == [0, 1, 9])
        board.autoFill = false
        #expect(world.slots(board, limit: QuickBoard.slotCount).map(\.index) == [0, 9])
    }
}

@Suite("Bảng bấm nhanh: cài đặt riêng của ô (Khi phát hết, Bấm lần nữa)")
@MainActor struct QuickItemOptionsTests {
    @Test("Khứ hồi endAction, repress; ô không đặt thì không ghi; giá trị lạ thành nil, ô vẫn đọc được")
    func coding() throws {
        let board = QuickBoard(pinned: [
            QuickItem(
                id: fixedID(1), target: .media("abcdef012345", layer: .background), endAction: .hold,
                repress: .restart),
            QuickItem(id: fixedID(2), target: .macro(fixedID(3))),
        ])
        let data = try DocumentCoding.encode(board)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.components(separatedBy: "\"repress\"").count == 2)
        #expect(text.components(separatedBy: "\"endAction\"").count == 2)
        #expect(try DocumentCoding.decode(QuickBoard.self, from: data) == board)
        let json =
            ##"{"schemaVersion":1,"pinned":[{"id":"\##(fixedID(1))","repress":"bounce","endAction":{"x":1},"target":{"type":"macro","macro":"\##(fixedID(5))"}}]}"##
        let lenient = try DocumentCoding.decode(QuickBoard.self, from: Data(json.utf8))
        #expect(lenient.pinned.count == 1)
        #expect(lenient.pinned[0].repress == nil)
        #expect(lenient.pinned[0].endAction == nil)
    }

    @Test("Mặc định giữ cách chạy cũ: Lớp phủ, Âm thanh tắt; Nền không làm gì")
    func defaults() {
        #expect(QuickRepress.default(for: .media("abcdef012345", layer: .overlay)) == .off)
        #expect(QuickRepress.default(for: .media("abcdef012345", layer: .audio)) == .off)
        #expect(QuickRepress.default(for: .media("abcdef012345", layer: .background)) == .nothing)
        #expect(QuickRepress.default(for: .macro(fixedID(1))) == .nothing)
    }

    @Test("Ô nền: Bấm lần nữa Tắt lớp gỡ nền, Phát lại chạy lại từ đầu, Không làm gì giữ nguyên")
    func repressBackground() {
        let world = QuickWorld()
        let target = QuickTarget.media(world.image, layer: .background)
        var item = QuickItem(id: fixedID(40), target: target, repress: .off)
        #expect(world.tap(item: item) == [.setLayerMedia(.background, world.image)])
        #expect(world.tap(item: item) == [.setLayerMedia(.background, nil)])
        #expect(world.state.backgroundOverride == nil)
        item.repress = .restart
        world.tap(item: item)
        #expect(world.tap(item: item) == [.restartLayerMedia(.background)])
        item.repress = .nothing
        #expect(world.tap(item: item).isEmpty)
    }

    @Test("Ô lớp phủ Không làm gì: bấm lại không tắt; ô nhạc Phát lại tua về đầu")
    func repressOverlayAndAudio() {
        let world = QuickWorld()
        let overlay = QuickItem(id: fixedID(41), target: .media(world.image, layer: .overlay), repress: .nothing)
        world.tap(item: overlay)
        #expect(world.tap(item: overlay).isEmpty)
        #expect(world.state.overlayMedia == world.image)
        let audio = QuickItem(id: fixedID(42), target: .media(world.audio, layer: .audio), repress: .restart)
        #expect(world.tap(item: audio) == [.playAudio(world.audio, loop: true)])
        #expect(world.tap(item: audio) == [.seekAudio(to: 0)])
    }

    @Test("Khi phát hết riêng của ô: gửi sau khi lên lớp, cho lần phát này; ô không đặt thì không gửi")
    func endActionOverride() {
        let world = QuickWorld()
        let target = QuickTarget.media(world.image, layer: .background)
        let item = QuickItem(id: fixedID(43), target: target, endAction: .hold)
        #expect(
            world.tap(item: item) == [.setLayerMedia(.background, world.image), .setLayerEndAction(.background, .hold)])
        #expect(world.commands(.media(world.image, layer: .overlay)) == [.setLayerMedia(.overlay, world.image)])
    }
}
