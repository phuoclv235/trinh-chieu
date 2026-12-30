import Foundation
import Testing

@testable import CoreModel

/// Lệch tiếng của clip (Phuoc 2026-12-30).
@Suite("Lệch tiếng của clip: lưu tệp và kế hoạch dời rãnh tiếng")
struct AudioOffsetTests {
    static func video(_ offset: Int?) -> MediaAssetInfo {
        MediaAssetInfo(
            id: MediaID("clip"), kind: .video, originalName: "a.mp4", fileExtension: "mp4", duration: 60,
            importedAt: Date(timeIntervalSince1970: 0), audioOffsetMilliseconds: offset)
    }

    @Test("Kẹp vào ±500 ms; 0 thành nil; ảnh không có lệch")
    func normalize() {
        #expect(Self.video(80).audioOffsetMilliseconds == 80)
        #expect(Self.video(900).audioOffsetMilliseconds == 500)
        #expect(Self.video(-900).audioOffsetMilliseconds == -500)
        #expect(Self.video(0).audioOffsetMilliseconds == nil)
        var image = Self.video(80)
        image.kind = .image
        #expect(image.effectiveAudioOffsetMilliseconds == 0)
        #expect(Self.video(-40).effectiveAudioOffsetMilliseconds == -40)
    }

    @Test("Ghi ra khoá audioOffsetMs; không lệch thì không ghi; tệp cũ đọc được; giá trị lạ thành nil")
    func coding() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let data = try encoder.encode(Self.video(-120))
        #expect(String(decoding: data, as: UTF8.self).contains("\"audioOffsetMs\":-120"))
        #expect(try decoder.decode(MediaAssetInfo.self, from: data).audioOffsetMilliseconds == -120)
        let plain = try encoder.encode(Self.video(nil))
        #expect(!String(decoding: plain, as: UTF8.self).contains("audioOffsetMs"))
        var object = try #require(try JSONSerialization.jsonObject(with: plain) as? [String: Any])
        object["audioOffsetMs"] = "lạ"
        let odd = try JSONSerialization.data(withJSONObject: object)
        #expect(try decoder.decode(MediaAssetInfo.self, from: odd).audioOffsetMilliseconds == nil)
        object["audioOffsetMs"] = 4000
        let big = try JSONSerialization.data(withJSONObject: object)
        #expect(try decoder.decode(MediaAssetInfo.self, from: big).audioOffsetMilliseconds == 500)
    }

    @Test("Tiếng trễ: đặt tiếng ở mức lệch, cắt đuôi; tiếng sớm: bỏ đầu tiếng, đặt ở 0")
    func plan() throws {
        let late = try #require(AudioOffsetPlan.make(milliseconds: 80, duration: 60))
        #expect(late.sourceStart == 0)
        #expect(abs(late.insertAt - 0.08) < 1e-9)
        #expect(abs(late.length - 59.92) < 1e-9)
        let early = try #require(AudioOffsetPlan.make(milliseconds: -250, duration: 60))
        #expect(abs(early.sourceStart - 0.25) < 1e-9)
        #expect(early.insertAt == 0)
        #expect(abs(early.length - 59.75) < 1e-9)
        let shortAudio = try #require(AudioOffsetPlan.make(milliseconds: 100, duration: 60, audioDuration: 30))
        #expect(abs(shortAudio.length - 30) < 1e-9)
    }

    @Test("Không dời khi lệch 0, độ dài hỏng hay lệch nuốt hết tiếng")
    func noPlan() {
        #expect(AudioOffsetPlan.make(milliseconds: 0, duration: 60) == nil)
        #expect(AudioOffsetPlan.make(milliseconds: 80, duration: .nan) == nil)
        #expect(AudioOffsetPlan.make(milliseconds: 80, duration: 0) == nil)
        #expect(AudioOffsetPlan.make(milliseconds: 500, duration: 0.3) == nil)
        #expect(AudioOffsetPlan.make(milliseconds: -500, duration: 60, audioDuration: 0.4) == nil)
    }
}
