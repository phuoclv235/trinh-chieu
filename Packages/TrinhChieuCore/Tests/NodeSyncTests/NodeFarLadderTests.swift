import CoreModel
import Foundation
import Testing

@testable import NodeSync

@Suite("TM.17: thang bậc hình đường xa (NodeFarLadder)")
struct NodeFarLadderTests {
    @Test("Bảng bậc: tốc độ và cỡ không giảm theo bậc; bậc ngoài thang bị kẹp")
    func table() {
        #expect(NodeFarLadder.rungs.map(\.level) == Array(0...6))
        for (low, high) in zip(NodeFarLadder.rungs, NodeFarLadder.rungs.dropFirst()) {
            #expect(low.hevcBitRate < high.hevcBitRate)
            #expect(low.height <= high.height && low.fps <= high.fps)
        }
        #expect(NodeFarLadder.rung(-3).level == 0)
        #expect(NodeFarLadder.rung(.max).level == 6)
        #expect(NodeFarLadder.rung(NodeFarLadder.highestBelowFullHD).height == 720)
        #expect(NodeFarLadder.rung(NodeFarLadder.highestBelowFullHD + 1).height == 1080)
    }

    @Test(
        "Bậc cao nhất theo cỡ nguồn: không phóng to",
        arguments: [
            (1920, 1080, 6), (3840, 2160, 6), (1280, 720, 3), (1440, 1080, 6), (960, 540, 1), (640, 360, 1),
            (1920, 800, 6), (1, 1, 1),
        ])
    func bySource(width: Int, height: Int, level: Int) throws {
        #expect(NodeFarLadder.highestLevel(width: width, height: height) == level)
        for rung in 0...NodeFarLadder.topLevel {
            let size = try #require(NodeFarLadder.size(level: rung, width: width, height: height))
            #expect(size.width <= max(width, 2) && size.height <= max(height, 2))
            #expect(size.width <= NodeFarLadder.rung(rung).width && size.height <= NodeFarLadder.rung(rung).height)
            #expect(size.width % 2 == 0 && size.height % 2 == 0)
        }
    }

    @Test("Cỡ nén giữ tỉ lệ; cỡ nguồn vô lý là nil")
    func sizes() {
        #expect(NodeFarLadder.size(level: 5, width: 1920, height: 1080).map { [$0.width, $0.height] } == [1920, 1080])
        #expect(NodeFarLadder.size(level: 3, width: 1440, height: 1080).map { [$0.width, $0.height] } == [960, 720])
        #expect(NodeFarLadder.size(level: 0, width: 3840, height: 2160).map { [$0.width, $0.height] } == [960, 540])
        for bad in [(0, 720), (1280, 0), (-1, 720), (1280, 16385), (Int.max, Int.max)] {
            #expect(NodeFarLadder.size(level: 3, width: bad.0, height: bad.1) == nil)
        }
    }

    @Test("Máy con giải nén tới đâu; H.264 thay HEVC cùng bậc cỡ, tốc độ nhân 1,5; hạ một cỡ hình")
    func codecAndHeight() {
        #expect(NodeFarLadder.highestLevel(maxHeight: 1080) == 6)
        #expect(NodeFarLadder.highestLevel(maxHeight: 720) == 3)
        #expect(NodeFarLadder.highestLevel(maxHeight: 539) == nil)
        for level in 0...6 {
            let hevc = NodeFarLadder.bitRate(level: level, codec: .hevc)
            #expect(NodeFarLadder.bitRate(level: level, codec: .h264) == hevc * 3 / 2)
        }
        #expect(NodeFarLadder.smallerSize(6) == 3)
        #expect(NodeFarLadder.smallerSize(3) == 1)
        #expect(NodeFarLadder.smallerSize(0) == 0)
    }

    @Test("Khung khoá xin thêm: ép ngay, không quá một lần mỗi 0,5 giây, mỗi nguồn riêng")
    func keyFrames() {
        var frames = NodeFarKeyFrames()
        let a = InputSourceID("a")
        let b = InputSourceID("b")
        #expect(frames.take(a, now: 0) == false)
        frames.request(a)
        #expect(frames.take(a, now: 10) == true)
        #expect(frames.take(a, now: 10.1) == false)
        frames.request(a)
        frames.request(b)
        #expect(frames.take(a, now: 10.4) == false)
        #expect(frames.take(b, now: 10.4) == true)
        #expect(frames.take(a, now: 10.5) == true)
        frames.request(a)
        frames.forget(a)
        #expect(frames.take(a, now: 20) == false)
    }

    @Test("Mức \"Hình gửi đi\": tự động không có trần riêng, các mức khác đúng số")
    func settings() {
        #expect(
            NodeFarRateSetting.allCases.map(\.bitsPerSecond)
                == [nil, 8_000_000, 6_000_000, 4_000_000, 2_500_000, 1_500_000])
    }
}
