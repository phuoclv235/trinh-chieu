import CoreModel
import Foundation

@testable import NodeSync

/// Bộ sinh số giả ngẫu nhiên có hạt giống (SplitMix64), để test lặp lại được.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum NodeFixtures {
    static let canvas = PixelSize.fullHD
    static let frame = PixelRect(size: canvas)
    static let epochA = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    static let epochB = UUID(uuidString: "BBBBBBBB-0000-0000-0000-000000000002")!
    static let regionKey = UUID(uuidString: "CCCCCCCC-0000-0000-0000-000000000003")!

    static let style = ResolvedTextStyle(
        fontFamily: "system", fontWeight: 400, fontSize: 64, color: .white, alignment: .center,
        verticalAlignment: .middle, lineHeight: 1.2, letterSpacing: 0, stroke: .none, shadow: .none, box: .none
    )

    static func textLayer(_ text: String, key: UUID? = nil) -> RenderLayer {
        let block = TextBlock(string: text, style: style, autoFit: .none)
        return RenderLayer(
            kind: .slide, contentID: UUID(hashing: "text:" + text), items: [.text(block, frame: frame)], key: key)
    }

    static func imageLayer(_ id: MediaID, kind: LayerKind = .background, key: UUID? = nil) -> RenderLayer {
        RenderLayer(
            kind: kind, contentID: id.contentUUID, items: [.image(MediaRef(id: id), frame: frame, fit: .fill)], key: key
        )
    }

    static func videoLayer(_ id: MediaID) -> RenderLayer {
        let video = VideoRef(
            media: MediaRef(id: id), loop: true, muted: false, playbackID: UUID(hashing: "play:" + id.rawValue),
            startedAt: Date(timeIntervalSince1970: 1_800_000_000.123)
        )
        return RenderLayer(kind: .clip, contentID: id.contentUUID, items: [.video(video, frame: frame, fit: .fit)])
    }

    static func inputLayer(_ id: InputSourceID) -> RenderLayer {
        RenderLayer(
            kind: .zoom, contentID: UUID(hashing: "input:" + id.rawValue),
            items: [.input(InputRef(id: id), frame: frame, fit: .fit)])
    }

    static func scene(_ revision: UInt64, _ layers: [RenderLayer]) -> RenderScene {
        RenderScene(revision: revision, canvasSize: canvas, layers: layers)
    }

    static func json(
        _ scene: RenderScene,
        target: OutputTarget = .program,
        epoch: UUID = epochA,
        sentAt: Date = Date(timeIntervalSince1970: 1_800_000_000)
    ) -> String {
        let envelope = NodeSceneEnvelope(epoch: epoch, target: target, scene: scene, sentAt: sentAt)
        return NodeCoding.encodeLine(envelope) ?? ""
    }
}
