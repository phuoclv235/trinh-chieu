import CoreModel
import Foundation
import Testing

@testable import NodeSync

private typealias F = NodeFixtures

@Suite("TM.3: Danh sách cần có")
struct MediaManifestTests {
    private func facts(_ table: [String: Int]) -> (MediaID) -> MediaFileFacts? {
        { id in
            table[id.rawValue].map {
                MediaFileFacts(fileExtension: "mp4", byteCount: $0, modifiedAt: Date(timeIntervalSince1970: 1_000.5))
            }
        }
    }

    @Test("Mã hoá vòng; JSON thật")
    func roundTrip() throws {
        let manifest = MediaManifest(
            version: 3,
            items: [F.item("a1b2c3d4e5f6", bytes: 1_048_576, priority: .onAir), F.item("l-0a1b2c3d4e", bytes: 20)],
            fonts: ["BeVietnamPro-Bold"], wholeLibrary: false)
        let line = try #require(NodeCoding.encodeLine(manifest))
        print("TM3-JSON manifest " + line)
        let decoded = try #require(NodeCoding.decode(MediaManifest.self, from: line))
        #expect(decoded == manifest)
        #expect(decoded.droppedItems == 0)
        let notice = try #require(NodeCoding.encodeLine(NodeManifestNotice(version: 3)))
        #expect(notice == #"{"version":3}"#)
    }

    @Test("Giải mã khoan dung: mục hỏng bị bỏ, ưu tiên lạ là rest, phông lạ bị bỏ")
    func lenient() throws {
        let json = """
            {"version":2,"items":[
            {"id":"ok1","fileExtension":"mp4","byteCount":5,"etag":"5-1","priority":"onAir"},
            {"fileExtension":"mp4","byteCount":5},
            {"id":"neg","fileExtension":"mp4","byteCount":-1},
            {"id":"ext","fileExtension":"m/p4","byteCount":1},
            {"id":"../x","fileExtension":"mp4","byteCount":1},
            {"id":"part","fileExtension":"part","byteCount":1},
            7, "rác", null,
            {"id":"ok2","fileExtension":"jpg","byteCount":0,"priority":"later","thêm":true}
            ],"fonts":["A",3,"B"],"future":{"x":1}}
            """
        let manifest = try #require(NodeCoding.decode(MediaManifest.self, from: json))
        #expect(manifest.items.map(\.id) == [MediaID("ok1"), MediaID("ok2")])
        #expect(manifest.items[1].priority == .rest)
        #expect(manifest.items[1].etag == "")
        #expect(manifest.droppedItems == 8)
        #expect(manifest.fonts == ["A", "B"])
        #expect(manifest.wholeLibrary == false)
        #expect(NodeCoding.decode(MediaManifest.self, from: "{\"items\":[]}") == nil)
        #expect(NodeCoding.decode(MediaManifest.self, from: "không phải JSON") == nil)
    }

    @Test("Trần 20 000 mục, 500 phông khi dựng và khi giải mã")
    func caps() throws {
        let items = (0..<(MediaManifest.maxItems + 5)).map { F.item("m\($0)", bytes: 1) }
        let fonts = (0..<(MediaManifest.maxFonts + 1)).map { "F\($0)" }
        let built = MediaManifest(version: 1, items: items, fonts: fonts)
        #expect(built.items.count == MediaManifest.maxItems)
        #expect(built.fonts.count == MediaManifest.maxFonts)
        #expect(built.truncated)

        // Giải mã một danh sách dài hơn trần (máy chủ không tin được): cắt, bật truncated.
        var raw = #"{"version":1,"items":["#
        raw += items.map { #"{"id":"\#($0.id.rawValue)","fileExtension":"mp4","byteCount":1}"# }
            .joined(separator: ",")
        raw += "]}"
        let decoded = try #require(NodeCoding.decode(MediaManifest.self, from: raw))
        #expect(decoded.items.count == MediaManifest.maxItems)
        #expect(decoded.truncated)

        let ids = (0..<(MediaManifest.maxItems + 3)).map { MediaID("r\($0)") }
        let fact = MediaFileFacts(fileExtension: "jpg", byteCount: 1, modifiedAt: F.t0)
        let result = MediaManifestBuilder.build(onAir: [], next: [], rest: ids, facts: { _ in fact })
        #expect(result.manifest.items.count == MediaManifest.maxItems)
        #expect(result.manifest.truncated)
    }

    @Test("Builder: trùng giữ ưu tiên cao nhất, thứ tự gặp, media không tra được bị bỏ và đếm")
    func builder() {
        let result = MediaManifestBuilder.build(
            onAir: ["b", "a", "b"],
            next: ["c", "a", "x"],
            rest: ["d", "c", "b", "../bad", "e"],
            facts: facts(["a": 1, "b": 2, "c": 3, "d": 4, "e": 5]),
            fonts: ["F1", "", "F1", "F2"])
        let manifest = result.manifest
        #expect(manifest.items.map(\.id.rawValue) == ["b", "a", "c", "d", "e"])
        let priorities: [MediaSyncPriority] = [.onAir, .onAir, .next, .rest, .rest]
        #expect(manifest.items.map(\.priority) == priorities)
        #expect(manifest.items[0].etag == "2-1000500")
        #expect(manifest.fonts == ["F1", "F2"])
        #expect(manifest.version == 1)
        #expect(result.unresolvedCount == 2)
        #expect(result.unresolved == [MediaID("x"), MediaID("../bad")])
    }

    @Test("Builder: version chỉ tăng khi nội dung đổi")
    func version() {
        let table = facts(["a": 1, "b": 2])
        let first = MediaManifestBuilder.build(onAir: ["a"], next: [], rest: ["b"], facts: table).manifest
        #expect(first.version == 1)
        let same = MediaManifestBuilder.build(onAir: ["a"], next: [], rest: ["b"], facts: table, previous: first)
        #expect(same.manifest.version == 1)
        let reordered = MediaManifestBuilder.build(
            onAir: ["b"], next: [], rest: ["a"], facts: table, previous: same.manifest)
        #expect(reordered.manifest.version == 2)
        let grown = MediaManifestBuilder.build(
            onAir: ["b"], next: [], rest: ["a"], facts: facts(["a": 1, "b": 3]), previous: reordered.manifest)
        #expect(grown.manifest.version == 3)
        let whole = MediaManifestBuilder.build(
            onAir: ["b"], next: [], rest: ["a"], facts: facts(["a": 1, "b": 3]), wholeLibrary: true,
            previous: grown.manifest)
        #expect(whole.manifest.version == 4)
    }

    @Test("etag tất định; ngày không hữu hạn không sập")
    func etag() {
        let date = Date(timeIntervalSince1970: 1_800_000_000.1234)
        #expect(MediaManifestBuilder.etag(byteCount: 10, modifiedAt: date) == "10-1800000000123")
        #expect(MediaManifestBuilder.etag(byteCount: 10, modifiedAt: .distantFuture).hasPrefix("10-"))
        #expect(MediaManifestBuilder.etag(byteCount: 0, modifiedAt: Date(timeIntervalSince1970: .nan)) == "0-0")
    }

    @Test("Mã media của một cảnh: ảnh và video, không trùng, theo thứ tự")
    func sceneMedia() {
        let scene = F.scene(
            1,
            [
                F.imageLayer("nen"), F.textLayer("Chữ"), F.videoLayer("clip"), F.imageLayer("nen", kind: .slide),
                F.inputLayer(InputSourceID("zoom")),
            ])
        #expect(MediaManifestBuilder.mediaIDs(in: scene) == [MediaID("nen"), MediaID("clip")])
    }

    @Test("Luật tên tệp")
    func fileNames() {
        #expect(MediaFileName.completeName("a1b2c3d4e5f6", "mp4") == "a1b2c3d4e5f6.mp4")
        #expect(MediaFileName.completeName("l-0a_b", "JPG") == "l-0a_b.JPG")
        for bad in ["", "../x", "a/b", "a\\b", ".", "..", "a b", "ả", String(repeating: "a", count: 129)] {
            #expect(MediaFileName.completeName(MediaID(bad), "mp4") == nil, "\(bad)")
            #expect(MediaFileName.partialName(MediaID(bad)) == nil, "\(bad)")
        }
        for bad in ["", "part", "PART", "tmp", "m.p4", "mp4/", "abcdefghijk"] {
            #expect(MediaFileName.completeName("ok", bad) == nil, "\(bad)")
        }
        #expect(MediaFileName.completeName("index", "json") == nil)
        #expect(MediaFileName.completeName("INDEX", "JSON") == nil)
    }
}
