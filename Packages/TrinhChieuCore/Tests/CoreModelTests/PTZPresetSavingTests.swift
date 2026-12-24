import CoreModel
import Foundation
import Testing

@Suite("Lưu vị trí nhớ camera PTZ")
struct PTZPresetSavingTests {
    @Test("Tên mới lấy số trống nhỏ nhất; trùng tên thì ghi đè số cũ")
    func saving() throws {
        let start = [PTZPreset(number: 0, name: "Bục giảng"), PTZPreset(number: 2, name: "Ban hát")]
        let first = try #require(PTZPreset.saving(name: "Toàn cảnh", thumbnail: "a.jpg", into: start))
        #expect(first.preset.number == 1 && !first.replaced)
        #expect(first.list.map(\.number) == [0, 1, 2])
        let again = try #require(PTZPreset.saving(name: "ban HÁT", thumbnail: "b.jpg", into: first.list))
        #expect(again.preset.number == 2 && again.replaced)
        #expect(again.list.count == 3 && again.list[2].thumbnail == "b.jpg")
    }

    @Test("Đủ 128 vị trí thì không lưu thêm tên mới, vẫn ghi đè được")
    func full() {
        let all = (0...127).map { PTZPreset(number: $0, name: "Góc \($0)") }
        #expect(PTZPreset.saving(name: "Mới", thumbnail: nil, into: all) == nil)
        #expect(PTZPreset.saving(name: "Góc 5", thumbnail: nil, into: all)?.preset.number == 5)
    }

    @Test("Tên tệp hình thu nhỏ trơn, đọc lại được qua bộ lọc tên tệp")
    func fileName() {
        let id = UUID()
        let name = PTZPreset.thumbnailFileName(device: id, number: 7)
        #expect(PTZPreset(number: 7, name: "x", thumbnail: name).thumbnail == name)
        #expect(ExternalDevice(name: "c", link: VISCAProfile.sony.link(host: "192.168.1.60")).isPTZCamera)
        #expect(!ExternalDevice(name: "m", link: .midi(device: "Wing")).isPTZCamera)
    }
}
