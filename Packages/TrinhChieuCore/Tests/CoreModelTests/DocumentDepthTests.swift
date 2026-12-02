import CorruptCorpus
import Foundation
import Testing

@testable import CoreModel

/// TR.6: tài liệu JSON lồng quá sâu bị từ chối trước khi phân tích đệ quy.
@Suite("Tài liệu JSON lồng sâu")
struct DocumentDepthTests {
    @Test("JSON bệnh lý: lỗi có kiểu, không tràn ngăn xếp; tài liệu thường vẫn qua")
    func pathologicalJSON() throws {
        let deepVariants = CorruptCorpus.pathologicalJSON().filter { $0.name.hasSuffix("-sau") }
        #expect(deepVariants.count == 2)
        for variant in deepVariants {
            #expect(throws: DocumentError.self, "\(variant)") {
                _ = try DocumentMigration.migrate(variant.data, kind: .presentation)
            }
        }
        let normal = Data(#"{"schemaVersion": 1, "a": [[{"b": "[[[{{{\\\"]]"}]]}"#.utf8)
        #expect(!DocumentMigration.exceedsDepth(normal, limit: 4))
        #expect(DocumentMigration.exceedsDepth(normal, limit: 3))
        let deep = Data((String(repeating: "[", count: 257) + String(repeating: "]", count: 257)).utf8)
        #expect(DocumentMigration.exceedsDepth(deep, limit: DocumentMigration.maxDepth))
    }
}
