import ComposeAssistant
import Foundation
import Importers
import LiveCaption
import Testing

/// Tệp mẫu đầu cuối: kết quả của trợ lý (dạng `compose-draft`) phải đúng tệp `.mong-doi` cạnh tệp mẫu.
@Suite("Trợ lý soạn: tệp mẫu đầu cuối")
struct FixtureTests {
    static let lyricsNames = [
        "01-nhan-ngoac-vuong", "02-nhan-tran", "03-danh-so", "04-khong-nhan-khoi-lap", "05-thu-tu", "06-hop-am",
        "07-dau-lap", "08-khoi-lien", "09-khoi-lien-khong-lap", "10-song-ngu-doan", "11-song-ngu-ca-bai",
        "12-rac-va-dong-dai", "13-day-du-doan",
    ]
    static let planNames = [
        "01-gon", "02-co-gio", "03-khong-gio", "04-gach-dau-dong", "05-viet-tat", "06-zalo", "07-tieng-anh",
        "08-lon-xon",
    ]

    func text(_ path: String) throws -> String {
        PastedText.decode(try Data(contentsOf: try fixtureURL(path)))
    }

    @Test("Lời bài hát ra đúng tệp mong đợi", arguments: lyricsNames)
    func lyrics(name: String) throws {
        let output = ComposeReport.lyrics(LyricsComposer.compose(try text("loi/\(name).txt")))
        let expected = try text("loi/\(name).mong-doi")
        #expect(output == expected)
    }

    @Test("Chương trình ra đúng tệp mong đợi", arguments: planNames)
    func plan(name: String) throws {
        let songs = try Data(contentsOf: try fixtureURL("chuong-trinh/danh-muc.json"))
        let entries = try JSONDecoder().decode([SongCatalog.Entry].self, from: songs)
        let counts = try Data(contentsOf: try fixtureURL("chuong-trinh/gioi-han.json"))
        let bounds = ScriptureBounds(verseCounts: try JSONDecoder().decode([String: [Int]].self, from: counts))
        let draft = PlanComposer.compose(
            try text("chuong-trinh/\(name).txt"), catalog: SongCatalog(entries: entries), bounds: bounds,
            options: PlanComposeOptions(today: "2026-12-10"))
        let expected = try text("chuong-trinh/\(name).mong-doi")
        #expect(ComposeReport.plan(draft) == expected)
    }
}
