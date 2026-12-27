import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Dò lỗi 25/12: T1 (gói và Bản sao lưu có Nền chuyển động xuất được mà không nhập lại được), T2 (gói thiếu media
/// dùng ngoài mục Media và ngoài trang).
@Suite("Gói mang đi và Bản sao lưu đủ media, nhập lại được")
@MainActor
struct BundleMediaCoverageTests {
    private func media(_ store: LibraryStore, _ dir: URL, _ name: String, seed: Int) async throws -> MediaAssetInfo {
        let url = dir.appendingPathComponent(name)
        try Data((0..<512).map { UInt8(($0 &* seed) % 256) }).write(to: url)
        return try await store.importMedia(from: url)
    }

    @Test("T1: chương trình có Nền chuyển động: xuất gói, Bản sao lưu, nhập lại vào thư viện trống")
    func generatedBackgroundRoundTrip() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        var spec = GeneratedBackground(style: .silk)
        spec.dim = 0.4
        let background = try await source.addGeneratedBackground(spec, name: "Nền lụa")
        var song = makeSong(1, title: "Bài có nền chuyển động")
        song.groups[0].slides[0] = Slide(background: .media(background.id))
        source.save(song)
        let plan = ServicePlan(
            title: "Chúa Nhật", date: "2026-12-27",
            items: [.presentation(PlanPresentationItem(presentationID: song.id))])
        source.save(plan)

        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await source.exportBundle(planID: plan.id, to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await target.importBundle(at: bundle, resolutions: [:])
        #expect(target.media[background.id] != nil)
        let url = try #require(target.mediaURL(background.id))
        #expect(try GeneratedBackground.decode(Data(contentsOf: url)).dim == 0.4)
        // Thông số vào bộ nhớ ngay, lớp không trống tới lần mở app sau (T12).
        #expect(target.generatedBackgrounds[background.id]?.dim == 0.4)

        let out = try dir.child("sao-luu")
        _ = try await source.exportBackup(planID: plan.id, to: out, fileName: "ban-sao.tcbundle")
        let other = try await LibraryStore.open(
            at: try dir.child("dich-2"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await other.importBundle(at: out.appendingPathComponent("ban-sao.tcbundle"), resolutions: [:])
        #expect(other.media[background.id] != nil)
        #expect(other.generatedBackgrounds[background.id]?.dim == 0.4)
        await other.close()
        await target.close()
        await source.close()
    }

    @Test("T1: Bản sao lưu có Nền chuyển động hỏng thì báo lỗi, không để tệp dở")
    func backupRejectsBrokenGeneratedBackground() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        let background = try await store.addGeneratedBackground(GeneratedBackground(style: .silk), name: "Nền")
        var song = makeSong(1, title: "Bài")
        song.groups[0].slides[0] = Slide(background: .media(background.id))
        store.save(song)
        let plan = ServicePlan(
            title: "Chúa Nhật", date: "2026-12-27",
            items: [.presentation(PlanPresentationItem(presentationID: song.id))])
        store.save(plan)
        let url = try #require(store.mediaURL(background.id))
        try Data("không phải JSON".utf8).write(to: url)
        let out = try dir.child("sao-luu")
        await #expect(throws: LibraryStoreError.self) {
            _ = try await store.exportBackup(planID: plan.id, to: out, fileName: "ban-sao.tcbundle")
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path).isEmpty)
        await store.close()
    }

    @Test("T2: gói chứa nhạc của mục, media trong hành động trang và khi vào mục, ảnh trong Cảnh đầu ra")
    func bundleIncludesEveryReferencedMedia() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let files = try dir.child("tep")
        let page = try await media(store, files, "trang.png", seed: 3)
        let itemMusic = try await media(store, files, "nhac-muc.m4a", seed: 5)
        let slideAudio = try await media(store, files, "nhac-trang.m4a", seed: 7)
        let entryClip = try await media(store, files, "vao-muc.mp4", seed: 11)
        let lookLogo = try await media(store, files, "logo.png", seed: 13)
        let video = try await media(store, files, "video.mp4", seed: 17)
        let unrelated = try await media(store, files, "khong-dung.png", seed: 19)

        var song = makeSong(1, title: "Bài thử")
        song.groups[0].slides[0] = Slide(background: .media(page.id))
        _ = song.groups[0].slides[0].setActions([.playAudio(slideAudio.id, loop: false)])
        store.save(song)
        store.save(
            OutputLook(
                name: "Có logo", canvasSize: .fullHD,
                regions: [LookRegion(component: .slide), LookRegion(component: .image(lookLogo.id))]))
        let plan = ServicePlan(
            title: "Chúa Nhật", date: "2026-12-27",
            items: [
                .presentation(
                    PlanPresentationItem(
                        presentationID: song.id, audio: PlanItemAudio(mediaID: itemMusic.id),
                        entryActions: [.setLayerMedia(.overlay, entryClip.id)])),
                .media(PlanMediaItem(mediaID: video.id)),
            ])
        store.save(plan)

        let selection = store.planSelection(plan)
        let ids = Set(selection.media.map(\.id))
        #expect(ids == [page.id, itemMusic.id, slideAudio.id, entryClip.id, lookLogo.id, video.id])
        #expect(!ids.contains(unrelated.id))

        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await store.exportBundle(planID: plan.id, to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await target.importBundle(at: bundle, resolutions: [:])
        for id in ids {
            #expect(target.media[id] != nil)
        }
        await target.close()
        await store.close()
    }
}
