import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

/// Hết trang tự sang mục kế: lưới giữa theo mục mới khi đang xem mục vừa chiếu (T1.12, kịch bản MVP bước 3).
@Suite("Lưới theo mục đang chiếu")
struct GridFollowsLiveTests {
    private let plan = UUID()
    private let song1 = UUID()
    private let song2 = UUID()

    @Test("Đang xem mục vừa chiếu: lưới theo sang mục mới")
    func followsWhenViewingPreviousLive() {
        #expect(
            AppEnvironment.gridFollowsLive(
                selected: .planItem(planID: plan, itemID: song1), planID: plan, previousLiveItemID: song1))
    }

    @Test("Đang xem mục khác (chuẩn bị trước): lưới giữ nguyên")
    func staysWhenViewingAnotherItem() {
        #expect(
            !AppEnvironment.gridFollowsLive(
                selected: .planItem(planID: plan, itemID: song2), planID: plan, previousLiveItemID: song1))
    }

    @Test("Chưa có mục nào chiếu trước đó: lưới giữ nguyên")
    func staysWithoutPreviousLive() {
        #expect(
            !AppEnvironment.gridFollowsLive(
                selected: .planItem(planID: plan, itemID: song1), planID: plan, previousLiveItemID: nil))
    }
}

/// Xoá chữ (F2) rồi `→`: trang kế của trang vừa xoá lên màn, không về trang đầu (kịch bản MVP bước 6).
@Suite("Đi tiếp sau khi xoá chữ")
struct ResumeAfterClearTests {
    private let source = LiveSource.planItem(planID: UUID(), itemID: UUID())

    private func sequence(_ count: Int, disabled: Set<Int> = [], repeatFirstAt: Int? = nil) -> SlideSequence {
        var slides = (0..<count).map { index in
            var slide = Slide(id: UUID())
            slide.enabled = !disabled.contains(index)
            return SequencedSlide(slide: slide, groupID: nil, groupLabel: nil, indexInGroup: index, presentationID: nil)
        }
        if let repeatFirstAt {
            slides[repeatFirstAt] = slides[0]
        }
        return SlideSequence(source: source, title: "Thử", slides: slides)
    }

    private func live(_ sequence: SlideSequence, at index: Int, source: LiveSource? = nil) -> LivePosition {
        LivePosition(
            source: source ?? self.source, slideIndex: index, slideID: sequence.slides[index].slide.id,
            wentLiveAt: Date())
    }

    @Test("Trang kế sau trang vừa xoá, bỏ qua trang tắt")
    func nextEnabledAfterCleared() {
        let seq = sequence(4, disabled: [1])
        #expect(AppEnvironment.resumeIndex(after: live(seq, at: 0), source: source, in: seq) == 2)
    }

    @Test("Điệp khúc hát lại: tính theo vị trí, không theo lần đầu của trang")
    func repeatedChorusUsesPosition() {
        let seq = sequence(4, repeatFirstAt: 2)
        #expect(AppEnvironment.resumeIndex(after: live(seq, at: 2), source: source, in: seq) == 3)
    }

    @Test("Nguồn khác, chưa từng chiếu hoặc đã ở trang cuối: về trang đầu")
    func fallsBackToFirst() {
        let seq = sequence(3)
        let other = LiveSource.planItem(planID: UUID(), itemID: UUID())
        #expect(AppEnvironment.resumeIndex(after: live(seq, at: 0, source: other), source: source, in: seq) == nil)
        #expect(AppEnvironment.resumeIndex(after: nil, source: source, in: seq) == nil)
        #expect(AppEnvironment.resumeIndex(after: live(seq, at: 2), source: source, in: seq) == nil)
    }
}
