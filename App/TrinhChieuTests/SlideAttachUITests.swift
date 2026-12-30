import CoreModel
import Foundation
import LibraryStore
import Testing

@testable import TrinhChieu

@Suite("Gắn vào trang từ màn Trực tiếp trên Mac (T1.29)")
@MainActor struct SlideAttachUITests {
    private let target = AppEnvironment.SlideAttachTarget(
        presentationID: UUID(), slideID: UUID(), label: "03 · Điệp khúc")

    @Test("Dòng gợi ý khi kéo theo thứ sẽ gắn")
    func hints() {
        let media = MediaID("nen.jpg")
        #expect(AppEnvironment.slideAttachTitle(.ownBackground(media, kind: .image)) == "Nền riêng của trang")
        #expect(AppEnvironment.slideAttachTitle(.action(.setLayerMedia(.background, media))) == "Hành động: ghim nền")
        #expect(AppEnvironment.slideAttachTitle(.action(.setLayerMedia(.overlay, media))) == "Hành động: lớp phủ")
        #expect(AppEnvironment.slideAttachTitle(.action(.playAudio(media, loop: false))) == "Hành động: phát nhạc")
        #expect(AppEnvironment.slideAttachTitle(.action(.setLook(.program, lookID: UUID()))) == "Hành động: đổi Cảnh")
    }

    @Test("Lời báo theo đường lưu: thư viện, nháp, trang đang chiếu")
    func notices() {
        let library = SlideEditOutcome(
            presentationID: target.presentationID, destination: .library, previousPresentation: nil,
            previousDraft: nil, resultFingerprint: "")
        var draft = library
        draft.destination = .draft
        #expect(
            AppEnvironment.slideEditNotice(library, target: target, verb: "gắn", isLive: false)
                == "Đã gắn vào trang 03 · Điệp khúc")
        #expect(
            AppEnvironment.slideEditNotice(library, target: target, verb: "gắn", isLive: true)
                == "Đã gắn vào trang 03 · Điệp khúc. Chạy từ lần trang lên màn kế tiếp")
        #expect(
            AppEnvironment.slideEditNotice(draft, target: target, verb: "gắn", isLive: true)
                == "Trang đang trên màn: đã giữ ở bản nháp")
        #expect(
            AppEnvironment.slideEditNotice(draft, target: target, verb: "gắn", isLive: false)
                == "Đã gắn vào bản nháp. Mở Soạn thảo để Áp dụng")
    }

    @Test("Gỡ nền riêng ở trang đang chiếu (Phuoc 29/12): màn về nền mẫu ngay; bài có nháp thì báo đã gỡ trong nháp")
    func detachNotices() {
        let library = SlideEditOutcome(
            presentationID: target.presentationID, destination: .library, previousPresentation: nil,
            previousDraft: nil, resultFingerprint: "")
        var draft = library
        draft.destination = .draft
        #expect(
            AppEnvironment.slideEditNotice(library, target: target, verb: "gỡ", isLive: true, appliesNow: true)
                == "Đã gỡ nền riêng ở trang 03 · Điệp khúc, màn về nền mẫu")
        // Thả nền lên trang đang chiếu (Phuoc 30/12): lưu và đổi màn ngay; hành động chỉ chạy từ lần lên màn kế tiếp.
        #expect(
            AppEnvironment.slideEditNotice(library, target: target, verb: "gắn", isLive: true, appliesNow: true)
                == "Đã gắn nền riêng vào trang 03 · Điệp khúc, màn đổi ngay")
        #expect(
            AppEnvironment.slideEditNotice(
                library, target: target, verb: "gắn", isLive: true, appliesNow: true, changesScreen: false)
                == "Đã gắn vào trang 03 · Điệp khúc. Chạy từ lần trang lên màn kế tiếp")
        #expect(
            AppEnvironment.slideEditNotice(library, target: target, verb: "gỡ", isLive: false, appliesNow: true)
                == "Đã gỡ ở trang 03 · Điệp khúc")
        #expect(
            AppEnvironment.slideEditNotice(draft, target: target, verb: "gỡ", isLive: true, appliesNow: true)
                == "Bài đang có bản nháp: đã gỡ trong bản nháp. Mở Soạn thảo để Áp dụng")
    }
}
