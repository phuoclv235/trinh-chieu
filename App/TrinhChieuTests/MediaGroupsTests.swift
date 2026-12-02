import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Nhóm media và nhập tệp")
struct MediaGroupsTests {
    private func info(_ id: String, _ tags: [String]) -> MediaAssetInfo {
        MediaAssetInfo(
            id: MediaID(id), kind: .image, originalName: id + ".jpg", fileExtension: "jpg", tags: tags,
            importedAt: Date(timeIntervalSince1970: 0))
    }

    @Test("Nhóm lấy từ thẻ và nhóm rỗng, sắp theo tên; lọc theo nhóm; tên gọn")
    func groups() {
        let media = [info("aaaaaaaaaaaa", ["Thông báo"]), info("bbbbbbbbbbbb", ["Nền thờ phượng", "Thông báo"])]
        #expect(MediaGroups.all(media, empty: ["Đếm ngược"]) == ["Đếm ngược", "Nền thờ phượng", "Thông báo"])
        #expect(MediaGroups.filter(media, group: "Nền thờ phượng").map(\.id.rawValue) == ["bbbbbbbbbbbb"])
        #expect(MediaGroups.filter(media, group: nil).count == 2)
        #expect(MediaGroups.normalized("  Nền   thờ phượng ") == "Nền thờ phượng")
        #expect(MediaGroups.normalized("   ") == nil)
        #expect(MediaGroups.normalized(String(repeating: "a", count: 99))?.count == 40)
    }

    @Test("Thư mục: lấy tệp media cả trong thư mục con, bỏ tệp ẩn và tệp lạ")
    func folderFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sub = root.appendingPathComponent("con")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        for name in ["a.jpg", "con/b.mp4", "con/c.m4a", "ghi-chu.txt", ".an.png"] {
            try Data([0]).write(to: root.appendingPathComponent(name))
        }
        let names = MediaGroups.mediaFiles(in: [root]).map(\.lastPathComponent).sorted()
        #expect(names == ["a.jpg", "b.mp4", "c.m4a"])
        #expect(MediaGroups.mediaFiles(in: [root.appendingPathComponent("khong-co")]).isEmpty)
        #expect(MediaGroups.mediaFiles(in: [root], limit: 2).count == 2)
    }
}
