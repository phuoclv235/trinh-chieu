import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Nghiệm thu 5 của TP.1 (PR 2): ảnh chụp cảnh có phụ đề với thư viện mẫu thật, gồm cả cửa sổ phát. Bốn trường
/// hợp: không phụ đề, phụ đề trên đầu ra chính (ba kiểu; kiểu Khối ở vùng lệch phải cao 30% khung), chỉ trên cửa sổ
/// phát, đang Tập dượt. Ảnh chụp ở `Fixtures/scenes/phu-de-*.json`.
@MainActor @Suite("Phụ đề: ảnh chụp cảnh", .serialized)
struct CaptionSnapshotTests {
    /// Câu tiếng Việt dài có dấu chồng và câu tiếng Anh dài, như mẫu TP.1m.
    static let frame = CaptionFrameSnapshot(lines: [
        "vi": ["Hễ ai tin Con ấy không bị hư mất", "mà được sự sống đời đời, ấy là ân điển dư dật."],
        "en": ["Whoever believes in Him shall not perish", "but have eternal life: grace upon grace."],
    ])
    /// Bố cục mô-đun: nguồn vào trái, trang chiếu phải, khối phụ đề lệch phải cao 30% khung.
    static let moduleLook = OutputLook(
        id: fixedID(700), name: "Chúa Nhật · khối phụ đề", canvasSize: .fullHD,
        regions: [
            LookRegion(id: fixedID(701), component: .background),
            LookRegion(
                id: fixedID(702), component: .slide, frame: UnitRect(x: 0.67, y: 0.05, width: 0.3, height: 0.5)),
            LookRegion(
                id: fixedID(703), component: .captions, frame: UnitRect(x: 0.67, y: 0.6, width: 0.3, height: 0.3)),
        ])

    static func makeHarness(in base: URL) async throws -> ShowHarness {
        var folders: [URL] = []
        for name in ["thu-vien", "nguon", "kinh-thanh"] {
            let folder = base.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            folders.append(folder)
        }
        let fixture = try await ShowLibraryFixture.make(root: folders[0], scratch: folders[1], bibles: folders[2])
        return ShowHarness(fixture: fixture)
    }

    static func startCaptions(_ harness: ShowHarness, visible: [OutputTarget]) {
        harness.controller.send(.setCaptionsRunning(true))
        for target in visible {
            harness.controller.send(.setCaptionsVisible(target, true))
        }
        harness.controller.send(.updateCaptions(frame))
    }

    @Test("Không phụ đề: cảnh giống hệt ảnh chụp cũ, cửa sổ phát bằng đầu ra chính")
    func noCaptions() async throws {
        let dir = try TemporaryDirectory()
        let harness = try await Self.makeHarness(in: dir.url)
        harness.controller.send(.setCaptionsRunning(true))
        harness.controller.send(.updateCaptions(Self.frame))
        harness.controller.send(.goLive(harness.fixture.item(201), slideIndex: 0))
        #expect(harness.publication.broadcast == harness.publication.program)
        try expectSnapshot(harness.publication, named: "bai-hat-nen-mau", includesBroadcast: true)
        await harness.fixture.store.close()
    }

    @Test("Phụ đề trên đầu ra chính: Dải ngang, Chữ viền", arguments: [CaptionStyle.band, .outline])
    func programStyles(_ style: CaptionStyle) async throws {
        let dir = try TemporaryDirectory()
        let harness = try await Self.makeHarness(in: dir.url)
        harness.controller.send(.setCaptionStyle(.program, style))
        harness.controller.send(.goLive(harness.fixture.item(201), slideIndex: 0))
        Self.startCaptions(harness, visible: [.program])
        let name = "phu-de-dau-ra-chinh-\(style.rawValue)"
        try expectSnapshot(harness.publication, named: name, includesBroadcast: true)
        await harness.fixture.store.close()
    }

    @Test("Phụ đề kiểu Khối ở vùng lệch phải cao 30% khung")
    func programBlockModule() async throws {
        let dir = try TemporaryDirectory()
        let harness = try await Self.makeHarness(in: dir.url)
        harness.fixture.store.save(Self.moduleLook)
        #expect(harness.controller.send(.setLook(.program, lookID: Self.moduleLook.id)) == .applied)
        harness.controller.send(.setCaptionStyle(.program, .block))
        harness.controller.send(.goLive(harness.fixture.item(201), slideIndex: 0))
        Self.startCaptions(harness, visible: [.program])
        try expectSnapshot(harness.publication, named: "phu-de-dau-ra-chinh-block", includesBroadcast: true)
        await harness.fixture.store.close()
    }

    @Test("Chỉ trên cửa sổ phát: tiếng Anh ở cửa sổ phát, đầu ra chính không có phụ đề")
    func broadcastOnly() async throws {
        let dir = try TemporaryDirectory()
        let harness = try await Self.makeHarness(in: dir.url)
        harness.controller.send(.goLive(harness.fixture.item(201), slideIndex: 0))
        Self.startCaptions(harness, visible: [.broadcast])
        try expectSnapshot(harness.publication, named: "phu-de-chi-cua-so-phat", includesBroadcast: true)
        await harness.fixture.store.close()
    }

    @Test("Đang Tập dượt: đầu ra giữ cảnh trước, không có phụ đề; xem trước có phụ đề")
    func rehearsal() async throws {
        let dir = try TemporaryDirectory()
        let harness = try await Self.makeHarness(in: dir.url)
        harness.controller.send(.goLive(harness.fixture.item(201), slideIndex: 0))
        harness.controller.send(.setRehearsal(true))
        Self.startCaptions(harness, visible: [.program, .broadcast])
        try expectSnapshot(harness.publication, named: "phu-de-tap-duot", includesBroadcast: true)
        let preview = try #require(harness.sink.previews.last)
        try expectSnapshot(preview, named: "phu-de-tap-duot-xem-truoc", includesBroadcast: true)
        await harness.fixture.store.close()
    }
}
