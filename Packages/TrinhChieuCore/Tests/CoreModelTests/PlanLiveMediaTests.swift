import Foundation
import Testing

@testable import CoreModel

/// Dòng Chương trình đang chạy khi media của mục ở trên lớp (Phuoc 2026-12-20) và tên riêng của mục media.
@Suite("Mục media đang chạy trên lớp, tên riêng mục media")
struct PlanLiveMediaTests {
    let clip: MediaID = "aaaaaaaaaaaa"
    let image: MediaID = "bbbbbbbbbbbb"
    let first = fixedID(901)
    let second = fixedID(902)
    let bg = fixedID(903)
    let start = Date(timeIntervalSince1970: 1_000)

    func plan() -> ServicePlan {
        ServicePlan(
            id: fixedID(900), title: "Chúa Nhật", date: "2026-12-20",
            items: [
                .media(PlanMediaItem(id: first, mediaID: clip, layer: .clip)),
                .media(PlanMediaItem(id: bg, mediaID: image, layer: .background)),
                .media(PlanMediaItem(id: second, mediaID: clip)),
            ])
    }

    @Test("Clip đang trên lớp: mục đầu tiên cùng tệp, hoặc mục ưu tiên")
    func clipMatchesItem() {
        let layers: [LayerKind: LayerState] = [.clip: .media(clip, startedAt: start)]
        #expect(PlanLiveMedia.hit(plan: plan(), layers: layers, preferred: [])?.itemID == first)
        #expect(PlanLiveMedia.hit(plan: plan(), layers: layers, preferred: [second])?.itemID == second)
        #expect(PlanLiveMedia.hit(plan: plan(), layers: layers, preferred: [])?.startedAt == start)
    }

    @Test("Nền chỉ khớp mục chọn đúng lớp Nền; không có media thì không có mục")
    func backgroundNeedsLayer() {
        let pinned: [LayerKind: LayerState] = [.background: .media(clip, startedAt: start)]
        #expect(PlanLiveMedia.hit(plan: plan(), layers: pinned, preferred: []) == nil)
        let own: [LayerKind: LayerState] = [.background: .media(image, startedAt: start)]
        #expect(PlanLiveMedia.hit(plan: plan(), layers: own, preferred: [])?.itemID == bg)
        #expect(PlanLiveMedia.hit(plan: plan(), layers: [:], preferred: []) == nil)
    }

    @Test("Hai lớp cùng khớp: lớp lên sau cùng thắng")
    func latestLayerWins() {
        let layers: [LayerKind: LayerState] = [
            .clip: .media(clip, startedAt: start),
            .background: .media(image, startedAt: start.addingTimeInterval(5)),
        ]
        #expect(PlanLiveMedia.hit(plan: plan(), layers: layers, preferred: [])?.itemID == bg)
    }

    @Test("Tên riêng mục media: ghi khi có, tệp cũ đọc được, rỗng là tên tệp")
    func titleCoding() throws {
        let named = PlanMediaItem(id: first, mediaID: clip, title: "Recap Help & Hope")
        let data = try JSONEncoder().encode(named)
        #expect(try JSONDecoder().decode(PlanMediaItem.self, from: data).title == "Recap Help & Hope")
        let plain = try JSONEncoder().encode(PlanMediaItem(id: first, mediaID: clip, title: ""))
        #expect(String(decoding: plain, as: UTF8.self).contains("title") == false)
        let old = #"{"id":"\#(first.uuidString)","mediaID":"aaaaaaaaaaaa"}"#
        let decoded = try JSONDecoder().decode(PlanMediaItem.self, from: Data(old.utf8))
        #expect(decoded.title == nil)
        #expect(decoded.displayTitle(fallback: "Recap.mp4") == "Recap.mp4")
        #expect(named.displayTitle(fallback: "Recap.mp4") == "Recap Help & Hope")
        #expect(PlanMediaItem(id: first, mediaID: clip, title: "  ").displayTitle(fallback: "a.mp4") == "a.mp4")
    }
}
