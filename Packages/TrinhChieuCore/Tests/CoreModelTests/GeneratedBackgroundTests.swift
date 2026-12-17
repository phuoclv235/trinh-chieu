import Foundation
import Testing

@testable import CoreModel

/// N7: Nền chuyển động (`plans/giai-doan-2/N7-nen-shader.md`).
@Suite("Nền chuyển động: mô hình, giải mã khoan dung, thời gian, độ dễ đọc")
struct GeneratedBackgroundTests {
    @Test("Mã hoá khứ hồi giữ nguyên mọi trường")
    func roundTrip() throws {
        let spec = GeneratedBackground(
            style: .silk, palette: [.black, .white, RGBA(red: 10, green: 20, blue: 30)], speed: 1.2, depth: 0.7,
            dim: 0.4, grain: 0.1, seed: 99, stillOnBroadcast: false)
        let decoded = try GeneratedBackground.decode(try spec.encodedFile())
        #expect(decoded == spec)
    }

    @Test("Giải mã khoan dung: khoá thiếu lấy mặc định, kiểu lạ về drift, ngoài biên bị kẹp, bộ màu chuẩn hoá")
    func lenientDecoding() throws {
        let empty = try GeneratedBackground.decode(Data("{}".utf8))
        #expect(empty == GeneratedBackground())
        let odd = try GeneratedBackground.decode(
            Data(
                """
                {"style":"plasma","speed":-3,"depth":7,"dim":2,"grain":"nhiều","palette":[],"seed":5,
                 "stillOnBroadcast":"có","schemaVersion":3,"khoaMoi":true}
                """.utf8))
        #expect(odd.style == .drift)
        #expect(odd.speed == 0)
        #expect(odd.depth == 1)
        #expect(odd.dim == 0.8)
        #expect(odd.grain == 0.3)
        #expect(odd.palette == GeneratedBackground.defaultPalette)
        #expect(odd.seed == 5)
        #expect(odd.stillOnBroadcast)
        #expect(odd.schemaVersion == 3)
        let five = GeneratedBackground(palette: Array(repeating: RGBA(red: 1, green: 2, blue: 3, alpha: 9), count: 5))
        #expect(five.palette.count == 4)
        #expect(five.palette.allSatisfy { $0.alpha == 255 })
        #expect(GeneratedBackground(palette: [.white]).palette == [.white, .white])
        #expect(GeneratedBackground(speed: .nan).speed == 0.5)
    }

    @Test("Tệp hỏng: 0 byte, rác, cụt, mảng JSON đều báo lỗi")
    func corruptFiles() {
        #expect(throws: GeneratedBackgroundError.empty) { try GeneratedBackground.decode(Data()) }
        for text in ["rác", "{\"style\":\"glow\",\"pal", "[1,2,3]", "null"] {
            #expect(throws: GeneratedBackgroundError.unreadable) { try GeneratedBackground.decode(Data(text.utf8)) }
        }
    }

    @Test("Đuôi tcbg là video; Khi phát hết luôn Lặp, kể cả khi tệp media đặt tay khác")
    func mediaKindAndEndAction() {
        #expect(MediaKind(fileExtension: "tcbg") == .video)
        #expect(MediaKind(fileExtension: "TCBG") == .video)
        let info = MediaAssetInfo(
            id: "7cb900000002", kind: .video, originalName: "Biển đêm", fileExtension: "tcbg",
            importedAt: Date(timeIntervalSince1970: 0), endAction: .hold, hasAudio: false)
        #expect(info.isGeneratedBackground)
        #expect(info.effectiveEndAction == .loop)
    }

    @Test("Thời gian shader: trong một chu kỳ, sau 4 giờ khớp đầu chu kỳ, đứng yên khi tốc độ 0")
    func shaderTime() {
        let spec = GeneratedBackground(speed: 0.5)
        let period = try! #require(spec.period)
        #expect(period == 240)
        #expect(spec.shaderTime(elapsed: 0) == 0)
        #expect(spec.shaderTime(elapsed: -5) == 0)
        #expect(spec.shaderTime(elapsed: .infinity) == 0)
        #expect(abs(spec.shaderTime(elapsed: 10) - 5) < 1e-9)
        let fourHours = 4 * 3_600.0
        #expect(fourHours.truncatingRemainder(dividingBy: period) == 0)
        #expect(abs(spec.shaderTime(elapsed: fourHours + 10) - spec.shaderTime(elapsed: 10)) < 1e-6)
        for elapsed in stride(from: 0.0, to: 50_000, by: 777.7) {
            let value = spec.shaderTime(elapsed: elapsed)
            #expect(value >= 0 && value < GeneratedBackground.basePeriod)
        }
        let still = GeneratedBackground(speed: 0)
        #expect(still.isStill)
        #expect(still.period == nil)
        #expect(still.shaderTime(elapsed: 1_000) == 0)
    }

    @Test("Sáu nền dựng sẵn: mã hợp lệ, không trùng, tên tiếng Việt, đủ tương phản với chữ trắng")
    func builtIns() {
        let ids = GeneratedBackground.builtIns.map(\.id)
        #expect(ids.count == 6)
        #expect(Set(ids).count == 6)
        let hex = Set("0123456789abcdef")
        for builtIn in GeneratedBackground.builtIns {
            #expect(builtIn.id.rawValue.count == 12 && builtIn.id.rawValue.allSatisfy { hex.contains($0) })
            #expect(!builtIn.name.isEmpty)
            #expect(!builtIn.background.isHardToRead(text: .white), "\(builtIn.name)")
            #expect(GeneratedBackground.builtIn(builtIn.id) == builtIn)
        }
        #expect(Set(GeneratedBackground.builtIns.map(\.background.style)) == Set(GeneratedBackground.Style.allCases))
    }

    @Test("Bộ màu theo Mẫu trình bày đạt tương phản 4,5:1 với chữ thân, với 20 mẫu sinh ngẫu nhiên")
    func derivedPalette() {
        var generator = SplitMix(seed: 2026)
        for _ in 0..<20 {
            var theme = Theme.fallback()
            func random() -> RGBA {
                RGBA(
                    red: UInt8(generator.next() % 256), green: UInt8(generator.next() % 256),
                    blue: UInt8(generator.next() % 256))
            }
            theme.slots.body.style.color = random()
            theme.background.color = random()
            let palette = GeneratedPalette.derived(from: theme)
            #expect(GeneratedBackground.paletteRange.contains(palette.count))
            let text = theme.slots.body.style.color
            if GeneratedBackground.relativeLuminance(text) > 0.4 {
                #expect(!GeneratedBackground(palette: palette).isHardToRead(text: text))
            } else {
                let darkest = palette.map(GeneratedBackground.relativeLuminance).min() ?? 0
                let ratio = GeneratedBackground.contrastRatio(
                    darkest * 0.8, GeneratedBackground.relativeLuminance(text))
                #expect(ratio >= 4.5 || palette.allSatisfy { $0 == .white })
            }
        }
    }

    @Test("Cảnh báo chữ khó đọc: nền trắng với chữ trắng")
    func hardToRead() {
        let bright = GeneratedBackground(palette: [.white, .white], dim: 0)
        #expect(bright.isHardToRead(text: .white))
        #expect(!GeneratedBackground().isHardToRead(text: .white))
    }
}

/// N7: Nền chuyển động trên cảnh đầu ra.
@MainActor @Suite("Nền chuyển động trên cảnh: đứng yên trên Cửa sổ phát, SceneActivity")
struct GeneratedBackgroundSceneTests {
    @MainActor struct World {
        let library = SampleLibrary()
        let sink = RecordingSink()
        let clock = FakeClock()
        let controller: ShowController

        init(spec: GeneratedBackground?) {
            if let spec {
                library.provider.generatedBackgrounds[library.media] = spec
            }
            controller = ShowController(
                provider: library.provider, sink: sink, resolver: SceneResolver(), log: InMemoryServiceLog(),
                clock: clock)
        }

        func video(_ scene: RenderScene?) -> VideoRef? {
            for layer in scene?.layers ?? [] {
                for case .video(let video, _, _) in layer.items {
                    return video
                }
            }
            return nil
        }
    }

    @Test("Nền ghim có stillOnBroadcast: Cửa sổ phát đứng ở giây 12, LED và màn nhắc vẫn chạy, vẫn lặp")
    func stillOnBroadcast() throws {
        let world = World(spec: GeneratedBackground())
        #expect(world.controller.send(.setLayerMedia(.background, world.library.media)) == .applied)
        let publication = try #require(world.sink.outputs.last)
        let program = try #require(world.video(publication.program))
        let broadcast = try #require(world.video(publication.broadcast))
        #expect(program.pausedAt == nil)
        #expect(program.loop)
        #expect(broadcast.pausedAt == GeneratedBackground.stillPosition)
        #expect(broadcast.playbackID == program.playbackID)

        let stillProgram = GeneratedBackground.stillMedia(
            in: publication.program, target: .program, provider: world.library.provider)
        let stillBroadcast = GeneratedBackground.stillMedia(
            in: publication.broadcast, target: .broadcast, provider: world.library.provider)
        #expect(stillProgram.isEmpty)
        #expect(stillBroadcast == [world.library.media])
        let context = SceneActivity.Context(sinceSceneChange: 60, stillGeneratedMedia: stillBroadcast)
        #expect(!SceneActivity.reasons(scene: publication.broadcast, context: context).contains(.video))
        #expect(
            SceneActivity.reasons(scene: publication.program, context: .init(sinceSceneChange: 60)).contains(.video))
    }

    @Test("Tắt stillOnBroadcast, hay video thường: Cửa sổ phát chạy như LED")
    func movesWhenAllowed() throws {
        for spec in [GeneratedBackground(stillOnBroadcast: false), nil] {
            let world = World(spec: spec)
            world.controller.send(.setLayerMedia(.background, world.library.media))
            let publication = try #require(world.sink.outputs.last)
            #expect(world.video(publication.broadcast)?.pausedAt == nil)
        }
    }

    @Test("Tốc độ 0: cảnh đứng yên trên mọi đầu ra")
    func stillEverywhere() throws {
        let world = World(spec: GeneratedBackground(speed: 0))
        world.controller.send(.setLayerMedia(.background, world.library.media))
        let publication = try #require(world.sink.outputs.last)
        let still = GeneratedBackground.stillMedia(
            in: publication.program, target: .program, provider: world.library.provider)
        #expect(still == [world.library.media])
    }

    @Test("Tạm dừng nền rồi bật Cửa sổ phát: vị trí tạm dừng thắng vị trí đứng yên")
    func pauseWins() throws {
        let world = World(spec: GeneratedBackground())
        world.controller.send(.setLayerMedia(.background, world.library.media))
        world.clock.advance(by: 5)
        world.controller.send(.setLayerMediaPaused(.background, true))
        let publication = try #require(world.sink.outputs.last)
        #expect(world.video(publication.broadcast)?.pausedAt == 5)
    }
}
