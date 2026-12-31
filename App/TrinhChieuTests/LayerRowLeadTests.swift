import CoreGraphics
import Foundation
import Testing

@testable import TrinhChieu

/// Ô đầu dòng của ô Lớp (Phuoc 2026-12-30): rộng cố định theo chiều cao dòng để tên lớp mọi dòng thẳng hàng; khối
/// sóng Âm thanh luôn trong giới hạn vẽ được.
@MainActor
@Suite("Ô Lớp: ô đầu dòng và khối sóng")
struct LayerRowLeadTests {
    @Test("Ô đầu dòng 16:9 theo chiều cao, tối đa 68, ô hẹp thì 30")
    func leadWidth() {
        #expect(LayerRow.leadWidth(height: 26, tight: false) == 46)
        #expect(LayerRow.leadWidth(height: 38, tight: false) == 68)
        #expect(LayerRow.leadWidth(height: 48, tight: false) == 68)
        #expect(LayerRow.leadWidth(height: 48, tight: true) == 30)
    }

    @Test("Đường tua bắt đầu từ mép phải hình nhỏ: kéo trên hình nhỏ là đầu bài, tới mép nút lớp là cuối")
    func trackStartsAfterLead() {
        #expect(LayerRow.trackFraction(x: 10, leadWidth: 68, rowWidth: 268) == 0)
        #expect(LayerRow.trackFraction(x: 68, leadWidth: 68, rowWidth: 268) == 0)
        #expect(LayerRow.trackFraction(x: 168, leadWidth: 68, rowWidth: 268) == 0.5)
        #expect(LayerRow.trackFraction(x: 300, leadWidth: 68, rowWidth: 268) == 1)
        #expect(LayerRow.trackFraction(x: 50, leadWidth: 68, rowWidth: 40) == 0)
        // Clip 8 giây, dòng 1920 (nút lớp 235, hình nhỏ 68): đầu, giữa, cuối đường tua là 0, 4, 8 giây.
        let middle = 68 + (235 - 68) / 2.0
        #expect(LayerRow.trackFraction(x: 68, leadWidth: 68, rowWidth: 235) * 8 == 0)
        #expect(abs(LayerRow.trackFraction(x: middle, leadWidth: 68, rowWidth: 235) * 8 - 4) < 0.001)
        #expect(LayerRow.trackFraction(x: 235, leadWidth: 68, rowWidth: 235) * 8 == 8)
    }

    @Test("Hình xem trước khi tua mở xuống khi bên dưới đủ chỗ, không thì mở lên; hàng cuối luôn mở lên")
    func peekDirection() {
        // 1920, dòng 38: Clip (thứ 3) mở xuống; Nền mở lên.
        #expect(!LayerRow.peekOpensUp(order: 2, rowHeight: 38, peekHeight: LayerRow.videoPeekHeight))
        #expect(LayerRow.peekOpensUp(order: 5, rowHeight: 38, peekHeight: LayerRow.videoPeekHeight))
        // 1180, dòng 26: Clip không đủ chỗ bên dưới nên mở lên.
        #expect(LayerRow.peekOpensUp(order: 2, rowHeight: 26, peekHeight: LayerRow.videoPeekHeight))
        // Âm thanh chỉ có ô giờ: luôn mở xuống.
        #expect(!LayerRow.peekOpensUp(order: 0, rowHeight: 26, peekHeight: 30))
    }

    @Test("Chấm ghim: hình nhỏ hẹp (ô chật, cửa sổ 1180) thì chấm 10 điểm, hình đủ rộng thì 14")
    func pinBadgeShrinks() {
        #expect(PinBadge.fitting(leadWidth: LayerRow.leadWidth(height: 38, tight: false)) == 14)
        #expect(PinBadge.fitting(leadWidth: LayerRow.leadWidth(height: 28, tight: false)) == 14)
        // Cửa sổ 1180: hình rộng 44 điểm.
        #expect(PinBadge.fitting(leadWidth: 44) == 10)
        #expect(PinBadge.fitting(leadWidth: LayerRow.leadWidth(height: 26, tight: false)) == 10)
        #expect(PinBadge.fitting(leadWidth: LayerRow.leadWidth(height: 38, tight: true)) == 10)
    }

    @Test("Sáu dòng vừa khay: đủ chỗ khe 4, dòng 26 tới 48; ô thấp khe 2, dòng co tới 20 thay vì cuộn")
    func rowFit() {
        #expect(LayerBar.rowFit(available: 400).height == 48)
        #expect(LayerBar.rowFit(available: 400).gap == 4)
        #expect(LayerBar.rowFit(available: 6 * 30 + 20).height == 30)
        #expect(LayerBar.rowFit(available: 6 * 30 + 20).gap == 4)
        #expect(LayerBar.rowFit(available: 6 * 26 + 20).height == 26)
        #expect(LayerBar.rowFit(available: 6 * 26 + 20).gap == 4)
        for available in stride(from: CGFloat(130), through: 175, by: 1) {
            let fit = LayerBar.rowFit(available: available)
            #expect(fit.gap == 2)
            #expect(fit.height * 6 + fit.gap * 5 <= available)
            #expect(fit.height >= 20 && fit.height <= 26)
        }
        #expect(LayerBar.rowFit(available: 100).height == 20)
        #expect(LayerBar.rowFit(available: 100).gap == 2)
    }

    @Test("Vạch sóng theo mức tiếng: im thì sát đáy, luôn trong 0,12...1, to hơn thì cao hơn")
    func waveLevels() {
        var quiet = 0.0
        var loud = 0.0
        for step in 0..<400 {
            let time = Double(step) * 0.083
            for index in 0..<8 {
                #expect(AudioLevelTap.barLevel(index, peak: 0, time: time) == 0.12)
                let low = AudioLevelTap.barLevel(index, peak: 0.1, time: time)
                let high = AudioLevelTap.barLevel(index, peak: 0.9, time: time)
                #expect(low >= 0.12 && low <= 1 && high >= 0.12 && high <= 1)
                quiet += low
                loud += high
            }
        }
        #expect(loud > quiet * 2)
        #expect(AudioLevelTap.barLevel(0, peak: .nan, time: 1) >= 0.12)
        #expect(AudioLevelTap.barLevel(0, peak: 5, time: 1) <= 1)
    }

    @Test("Hình nhỏ chạy theo clip: khung đứng yên quá 1 s khi đang phát thì về ảnh đại diện, tạm dừng thì giữ khung")
    func liveThumbStale() throws {
        let context = try #require(
            CGContext(
                data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
        let image = try #require(context.makeImage())
        let id = UUID()
        let start = Date(timeIntervalSinceReferenceDate: 1_000)
        let tracker = LiveVideoThumbTracker()
        #expect(tracker.note((image, 1), playbackID: id, playing: true, at: start) != nil)
        #expect(tracker.note((image, 2), playbackID: id, playing: true, at: start + 0.2) != nil)
        // Bản xem trước ngừng vẽ: khung đứng ở số 2.
        #expect(tracker.note((image, 2), playbackID: id, playing: true, at: start + 1.0) != nil)
        #expect(tracker.note((image, 2), playbackID: id, playing: true, at: start + 1.4) == nil)
        // Tạm dừng: giữ khung dù đứng yên lâu.
        #expect(tracker.note((image, 2), playbackID: id, playing: false, at: start + 5) != nil)
        // Chạy tiếp: không loé ảnh đại diện trong nhịp đầu.
        #expect(tracker.note((image, 2), playbackID: id, playing: true, at: start + 5.2) != nil)
        // Không còn khung (bản xem trước đã thôi vẽ video này): ảnh đại diện.
        #expect(tracker.note(nil, playbackID: id, playing: true, at: start + 5.4) == nil)
        // Lần phát khác: bắt đầu lại.
        #expect(tracker.note((image, 2), playbackID: UUID(), playing: true, at: start + 5.6) != nil)
    }

    @Test("Hình nhỏ chạy theo clip: thu nhỏ ở nền giữ tỉ lệ, ảnh đã nhỏ hơn thì để nguyên")
    func liveThumbDownscale() throws {
        let context = try #require(
            CGContext(
                data: nil, width: 640, height: 360, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
        let image = try #require(context.makeImage())
        let small = try #require(LiveVideoThumb.downscaled(image, width: 136))
        #expect(small.width == 136)
        #expect(small.height == 77)
        #expect(LiveVideoThumb.downscaled(image, width: 800) == nil)
        #expect(LiveVideoThumb.downscaled(image, width: 0) == nil)
    }

    @Test("Gỡ lớp một mép quét: nút xoá đi trước, hình nhỏ chỉ bị đẩy khi mép tới ô đầu dòng, kết thúc cùng lúc")
    func sweepEdgeOrder() {
        let span: CGFloat = 420
        let lead: CGFloat = 68
        // Bắt đầu: cả dòng đặc, hình đứng yên, biểu tượng ẩn.
        let full = RowDeparture.solidEdge(reveal: 1, span: span)
        #expect(full == span)
        #expect(RowDeparture.pictureOffset(solid: full, lead: lead) == 0)
        #expect(RowDeparture.iconOpacity(solid: full, lead: lead) == 0)
        // Mép còn trên phần dải: hình chưa nhúc nhích.
        let mid = RowDeparture.solidEdge(reveal: 0.5, span: span)
        #expect(mid > lead)
        #expect(RowDeparture.pictureOffset(solid: mid, lead: lead) == 0)
        // Mép vào ô đầu dòng: mép phải hình trùng mép, biểu tượng hiện dần.
        #expect(RowDeparture.pictureOffset(solid: 34, lead: lead) == -34)
        #expect(RowDeparture.iconOpacity(solid: 34, lead: lead) == 0.5)
        // Kết thúc: mép mềm đã qua mép trái, hình ra hẳn, biểu tượng rõ hẳn.
        let gone = RowDeparture.solidEdge(reveal: 0, span: span)
        #expect(gone == -RowDeparture.feather)
        #expect(RowDeparture.pictureOffset(solid: gone, lead: lead) <= -lead)
        #expect(RowDeparture.iconOpacity(solid: gone, lead: lead) == 1)
    }
}
