import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("Khoá màu gửi máy con (TV.7 PR 2)")
struct NodeInputChromaTests {
    @Test("Mục nguồn mang khoá màu khứ hồi; không khoá thì JSON không có trường; trường hỏng thì nil")
    func roundTrip() throws {
        let item = NodeInputItem(
            id: InputSourceID("camera-a"), width: 1920, height: 1080, fps: 30, chroma: ChromaKey(similarity: 0.3))
        let decoded = try JSONDecoder().decode(NodeInputItem.self, from: try JSONEncoder().encode(item))
        #expect(decoded == item)
        let plain = NodeInputItem(id: InputSourceID("camera-a"), width: 1920, height: 1080, fps: 30)
        #expect(!String(decoding: try JSONEncoder().encode(plain), as: UTF8.self).contains("chroma"))
        let broken = #"{"id":"camera-a","width":1920,"height":1080,"fps":30,"chroma":7}"#
        let lenient = try JSONDecoder().decode(NodeInputItem.self, from: Data(broken.utf8))
        #expect(lenient.chroma == nil && lenient.width == 1920)
    }
}
