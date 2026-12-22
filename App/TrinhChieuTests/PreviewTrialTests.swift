import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Ô Xem thử ở màn Trực tiếp (T1.28)")
@MainActor struct PreviewTrialTests {
    @Test("Ghi chú dưới hình thử")
    func notes() {
        #expect(PreviewTrial.note(hasLive: true, isVideo: false, lookName: nil) == "")
        #expect(
            PreviewTrial.note(hasLive: false, isVideo: false, lookName: nil) == "Chưa có trang trên màn")
        #expect(
            PreviewTrial.note(hasLive: true, isVideo: true, lookName: "Toàn màn")
                == "Khung đại diện của video, trong Cảnh “Toàn màn”")
        #expect(PreviewTrial.note(hasLive: true, isVideo: false, lookName: "Toàn màn") == "Trong Cảnh “Toàn màn”")
    }

    @Test("Nút lên màn theo ngăn của thẻ")
    func actions() {
        let media = PreviewTrialSubject.media(MediaID("nen.jpg"))
        #expect(PreviewTrial.actionTitles(subject: media, target: .background) == ["Lên Lớp phủ", "Lên Nền"])
        #expect(PreviewTrial.actionTitles(subject: media, target: .overlay) == ["Lên Lớp phủ", "Lên Nền"])
        #expect(PreviewTrial.actionTitles(subject: media, target: .clip) == ["Phát Clip"])
        #expect(PreviewTrial.actionTitles(subject: .look(UUID()), target: nil) == ["Lên LED"])
    }
}
