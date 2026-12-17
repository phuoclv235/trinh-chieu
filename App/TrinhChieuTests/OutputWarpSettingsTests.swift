import CoreModel
import Foundation
import RenderEngine
import Testing

@testable import TrinhChieu

/// N8.2: kéo góc lưu theo màn trong cài đặt máy; lệnh ⌘K tắt mọi kéo góc.
@Suite("Kéo góc trong cài đặt")
@MainActor
struct OutputWarpSettingsTests {
    private static let warp = OutputWarp(enabled: true, edgeMask: EdgeInsets(top: 0, right: 0, bottom: 0.05, left: 0))

    @Test("Đổi vai của màn vẫn giữ kéo góc; cài đặt cũ không có khoá warp thì không kéo góc")
    func warpFollowsDisplay() throws {
        var settings = AppSettings()
        settings.assign(.program, toDisplay: "UUID-A", name: "Máy chiếu")
        settings.outputAssignments[0].warp = Self.warp
        settings.assign(.stage, toDisplay: "UUID-A", name: "Máy chiếu")
        #expect(settings.outputAssignments.first?.warp == Self.warp)
        let old = Data(#"{"displayUUID":"UUID-B","role":"program","displayName":"LED"}"#.utf8)
        let decoded = try JSONDecoder().decode(OutputAssignment.self, from: old)
        #expect(decoded.warp == nil)
    }

    @Test("Tắt kéo góc mọi đầu ra: tắt công tắc, giữ số đã chỉnh")
    func disableAll() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        environment.settings.value.assign(.program, toDisplay: "UUID-A", name: "Máy chiếu")
        environment.settings.value.outputAssignments[0].warp = Self.warp
        environment.disableAllOutputWarps()
        let warp = try #require(environment.settings.value.outputAssignments.first?.warp)
        #expect(!warp.enabled)
        #expect(warp.edgeMask.bottom == 0.05)
    }

    @Test("Bảng kéo góc lưu theo màn; về mặc định xoá khoá; màn chưa gán thì không lưu; số hỏng được sửa khi đọc")
    func editorSaves() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        environment.settings.value.assign(.program, toDisplay: "UUID-A", name: "Máy chiếu")
        environment.saveOutputWarp(Self.warp, forDisplay: "UUID-A")
        #expect(environment.outputWarp(forDisplay: "UUID-A") == Self.warp)
        environment.saveOutputWarp(.identity, forDisplay: "UUID-A")
        #expect(environment.settings.value.outputAssignments.first?.warp == nil)
        environment.saveOutputWarp(Self.warp, forDisplay: "UUID-Z")
        #expect(environment.settings.value.outputAssignments.count == 1)
        let flipped = OutputWarp.Corners(
            topLeft: .init(1, 1), topRight: .init(0, 1), bottomRight: .init(0, 0), bottomLeft: .init(1, 0.2))
        environment.settings.value.outputAssignments[0].warp = OutputWarp(enabled: true, corners: flipped)
        #expect(environment.outputWarp(forDisplay: "UUID-A").corners == .frame)
    }

    @Test("Ảnh thử: chưa có bộ dựng hình thì bật không đổi trạng thái; tắt mọi ảnh thử khi chưa bật không sao")
    func testPatternWithoutEngine() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        environment.requestTestPattern(.grid, for: .stage)
        #expect(environment.outputs.testPatterns.isEmpty)
        environment.clearTestPatterns()
        #expect(environment.outputs.testPatterns.isEmpty)
        #expect(OutputCommands.menuTitle(.program) == "Đầu ra chính · LED")
    }
}
