import CoreGraphics
import CoreModel
import Foundation
import ImageIO
import Testing

@testable import MediaImport

/// Ảnh đại diện video (Phuoc 2026-12-11): mặc định khung giây thứ 3, video ngắn lấy khung giữa; ảnh riêng từ tệp ảnh
/// hoặc từ một thời điểm; tệp hỏng, thiếu trả `false` trong thời hạn.
@Suite("Ảnh đại diện video")
struct VideoThumbnailTimeTests {
    @Test("Mốc mặc định: giây thứ 3, video ngắn hơn lấy khung giữa, không biết thời lượng thử giây thứ 3")
    func defaultTime() {
        #expect(MediaProbe.videoThumbnailTime(duration: 120) == 3)
        #expect(MediaProbe.videoThumbnailTime(duration: 3) == 3)
        #expect(MediaProbe.videoThumbnailTime(duration: 2) == 1)
        #expect(MediaProbe.videoThumbnailTime(duration: 0.4) == 0.2)
        #expect(MediaProbe.videoThumbnailTime(duration: nil) == 3)
        #expect(MediaProbe.videoThumbnailTime(duration: 0) == 3)
        #expect(MediaProbe.videoThumbnailTime(duration: .nan) == 3)
        #expect(MediaProbe.videoThumbnailTime(duration: .infinity) == 3)
    }

    @Test("Mốc người chọn: âm thành 0, quá cuối lùi về trước khung cuối")
    func clampedTime() {
        #expect(MediaProbe.clampedThumbnailTime(-5, duration: 10) == 0)
        #expect(MediaProbe.clampedThumbnailTime(.nan, duration: 10) == 0)
        #expect(MediaProbe.clampedThumbnailTime(4, duration: 10) == 4)
        #expect(abs(MediaProbe.clampedThumbnailTime(30, duration: 10) - 9.9) < 0.0001)
        #expect(MediaProbe.clampedThumbnailTime(30, duration: nil) == 30)
    }

    @Test("Ảnh riêng nằm ngoài .cache; ảnh đệm mặc định đổi tên để bỏ ảnh giây thứ 1 cũ")
    func paths() {
        let root = URL(fileURLWithPath: "/tmp/thu-vien")
        let id = MediaID("abcdefabcdef")
        let custom = MediaProbe.customThumbnailURL(libraryRoot: root, id: id)
        #expect(custom.path == "/tmp/thu-vien/media-thumbs/abcdefabcdef.jpg")
        #expect(MediaProbe.thumbnailURL(libraryRoot: root, id: id).path.hasSuffix(".cache/thumbs/abcdefabcdef.3s.jpg"))
    }

    @Test("Video 1 giây (ngắn hơn 3 giây): mặc định lấy khung giữa, không phải khung đầu; chọn mốc thì lấy gần mốc")
    func frames() async throws {
        let dir = try TemporaryDirectory()
        // Mẫu: 10 khung, khung thứ i sáng i * 25 (0 đến 225).
        let video = dir.url.appendingPathComponent("mau.mov")
        try await CorruptMediaSamples.movie(in: dir.url).write(to: video)

        let middle = dir.url.appendingPathComponent("giua.jpg")
        let madeMiddle = await withinDeadline(10) {
            await MediaProbe.makeThumbnail(for: video, kind: .video, to: middle)
        }
        #expect(madeMiddle == true)
        let middleLevel = try #require(Self.centerLevel(middle))
        #expect(middleLevel > 40 && middleLevel < 210, "khung giữa, mức sáng \(middleLevel)")

        let late = dir.url.appendingPathComponent("cuoi.jpg")
        let madeLate = await withinDeadline(10) {
            await MediaProbe.makeThumbnail(for: video, kind: .video, to: late, at: 0.9)
        }
        #expect(madeLate == true)
        let lateLevel = try #require(Self.centerLevel(late))
        #expect(lateLevel > middleLevel, "khung gần cuối sáng hơn khung giữa: \(lateLevel) / \(middleLevel)")
    }

    @Test("Ảnh riêng từ tệp ảnh: ảnh tốt thu nhỏ còn 320 px; ảnh hỏng, thiếu trả false, không ghi tệp")
    func fromImage() throws {
        let dir = try TemporaryDirectory()
        let png = dir.url.appendingPathComponent("anh.png")
        try CorruptMediaSamples.png(width: 1920, height: 1080).write(to: png)
        let good = dir.url.appendingPathComponent("tot.jpg")
        #expect(MediaProbe.makeThumbnail(fromImage: png, to: good))
        let source = try #require(CGImageSourceCreateWithURL(good as CFURL, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(max(image.width, image.height) == MediaProbe.thumbnailMaxPixelSize)

        let broken = dir.url.appendingPathComponent("hong.png")
        try Data("không phải ảnh".utf8).write(to: broken)
        let out = dir.url.appendingPathComponent("hong.jpg")
        #expect(!MediaProbe.makeThumbnail(fromImage: broken, to: out))
        #expect(!MediaProbe.makeThumbnail(fromImage: dir.url.appendingPathComponent("thieu.png"), to: out))
        #expect(!FileManager.default.fileExists(atPath: out.path))
    }

    @Test("Video hỏng, mốc lạ: trả false trong thời hạn, không treo")
    func brokenVideo() async throws {
        let dir = try TemporaryDirectory()
        let video = dir.url.appendingPathComponent("hong.mp4")
        try Data((0..<4_096).map { UInt8($0 % 7) }).write(to: video)
        let out = dir.url.appendingPathComponent("hong.jpg")
        for seconds in [-1.0, .nan, 1e9] {
            let made = await withinDeadline(10) {
                await MediaProbe.makeThumbnail(for: video, kind: .video, to: out, at: seconds)
            }
            #expect(made == false)
        }
    }

    /// Mức sáng (0...255) ở giữa ảnh JPEG.
    private static func centerLevel(_ url: URL) -> Int? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let x = CGFloat(image.width / 2)
        let y = CGFloat(image.height / 2)
        context.draw(image, in: CGRect(x: -x, y: -y, width: CGFloat(image.width), height: CGFloat(image.height)))
        guard let data = context.data else { return nil }
        let pixel = data.assumingMemoryBound(to: UInt8.self)
        return (Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])) / 3
    }
}
