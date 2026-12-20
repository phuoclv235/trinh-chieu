import AppKit
import CoreGraphics
import CoreModel
import Foundation
import Testing

@testable import TrinhChieu

@Suite("Khung Media (T1.17)")
struct MediaPanelTests {
    @Test("Ngăn (T1.23): ảnh vào Nền, ảnh trong suốt vào Lớp phủ, video có tiếng vào Clip; xếp tay thắng")
    func tabFiltering() {
        var clipPicture = info("e1", .image, "Thông báo.png")
        clipPicture.role = .clip
        var talk = info("f1", .video, "Bài chia sẻ.mp4")
        talk.hasAudio = true
        let items = [
            info("b1", .video, "Sóng biển êm.mp4"),
            info("a1", .image, "Đồng cỏ xanh.jpg"),
            info("c1", .audio, "Nhạc dạo.m4a"),
            info("d1", .image, "Logo.png"),
            clipPicture,
            talk,
        ]
        let alpha: (MediaID) -> Bool? = { $0 == "d1" ? true : nil }
        func names(_ tab: MediaRoleTab, _ query: String = "") -> [String] {
            MediaPanelRules.filter(items, tab: tab, hasAlpha: alpha, query: query).map(\.id.rawValue)
        }
        #expect(names(.background) == ["a1", "b1"])
        #expect(names(.clip) == ["f1", "e1"])
        #expect(names(.overlay) == ["d1"])
        #expect(names(.audio) == ["c1"])
        #expect(names(.background, "dong co") == ["a1"])
        #expect(names(.background, "  SONG bien ") == ["b1"])
        #expect(names(.background, "nhac").isEmpty)
        let counts = MediaPanelRules.counts(items, hasAlpha: alpha, query: "")
        #expect(counts == [.background: 2, .clip: 2, .overlay: 1, .audio: 1])
        let found = MediaPanelRules.counts(items, hasAlpha: alpha, query: "o")
        #expect(found == [.background: 2, .overlay: 1, .clip: 1, .audio: 1])
        #expect(MediaRoleTab.clip.role == .clip)
        #expect(MediaRoleTab.audio.role == nil)
        #expect(MediaTarget(role: .overlay) == .overlay)
    }

    @Test("Ảnh cần đọc để biết trong suốt: PNG chưa xếp; JPEG, ảnh đã xếp, đã biết thì không")
    func alphaProbe() {
        var placed = info("p2", .image, "Khung.png")
        placed.role = .background
        #expect(MediaPanelRules.needsAlphaProbe(info("p1", .image, "Logo.png"), hasAlpha: nil))
        #expect(!MediaPanelRules.needsAlphaProbe(info("j1", .image, "Anh.jpg"), hasAlpha: nil))
        #expect(!MediaPanelRules.needsAlphaProbe(placed, hasAlpha: nil))
        #expect(!MediaPanelRules.needsAlphaProbe(info("p1", .image, "Logo.png"), hasAlpha: false))
        #expect(!MediaPanelRules.needsAlphaProbe(info("v1", .video, "Clip.mov"), hasAlpha: nil))
        let found = MediaPanelRules.detectedOverlays(
            [info("p1", .image, "Logo.png"), info("p3", .image, "Nen.png"), placed]
        ) { $0 == "p1" || $0 == "p2" ? true : false }
        #expect(found == ["p1"])
    }

    @Test("Vạch giữa: mỗi khung tối thiểu 340, hút về 50%, vùng hẹp thì chia đôi")
    func splitClamping() {
        #expect(LivePaneSizes.split(dragX: 100, width: 1000) == 0.34)
        #expect(LivePaneSizes.split(dragX: 900, width: 1000) == 0.66)
        #expect(LivePaneSizes.split(dragX: 508, width: 1000) == 0.5)
        #expect(LivePaneSizes.split(dragX: 600, width: 1000) == 0.6)
        #expect(LivePaneSizes.split(dragX: 300, width: 600) == 0.5)
        #expect(LivePaneSizes.slidesWidth(split: 0.9, width: 1000) == 660)
        #expect(LivePaneSizes.slidesWidth(split: 0.5, width: 600) == 300)
    }

    @Test("Nhớ theo cỡ cửa sổ: dưới 1500, 1500 đến 1800, từ 1800")
    func buckets() {
        #expect(LivePaneSizes.bucket(windowWidth: 1280) == "s")
        #expect(LivePaneSizes.bucket(windowWidth: 1512) == "m")
        #expect(LivePaneSizes.bucket(windowWidth: 1920) == "l")
        #expect(LivePaneSizes.clamp(500, to: LivePaneSizes.railLeftRange) == 420)
        #expect(LivePaneSizes.clamp(100, to: LivePaneSizes.bandRange) == 270)
        #expect(LivePaneSizes.bandDefault(windowWidth: 1920) == 315)
        #expect(LivePaneSizes.bandDefault(windowWidth: 1512) == 280)
    }

    @Test("Tệp cài đặt cũ có bề rộng cột phải vẫn đọc được, chưa có chiều cao dải")
    func oldPaneSizes() throws {
        let old = #"{"l":{"left":300,"right":340,"split":0.6}}"#
        let decoded = try JSONDecoder().decode([String: LiveWorkspace.PaneSizes].self, from: Data(old.utf8))
        #expect(decoded["l"]?.left == 300)
        #expect(decoded["l"]?.split == 0.6)
        #expect(decoded["l"]?.band == nil)
    }

    @Test("Phím F2 đến F7 theo hàng ô Lớp (T1.25), ⇧F2, ⌃1 đến ⌃9, ⌥⌘M")
    func keys() {
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f6, modifiers: []) == .clearOverlay)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f6, modifiers: .function) == .clearOverlay)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f5, modifiers: []) == .clearClip)
        #expect(LiveKey.look(0).worksWhileTyping)
        // Phím xoá lớp chạy cả khi đang gõ và ở cửa sổ Soạn thảo, Cảnh đầu ra (T1.14); phím sang trang thì không.
        #expect(LiveKey.clearClip.worksWhileTyping)
        #expect(LiveKey.clearAll.clearsLayer)
        #expect(LiveKey.cutLayer(.slide).clearsLayer)
        #expect(!LiveKey.next.clearsLayer)
        #expect(!LiveKey.next.worksWhileTyping)
        #expect(!LiveKey.delete.clearsLayer)
        #expect(!LiveKey.unpinBackground.clearsLayer)
        #expect(MediaTarget.clip.layer == .clip)
        #expect(MediaTarget.clip.other == .background)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f2, modifiers: .shift) == .unpinBackground)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f2, modifiers: []) == .clearBackground)
        #expect(LiveKeyMap.key(keyCode: 18, modifiers: .control) == .quickSlot(0))
        #expect(LiveKeyMap.key(keyCode: 25, modifiers: .control) == .quickSlot(8))
        #expect(LiveKeyMap.key(keyCode: 18, modifiers: []) == .stageLayout(0))
        #expect(LiveKeyMap.key(keyCode: 23, modifiers: []) == nil)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.s, modifiers: .option) == .toggleStageBoard)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.l, modifiers: .option) == .stageLock)
        #expect(LiveKeyMap.key(keyCode: 19, modifiers: .option) == .stagePreset(1))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.rightArrow, modifiers: .option) == .stagePage(1))
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.rightArrow, modifiers: []) == .next)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.m, modifiers: [.command, .option]) == .toggleMediaPanel)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.b, modifiers: [.command, .option]) == .toggleLibrary)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.m, modifiers: .command) == nil)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f7, modifiers: []) == .clearAudio)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.f7, modifiers: .shift) == .cutAudio)
        #expect(LiveKeyMap.key(keyCode: LiveKeyMap.space, modifiers: .option) == .toggleAudioPause)
    }

    @Test("Ảnh thu nhỏ: tệp hỏng, thiếu, định dạng lạ trả nil trong thời hạn; PNG trong suốt nhận ra")
    func thumbnails() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let broken = folder.appendingPathComponent("hong.mp4")
        try Data("không phải video".utf8).write(to: broken)
        let brokenResult = await MediaThumbnails.load(
            .init(
                id: MediaID("aaaaaaaaaaaa"), kind: .video, file: broken, cache: folder.appendingPathComponent("a.jpg")))
        #expect(brokenResult == nil)

        let missing = folder.appendingPathComponent("thieu.png")
        let missingResult = await MediaThumbnails.load(
            .init(
                id: MediaID("bbbbbbbbbbbb"), kind: .image, file: missing, cache: folder.appendingPathComponent("b.jpg"))
        )
        #expect(missingResult == nil)

        let odd = folder.appendingPathComponent("la.heic")
        try Data([0, 1, 2, 3]).write(to: odd)
        let oddResult = await MediaThumbnails.load(
            .init(id: MediaID("cccccccccccc"), kind: .image, file: odd, cache: folder.appendingPathComponent("c.jpg")))
        #expect(oddResult == nil)

        let png = folder.appendingPathComponent("logo.png")
        try Self.transparentPNG().write(to: png)
        #expect(await MediaThumbnails.imageHasAlpha(png))
        let pngResult = await MediaThumbnails.load(
            .init(id: MediaID("dddddddddddd"), kind: .image, file: png, cache: folder.appendingPathComponent("d.jpg")))
        #expect(pngResult?.hasAlpha == true)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("d.jpg").path))
    }

    @Test("Ảnh đại diện riêng được dùng trước ảnh đệm; ảnh riêng hỏng thì quay về ảnh tự tạo")
    func customThumbnail() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = folder.appendingPathComponent("logo.png")
        try Self.transparentPNG().write(to: png)
        let chosen = folder.appendingPathComponent("rieng.png")
        try FileManager.default.copyItem(at: png, to: chosen)

        let withCustom = await MediaThumbnails.load(
            .init(
                id: MediaID("eeeeeeeeeeee"), kind: .image, file: png, cache: folder.appendingPathComponent("e.jpg"),
                custom: chosen))
        #expect(withCustom?.isCustom == true)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("e.jpg").path))

        let brokenCustom = folder.appendingPathComponent("hong.jpg")
        try Data("hỏng".utf8).write(to: brokenCustom)
        let fallback = await MediaThumbnails.load(
            .init(
                id: MediaID("ffffffffffff"), kind: .image, file: png, cache: folder.appendingPathComponent("f.jpg"),
                custom: brokenCustom))
        #expect(fallback != nil)
        #expect(fallback?.isCustom == false)
    }

    @Test("Mốc gợi ý của menu Ảnh đại diện và cách ghi giờ")
    func thumbnailMarks() {
        #expect(MediaThumbnailMarks.marks(duration: 100) == [25, 50, 75])
        #expect(MediaThumbnailMarks.marks(duration: 1).isEmpty)
        #expect(MediaThumbnailMarks.marks(duration: nil).isEmpty)
        #expect(MediaThumbnailMarks.marks(duration: .infinity).isEmpty)
        #expect(MediaThumbnailMarks.clock(0) == "0:00")
        #expect(MediaThumbnailMarks.clock(83.9) == "1:23")
        #expect(MediaThumbnailMarks.clock(3_725) == "1:02:05")
        #expect(MediaThumbnailMarks.clock(-4) == "0:00")
    }

    private func info(_ id: String, _ kind: MediaKind, _ name: String) -> MediaAssetInfo {
        MediaAssetInfo(
            id: MediaID(id), kind: kind, originalName: name, fileExtension: (name as NSString).pathExtension,
            importedAt: Date(timeIntervalSince1970: 0))
    }

    private static func transparentPNG() -> Data {
        let context = CGContext(
            data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 8, y: 8, width: 20, height: 10))
        let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
        return rep.representation(using: .png, properties: [:]) ?? Data()
    }
}
