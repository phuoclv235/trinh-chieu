import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Vòng trước giờ nhóm trên Mac (TD.6 PR 2)")
@MainActor
struct PreServiceLoopUITests {
    @Test("Thời gian một vòng: ảnh theo số giây riêng hoặc chung (kẹp 3 đến 120), video theo thời lượng")
    func loopDuration() {
        let image = PreServiceLoop.Entry(mediaID: MediaID("a"), kind: .image)
        let custom = PreServiceLoop.Entry(mediaID: MediaID("b"), kind: .image, holdSeconds: 12)
        let tooLong = PreServiceLoop.Entry(mediaID: MediaID("c"), kind: .image, holdSeconds: 999)
        let video = PreServiceLoop.Entry(mediaID: MediaID("d"), kind: .video, duration: 150)
        let audio = PreServiceLoop.Entry(mediaID: MediaID("e"), kind: .audio, duration: 60)
        #expect(AppEnvironment.loopDuration([image, custom, tooLong, video, audio], secondsPerImage: 8) == 290)
        let unknown = PreServiceLoop.Entry(mediaID: MediaID("f"), kind: .video)
        #expect(AppEnvironment.loopDuration([image, unknown], secondsPerImage: 8) == nil)
        #expect(AppEnvironment.clampImageSeconds(1) == 3)
        #expect(AppEnvironment.clampImageSeconds(.nan) == 8)
    }

    @Test("Chữ của hộp thoại: tóm tắt, thời lượng video")
    func sheetText() {
        #expect(PreServiceLoopSheet.summary(pages: 6, seconds: 194) == "6 trang · một vòng khoảng 3 phút 14 giây")
        #expect(PreServiceLoopSheet.summary(pages: 2, seconds: 16) == "2 trang · một vòng khoảng 16 giây")
        #expect(PreServiceLoopSheet.summary(pages: 2, seconds: nil) == "2 trang · có video chưa rõ thời lượng")
        #expect(PreServiceLoopSheet.videoText(150) == "2:30 · hết video")
        #expect(PreServiceLoopSheet.videoText(nil) == "hết video")
    }

    @Test("Đồng hồ ở đầu cột chương trình: còn MM:SS, còn H:MM:SS, đã tới giờ nhóm")
    func countdownText() {
        let start = Date(timeIntervalSince1970: 10_000)
        #expect(PlannedStartCountdown.text(start: start, now: start.addingTimeInterval(-312)).value == "còn 05:12")
        #expect(PlannedStartCountdown.text(start: start, now: start.addingTimeInterval(-3_725)).value == "còn 1:02:05")
        let due = PlannedStartCountdown.text(start: start, now: start)
        #expect(due.value == "đã tới giờ nhóm")
        #expect(due.isDue)
    }

    @Test("Dòng phụ của mục vòng và nút Sang mục kế theo kết quả tới giờ")
    func loopRowAndStrip() {
        #expect(PlanItemInfo.loopSubtitle(slides: 6, start: nil, behavior: .wait) == "Lặp 6 trang")
        #expect(PlannedStartStrip.offersNext(.waiting))
        #expect(PlannedStartStrip.offersNext(.missed))
        #expect(!PlannedStartStrip.offersNext(.wentNext))
        #expect(!PlannedStartStrip.offersNext(.noNextItem))
        let event = PlannedStartEvent(
            planID: UUID(), itemID: UUID(), startAt: Date(), at: Date(), outcome: .noNextItem)
        #expect(AppEnvironment.plannedStartMessage(event).contains("không còn mục kế"))
    }
}
