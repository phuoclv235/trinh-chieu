import CorruptCorpus
import Foundation
import Testing

@testable import SettingsTransfer

@Suite("TM.11 PR 2: gói cài đặt gửi máy dự phòng")
struct StandbySettingsTests {
    private func bundle(_ entries: [SettingsEntry], version: Int = 1) -> SettingsBundle {
        SettingsBundle(
            version: version, createdAt: Date(timeIntervalSince1970: 0), sourceDevice: "Máy", appVersion: "1",
            entries: entries)
    }

    /// Thêm nhóm mới vào `SettingsGroup` thì `StandbySettings.isShared` không biên dịch được, và bảng này đỏ: phải quyết
    /// định cả hai nơi có gửi nhóm đó cho máy dự phòng qua đường chưa mã hoá hay không.
    @Test("Mọi nhóm đã được quyết định gửi hay không")
    func coverage() {
        let sent: Set<SettingsGroup> = [.interpretation, .zoom, .lighting, .general]
        let kept: Set<SettingsGroup> = [.apiKeys]
        #expect(sent.isDisjoint(with: kept))
        #expect(sent.union(kept) == Set(SettingsGroup.allCases), "Nhóm mới: quyết định ở StandbySettings.isShared")
        #expect(Set(StandbySettings.sharedGroups) == sent)
    }

    @Test("Khoá bí mật không bao giờ đi, kể cả xếp nhầm nhóm; lọc cả lúc gửi lẫn lúc nhận")
    func secrets() throws {
        let entries = [
            SettingsEntry(
                id: "secret.gemini", group: .apiKeys, title: "Khoá", value: .string("BI-MAT"), isSecret: true),
            SettingsEntry(id: "la", group: .apiKeys, title: "Khoá", value: .string("BI-MAT")),
            SettingsEntry(id: "x", group: .general, title: "Nhầm", value: .string("BI-MAT"), isSecret: true),
            SettingsEntry(id: "Secret.y", group: .zoom, title: "Nhầm", value: .string("BI-MAT")),
            SettingsEntry(id: "app.keyBindings", group: .general, title: "Phím tắt", value: .json(Data([1, 2]))),
        ]
        let data = try #require(StandbySettings.encode(bundle(entries)))
        #expect(!String(decoding: data, as: UTF8.self).contains("BI-MAT"))
        #expect(StandbySettings.decode(data)?.entries.map(\.id) == ["app.keyBindings"])
        let raw = try SettingsBundle.encoder().encode(bundle(entries))
        #expect(StandbySettings.decode(raw)?.entries.map(\.id) == ["app.keyBindings"])
    }

    @Test("Thân hỏng, quá trần, bản mới hơn: không đọc, không sập")
    func damaged() throws {
        let entry = SettingsEntry(id: "a", group: .general, title: "A", value: .bool(true))
        #expect(StandbySettings.decode(try SettingsBundle.encoder().encode(bundle([entry], version: 2))) == nil)
        let huge = SettingsEntry(
            id: "a", group: .general, title: "A", value: .string(String(repeating: "a", count: 1 << 20)))
        #expect(StandbySettings.encode(bundle([huge])) == nil)
        let data = try #require(StandbySettings.encode(bundle([entry])))
        for variant in CorruptCorpus.variants(of: data, seed: 3) {
            _ = StandbySettings.decode(variant.data)
        }
        #expect(StandbySettings.decode(data.prefix(data.count / 2)) == nil)
    }
}
