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

/// Nguồn ngẫu nhiên giả: mỗi lần gọi trả byte khác nhau, đoán trước được.
final class FakeNodeRandom: @unchecked Sendable {
    private let lock = NSLock()
    private var counter: UInt8 = 0

    func bytes(_ count: Int) -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return (0..<count).map { _ in
            counter &+= 37
            return counter
        }
    }
}

/// Bộ sinh UUID giả: 00000000-0000-0000-0000-000000000001, ...002, ...
final class FakeUUIDs: @unchecked Sendable {
    private let lock = NSLock()
    private var counter = 0

    func next() -> UUID {
        lock.lock()
        defer { lock.unlock() }
        counter += 1
        let tail = String(counter, radix: 16)
        let text = "00000000-0000-0000-0000-" + String(repeating: "0", count: 12 - tail.count) + tail
        return UUID(uuidString: text) ?? UUID()
    }
}

/// Đồng hồ giả cho `SSEFanout` và mốc `t3`.
final class FakeNodeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Date

    init(_ start: Date = NodeFixtures.t0) {
        value = start
    }

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        value += seconds
        lock.unlock()
    }
}

extension NodeFixtures {
    static let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    static let masterID = UUID(uuidString: "DDDDDDDD-0000-0000-0000-000000000004")!
    static let nodeA = NodeID(UUID(uuidString: "0000000A-0000-0000-0000-00000000000A")!)
    static let nodeB = NodeID(UUID(uuidString: "0000000B-0000-0000-0000-00000000000B")!)
    static let app = NodeAppInfo(version: "1.0", build: "100")

    static func node(_ index: Int) -> NodeID {
        let tail = String(index, radix: 16)
        let text = "11111111-0000-0000-0000-" + String(repeating: "0", count: 12 - tail.count) + tail
        return NodeID(UUID(uuidString: text)!)
    }

    static func display(_ id: String) -> NodeDisplay {
        NodeDisplay(id: id, name: "Màn " + id, pixelSize: .fullHD, refreshRate: 60)
    }

    static func publication(_ program: UInt64, stage: UInt64, text: String = "") -> ScenePublication {
        ScenePublication(
            program: scene(program, [textLayer("P\(program)" + text)]),
            stage: scene(stage, [textLayer("S\(stage)" + text)])
        )
    }
}

/// Thư mục tạm riêng cho một test; gọi `remove()` khi xong.
struct TemporaryDirectory {
    let url: URL

    init(_ label: String = "node-media") {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("tc-\(label)-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    /// Thư mục bộ đệm bên trong (để kiểm không có tệp nào ghi ra ngoài nó).
    var cache: URL { url.appendingPathComponent("cache", isDirectory: true) }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// Mọi tệp dưới thư mục tạm, đường dẫn tương đối, đã xếp.
    func allFiles() -> [String] {
        let base = url.standardizedFileURL.path
        guard let walker = FileManager.default.enumerator(atPath: base) else {
            return []
        }
        var result: [String] = []
        while let next = walker.nextObject() as? String {
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: base + "/" + next, isDirectory: &isDirectory),
                !isDirectory.boolValue
            {
                result.append(next)
            }
        }
        return result.sorted()
    }
}

extension NodeFixtures {
    static func item(
        _ id: String, bytes: Int, etag: String? = nil, priority: MediaSyncPriority = .rest, ext: String = "mp4"
    ) -> MediaManifestItem {
        MediaManifestItem(
            id: MediaID(id), fileExtension: ext, byteCount: bytes, etag: etag ?? "\(bytes)-1", priority: priority)
    }

    static func cached(
        _ id: String, bytes: Int, etag: String? = nil, used: TimeInterval = 0, ext: String = "mp4"
    ) -> MediaCacheEntry {
        MediaCacheEntry(
            id: MediaID(id), fileExtension: ext, byteCount: bytes, etag: etag ?? "\(bytes)-1",
            lastUsed: t0 + used)
    }

    /// Nội dung tệp giả tất định.
    static func payload(_ count: Int, seed: UInt8 = 7) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31) &+ seed })
    }
}
