import CoreModel
import Foundation
import LibraryStore
import SwiftUI
import Testing

@testable import TrinhChieu

@Suite("Tìm mọi thứ: nối với ứng dụng (T1.25 PR 5)")
@MainActor
struct EverythingSearchUITests {
    private func makeEnvironment() throws -> (AppEnvironment, UserDefaults, String) {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        return (AppEnvironment(settings: SettingsStore(defaults: defaults)), defaults, suite)
    }

    @Test("Gợi ý tên sách điền vào ô; mẫu trình bày không có hành động")
    func fillAndTheme() throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        let book = EverythingRow(group: .scripture, target: .bookCompletion(text: "Lu-ca "), title: "Lu-ca")
        let theme = EverythingRow(group: .themes, target: .theme(id: UUID()), title: "Giáng Sinh đỏ ấm")
        #expect(environment.performEverything(book, secondary: false) == .fill("Lu-ca "))
        #expect(environment.performEverything(theme, secondary: true) == .unavailable)
    }

    @Test("Chưa mở thư viện: media, bài hát, câu Kinh Thánh báo không làm được; tìm trả rỗng")
    func unavailableWithoutLibrary() async throws {
        let (environment, defaults, suite) = try makeEnvironment()
        defer { defaults.removePersistentDomain(forName: suite) }
        let rows = [
            EverythingRow(group: .clip, target: .media(MediaID("0123456789ab")), title: "Phim.mov"),
            EverythingRow(group: .songs, target: .presentation(id: UUID()), title: "Ân điển"),
            EverythingRow(
                group: .scripture, target: .scripture(translation: "vi1925", reference: "Giăng 3:16"),
                title: "Giăng 3:16"),
        ]
        for row in rows {
            #expect(environment.performEverything(row, secondary: false) == .unavailable)
        }
        #expect(await environment.searchEverything("giang sinh") == .empty)
    }

    @Test("Nhóm có nhãn tiếng Việt; nhóm media có nhãn lớp, nhóm nội dung không")
    func groupLabels() {
        for group in EverythingGroup.allCases {
            #expect(!group.title.isEmpty)
            #expect((group.layerTag != nil) == (group.column == .media))
        }
        #expect(EverythingGroup.clip.layerTag == .clip)
        #expect(EverythingGroup.audio.layerTag == .audio)
    }

    @Test("Tô chữ khớp: đoạn khớp mang màu nhấn, phần còn lại giữ nguyên")
    func highlight() {
        let attributed = EverythingHighlight.text("Đêm Giáng Sinh", terms: ["giang"])
        let colored = attributed.runs.filter { $0.foregroundColor == Palette.accent }
        #expect(colored.count == 1)
        if let run = colored.first {
            #expect(String(attributed[run.range].characters) == "Giáng")
        }
        #expect(String(attributed.characters) == "Đêm Giáng Sinh")
    }
}
