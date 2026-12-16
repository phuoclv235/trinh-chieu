import Foundation
import Testing

@testable import CoreModel

@Suite("Cặp kênh (TK.1)")
struct ChannelPairTests {
    @Test("Mọi nhánh của resolved trên thiết bị 0, 1, 2, 3, 48 kênh; first âm và cực lớn")
    func resolved() {
        let pair = ChannelPair(first: 2)
        for (count, expected) in [(0, 0), (1, 0), (2, 0), (3, 0), (4, 2), (48, 2)] {
            #expect(pair.resolved(channelCount: count).first == expected, "\(count) kênh")
            #expect(pair.isAvailable(channelCount: count) == (expected == 2))
        }
        #expect(ChannelPair(first: -5).first == 0)
        #expect(ChannelPair(first: -5).resolved(channelCount: 2) == .firstTwo)
        let huge = ChannelPair(first: Int.max - 1)
        #expect(huge.resolved(channelCount: 48) == .firstTwo)
        #expect(huge.first == ChannelPair.maximumFirst && huge.title == "4097–4098")
        #expect(!huge.isAvailable(channelCount: 4_097) && huge.isAvailable(channelCount: 4_098))
        #expect(ChannelPair(first: 46).resolved(channelCount: 48).first == 46)
        #expect(ChannelPair(first: 47).resolved(channelCount: 48) == .firstTwo)
    }

    @Test("Danh sách cặp chọn được: kênh lẻ cuối bị bỏ")
    func all() {
        #expect(ChannelPair.all(channelCount: 0).isEmpty)
        #expect(ChannelPair.all(channelCount: 1).isEmpty)
        #expect(ChannelPair.all(channelCount: 2).map(\.first) == [0])
        #expect(ChannelPair.all(channelCount: 3).map(\.first) == [0])
        #expect(ChannelPair.all(channelCount: 48).count == 24)
        #expect(ChannelPair.all(channelCount: 48).last?.title == "47–48")
        // Giống ô chọn cũ ở Cài đặt: stride(from: 0, to: n - 1, by: 2).
        for count in 2...64 {
            #expect(ChannelPair.all(channelCount: count).map(\.first) == Array(stride(from: 0, to: count - 1, by: 2)))
        }
    }

    @Test("Bảng kênh: cặp 25–26 trên 48 kênh, thiết bị ít kênh, một kênh, không kênh")
    func channelMap() {
        let map = ChannelPair(first: 24).channelMap(channelCount: 48)
        #expect(map.count == 48)
        #expect(map[24] == 0 && map[25] == 1)
        #expect(map.enumerated().allSatisfy { index, value in [24, 25].contains(index) || value == -1 })
        #expect(ChannelPair(first: 24).channelMap(channelCount: 8) == [0, 1, -1, -1, -1, -1, -1, -1])
        #expect(ChannelPair(first: 2).channelMap(channelCount: 1) == [0])
        #expect(ChannelPair(first: 0).channelMap(channelCount: 0).isEmpty)
    }

    @Test("Kênh thu vào giống bộ thu tiếng gửi Zoom cũ")
    func inputChannels() {
        func old(_ first: Int, _ channels: Int) -> (Int, Int) {
            let left = first < channels ? first : 0
            let right = left + 1 < channels ? left + 1 : left
            return (left, right)
        }
        for channels in 1...50 {
            for first in 0...52 {
                let new = ChannelPair(first: first).inputChannels(channelCount: channels)
                #expect(new?.left == old(first, channels).0 && new?.right == old(first, channels).1)
            }
        }
        #expect(ChannelPair(first: 4).inputChannels(channelCount: 0) == nil)
    }

    @Test("Khứ hồi JSON; JSON lạ về cặp 1–2")
    func json() throws {
        let pair = ChannelPair(first: 24)
        let data = try JSONEncoder().encode(pair)
        #expect(String(decoding: data, as: UTF8.self) == #"{"first":24}"#)
        #expect(try JSONDecoder().decode(ChannelPair.self, from: data) == pair)
        #expect(try JSONDecoder().decode(ChannelPair.self, from: Data(#"{"first":-3}"#.utf8)) == .firstTwo)
        #expect(try JSONDecoder().decode(ChannelPair.self, from: Data(#"{"first":"x"}"#.utf8)) == .firstTwo)
        #expect(try JSONDecoder().decode(ChannelPair.self, from: Data("{}".utf8)) == .firstTwo)
    }
}
