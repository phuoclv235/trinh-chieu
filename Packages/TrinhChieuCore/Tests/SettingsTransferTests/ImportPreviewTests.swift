import Foundation
import Testing

@testable import SettingsTransfer

@Suite("Xem trước khi nhập cấu hình")
struct ImportPreviewTests {
    let current: [SettingsEntry] = [
        SettingsEntry(
            id: "secret.gemini", group: .apiKeys, title: "Khoá Gemini", value: .string("AIzaSyOldOldOldOldZ9Y8"),
            isSecret: true),
        SettingsEntry(
            id: "defaults.interpretation.eventContexts", group: .interpretation, title: "Bối cảnh buổi nhóm",
            value: .stringMap(["p1": "cũ", "p9": "chỉ có trên máy"])),
        SettingsEntry(
            id: "defaults.interpretation.overlay", group: .interpretation, title: "Hiệu ứng phụ đề trên LED",
            value: .bool(true)),
    ]

    @Test("Phân loại thêm mới, ghi đè, giữ nguyên; bỏ mục bản này không biết")
    func kinds() {
        let known = Set(Sample.bundle.entries.map(\.id)).subtracting(["defaults.stage.textScale"])
        let preview = ImportPreview(bundle: Sample.bundle, current: current, known: known)
        let kinds = Dictionary(uniqueKeysWithValues: preview.changes.map { ($0.id, $0.kind) })
        #expect(kinds["secret.gemini"] == .replaced)
        #expect(kinds["defaults.interpretation.eventContexts"] == .replaced)
        #expect(kinds["defaults.interpretation.overlay"] == .unchanged)
        #expect(kinds["app.zoomSource"] == .added)
        #expect(kinds["defaults.stage.textScale"] == nil)
        #expect(preview.unknownCount == 1)
        #expect(preview.groups == [.apiKeys, .interpretation, .zoom])
    }

    @Test("Khoá bí mật chỉ hiện 4 ký tự cuối, không bao giờ nguyên văn")
    func secretMasking() throws {
        let preview = ImportPreview(bundle: Sample.bundle, current: current)
        let line = try #require(preview.changes.first { $0.id == "secret.gemini" }).summary
        #expect(line.contains("••••A1B2"))
        #expect(line.contains("••••Z9Y8"))
        #expect(!line.contains("AIzaSy"))
        #expect(ImportChange.describe(.string("ngan"), secret: true) == "••••")
    }

    @Test("Bối cảnh buổi nhóm gộp vào bối cảnh đang có, tệp thắng, mục chỉ có trên máy giữ lại")
    func mergeContexts() throws {
        let preview = ImportPreview(bundle: Sample.bundle, current: current)
        let entries = preview.entriesToApply(groups: [.interpretation])
        let contexts = try #require(entries.first { $0.id == "defaults.interpretation.eventContexts" })
        guard case .stringMap(let map) = contexts.value else {
            Issue.record("Sai kiểu")
            return
        }
        #expect(map["p1"] == "Buổi nhóm Chúa Nhật, Mục sư khách từ Singapore")
        #expect(map["p2"] == "Thánh ca")
        #expect(map["p9"] == "chỉ có trên máy")
        let line = try #require(preview.changes.first { $0.id == contexts.id }).summary
        #expect(line.contains("thêm 1, ghi đè 1, giữ 1"))
    }

    @Test("Chỉ ghi nhóm đã chọn và bỏ mục không đổi")
    func selectedGroupsOnly() {
        let preview = ImportPreview(bundle: Sample.bundle, current: current)
        #expect(preview.entriesToApply(groups: []).isEmpty)
        let ids = Set(preview.entriesToApply(groups: [.apiKeys, .interpretation]).map(\.id))
        #expect(ids == ["secret.gemini", "defaults.interpretation.eventContexts"])
        #expect(preview.hasEffect(in: .interpretation))
    }

    @Test("Mã trùng trong tệp chỉ lấy mục đầu")
    func duplicateIDs() {
        var bundle = Sample.bundle
        bundle.entries.append(
            SettingsEntry(id: "secret.gemini", group: .apiKeys, title: "Trùng", value: .string("khac"), isSecret: true))
        let preview = ImportPreview(bundle: bundle, current: [])
        #expect(preview.changes.filter { $0.id == "secret.gemini" }.count == 1)
    }
}
