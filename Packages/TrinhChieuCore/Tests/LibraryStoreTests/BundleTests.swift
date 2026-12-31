import CoreModel
import Foundation
import Testing
import ZIPFoundation

@testable import LibraryStore

@Suite("LibraryStore: gói mang đi")
@MainActor
struct BundleTests {
    /// Thư viện nguồn: một mẫu có nền media, hai bài (một bài dùng mẫu và có ảnh), một video, một chương trình.
    private struct Source {
        var store: LibraryStore
        var plan: ServicePlan
        var theme: Theme
        var songs: [Presentation]
        var image: MediaAssetInfo
        var video: MediaAssetInfo
        var background: MediaAssetInfo
        var unrelated: Presentation
    }

    private func makeSource(_ dir: borrowing TemporaryDirectory, clock: FakeClock) async throws -> Source {
        let store = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let files = try dir.child("tep")
        func media(_ name: String, seed: Int) async throws -> MediaAssetInfo {
            let url = files.appendingPathComponent(name)
            try Data((0..<4_096).map { UInt8(($0 * seed) % 256) }).write(to: url)
            return try await store.importMedia(from: url)
        }
        let image = try await media("thap-gia.png", seed: 3)
        let video = try await media("mo-dau.mp4", seed: 5)
        let background = try await media("nen.jpg", seed: 7)

        var theme = Theme.fallback(name: "Mẫu Chúa Nhật")
        theme.background = .media(background.id)
        store.save(theme)
        var first = makeSong(1, title: "Chúa Là Đá Muôn Đời")
        first.themeID = theme.id
        first.groups[0].slides[0].elements.append(
            .image(ImageElement(frame: PixelRect(x: 0, y: 0, width: 100, height: 100), mediaID: image.id)))
        store.save(first)
        let second = makeSong(2, title: "Ân Điển Lạ Lùng")
        store.save(second)
        let unrelated = makeSong(3, title: "Không nằm trong chương trình")
        store.save(unrelated)
        let plan = ServicePlan(
            title: "Chúa Nhật 30/11/2026", date: "2026-11-30", plannedStart: "09:00",
            items: [
                .header(PlanHeaderItem(title: "Thờ phượng")),
                .presentation(PlanPresentationItem(presentationID: first.id)),
                .presentation(PlanPresentationItem(presentationID: second.id)),
                .scripture(PlanScriptureItem(reference: "Giăng 3:16-18", translation: "vi1925")),
                .media(PlanMediaItem(mediaID: video.id)),
                .note(PlanNoteItem(text: "Mời Hội Thánh đứng")),
            ])
        store.save(plan)
        return Source(
            store: store, plan: plan, theme: theme,
            songs: [try #require(store.presentations[first.id]), try #require(store.presentations[second.id])],
            image: image, video: video, background: background, unrelated: unrelated)
    }

    @Test("Nghiệm thu 5: xuất gói một chương trình rồi nhập vào thư viện trống: đủ tài liệu và media")
    func exportAndImportPlan() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let bundle = try dir.child("xuat").appendingPathComponent("chua-nhat.tcbundle")
        try await source.store.exportBundle(planID: source.plan.id, to: bundle)
        #expect(fileExists(bundle))

        // Gói chỉ chứa thứ chương trình dùng, theo cấu trúc thư viện.
        let archive = try Archive(url: bundle, accessMode: .read)
        let paths = Set(archive.map(\.path))
        #expect(paths.contains("manifest.json"))
        #expect(paths.contains("plans/\(source.plan.id.uuidString).json"))
        #expect(!paths.contains("presentations/\(source.unrelated.id.uuidString).json"))
        #expect(paths.contains("media/\(source.background.id.rawValue).jpg"))
        // manifest, chương trình, 2 bài, 1 mẫu, 3 media (mỗi media một tệp nội dung và một tệp thông tin).
        let expectedCount = 11
        #expect(paths.count == expectedCount)

        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let inspection = try await target.inspectBundle(at: bundle)
        #expect(inspection.manifest.kind == .plan)
        #expect(inspection.manifest.rootIDs == [source.plan.id])
        #expect(inspection.manifest.bibleTranslations == ["vi1925"])
        #expect(inspection.missingTranslations == ["vi1925"])
        #expect(inspection.conflicts.isEmpty)
        #expect(inspection.unchangedIDs.isEmpty)
        #expect(inspection.existingMediaIDs.isEmpty)
        #expect(Set(inspection.presentations.map(\.id)) == Set(source.songs.map(\.id)))

        try await target.importBundle(at: bundle, resolutions: [:])
        #expect(target.plans[source.plan.id] == source.plan)
        for song in source.songs {
            #expect(target.presentations[song.id] == song)
        }
        #expect(target.presentations[source.unrelated.id] == nil)
        #expect(target.themes[source.theme.id] == source.theme)
        for info in [source.image, source.video, source.background] {
            #expect(target.media[info.id] == info)
            let url = try #require(target.mediaURL(info.id))
            let original = try #require(source.store.mediaURL(info.id))
            #expect(try Data(contentsOf: url) == Data(contentsOf: original))
        }
        await target.close()

        // Dữ liệu đã nằm trên đĩa: mở lại vẫn đủ.
        let reopened = try await LibraryStore.open(
            at: dir.url.appendingPathComponent("dich"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: clock))
        #expect(reopened.plans[source.plan.id] == source.plan)
        #expect(reopened.media.count == 3)
        await reopened.close()
        await source.store.close()
    }

    @Test("Nghiệm thu 5: nhập lần hai báo xung đột đúng id; giữ cả hai, thay, bỏ qua làm đúng")
    func secondImportReportsConflicts() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await source.store.exportBundle(planID: source.plan.id, to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await target.importBundle(at: bundle, resolutions: [:])

        // Nhập lại gói y hệt: không xung đột, mọi tài liệu giống hệt, media đã có.
        let same = try await target.inspectBundle(at: bundle)
        #expect(same.conflicts.isEmpty)
        #expect(same.unchangedIDs == Set([source.plan.id, source.theme.id] + source.songs.map(\.id)))
        #expect(same.existingMediaIDs == [source.image.id, source.video.id, source.background.id])

        // Sửa ở thư viện đích rồi nhập lại: xung đột đúng các id đã sửa.
        var first = try #require(target.presentations[source.songs[0].id])
        first.title = "Chúa Là Đá Muôn Đời (bản Hội Thánh B)"
        clock.advance(by: 60)
        target.save(first)
        var second = try #require(target.presentations[source.songs[1].id])
        second.tags = ["đã sửa"]
        target.save(second)
        var plan = try #require(target.plans[source.plan.id])
        plan.title = "Chúa Nhật 30/11 (đã sửa)"
        target.save(plan)
        let inspection = try await target.inspectBundle(at: bundle)
        #expect(Set(inspection.conflicts.map(\.id)) == [source.songs[0].id, source.songs[1].id, source.plan.id])
        let firstConflict = try #require(inspection.conflicts.first { $0.id == source.songs[0].id })
        #expect(firstConflict.kind == .presentation)
        #expect(firstConflict.bundleTitle == "Chúa Là Đá Muôn Đời")
        #expect(firstConflict.libraryTitle == "Chúa Là Đá Muôn Đời (bản Hội Thánh B)")
        #expect(inspection.unchangedIDs == [source.theme.id])

        // Thiếu cách xử lý: không nhập gì.
        await #expect(throws: LibraryStoreError.self) {
            try await target.importBundle(at: bundle, resolutions: [source.songs[0].id: .skip])
        }
        #expect(target.presentations.count == 2)

        try await target.importBundle(
            at: bundle,
            resolutions: [source.songs[0].id: .keepBoth, source.songs[1].id: .replace, source.plan.id: .keepBoth])
        // Giữ cả hai: bản thư viện còn nguyên, bản trong gói có mã mới và tên thêm "(bản sao)".
        #expect(target.presentations[first.id]?.title == "Chúa Là Đá Muôn Đời (bản Hội Thánh B)")
        let copy = try #require(
            target.presentations.values.first { $0.title == "Chúa Là Đá Muôn Đời (bản sao)" })
        #expect(copy.id != first.id)
        #expect(copy.groups == source.songs[0].groups)
        // Thay: bản trong gói thay bản thư viện; bản cũ nằm trong thùng rác.
        #expect(target.presentations[second.id] == source.songs[1])
        let trash = try FileManager.default.contentsOfDirectory(
            atPath: dir.url.appendingPathComponent("dich/.trash").path)
        #expect(trash.count == 1)
        #expect(trash.allSatisfy { $0.hasPrefix(second.id.uuidString) })
        // Chương trình giữ cả hai: bản sao trỏ tới bản sao của bài đã "giữ cả hai".
        #expect(target.plans[plan.id]?.title == "Chúa Nhật 30/11 (đã sửa)")
        let planCopy = try #require(target.plans.values.first { $0.id != plan.id })
        #expect(planCopy.title == "Chúa Nhật 30/11/2026 (bản sao)")
        let referenced = planCopy.items.compactMap { item -> UUID? in
            if case .presentation(let entry) = item { return entry.presentationID }
            return nil
        }
        #expect(referenced == [copy.id, second.id])
        #expect(target.presentations.count == 3)
        await target.close()
        await source.store.close()
    }

    @Test("Giữ cả hai một Cảnh: mục chương trình, hành động vào mục và hành động trang trỏ sang bản sao (T7)")
    func keepBothLookRemapsReferences() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: try dir.child("nguon"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let look = OutputLook(name: "Cảnh giảng", canvasSize: .fullHD, regions: [LookRegion(component: .slide)])
        store.save(look)
        var song = makeSong(1, title: "Bài có đổi Cảnh")
        _ = song.groups[0].slides[0].setActions([.setLook(.program, lookID: look.id)])
        song.lookID = look.id
        store.save(song)
        let plan = ServicePlan(
            title: "Chúa Nhật", date: "2026-12-27",
            items: [
                .presentation(
                    PlanPresentationItem(
                        presentationID: song.id, lookID: look.id, entryActions: [.setLook(.program, lookID: look.id)]))
            ])
        store.save(plan)
        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await store.exportBundle(planID: plan.id, to: bundle)

        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        var local = look
        local.name = "Cảnh giảng của máy nhận"
        local.regions = []
        target.save(local)
        let inspection = try await target.inspectBundle(at: bundle)
        #expect(inspection.conflicts.map(\.id) == [look.id])
        try await target.importBundle(at: bundle, resolutions: [look.id: .keepBoth])

        let copy = try #require(target.looks.values.first { $0.id != look.id && $0.name.hasPrefix("Cảnh giảng (") })
        #expect(target.looks[look.id]?.name == "Cảnh giảng của máy nhận")
        let importedPlan = try #require(target.plans[plan.id])
        #expect(importedPlan.items.first?.lookID == copy.id)
        #expect(importedPlan.items.first?.entryActions == [.setLook(.program, lookID: copy.id)])
        let importedSong = try #require(target.presentations[song.id])
        #expect(importedSong.groups[0].slides[0].actions == [.setLook(.program, lookID: copy.id)])
        #expect(importedSong.lookID == copy.id)
        await target.close()
        await store.close()
    }

    @Test("Gói bộ trình chiếu mang theo Cảnh đi kèm của bài và của media trong bài (T1.31)")
    func presentationBundleCarriesAttachedLooks() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let songLook = OutputLook(name: "Cảnh bài", canvasSize: .fullHD, regions: [LookRegion(component: .slide)])
        let mediaLook = OutputLook(name: "Cảnh clip", canvasSize: .fullHD, regions: [LookRegion(component: .clip)])
        let other = OutputLook(name: "Không dùng", canvasSize: .fullHD, regions: [])
        for look in [songLook, mediaLook, other] { source.store.save(look) }
        var song = try #require(source.store.presentations[source.songs[0].id])
        song.lookID = songLook.id
        source.store.save(song)
        let collected = source.store.collect(presentationIDs: [song.id], themeIDs: [], mediaIDs: [])
        let used = try #require(collected.media.first)
        var info = used
        info.lookID = mediaLook.id
        try await source.store.updateMediaInfo(info)
        let bundle = dir.url.appendingPathComponent("bai-canh.tcbundle")
        try await source.store.exportBundle(presentationIDs: [song.id], to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await target.importBundle(at: bundle, resolutions: [:])
        #expect(Set(target.looks.keys) == [songLook.id, mediaLook.id])
        #expect(target.presentations[song.id]?.lookID == songLook.id)
        #expect(target.media[used.id]?.lookID == mediaLook.id)
        await target.close()
        await source.store.close()
    }

    @Test("Xuất gói bộ trình chiếu kèm mẫu và media; gói hỏng hoặc media sai mã băm bị từ chối")
    func presentationBundleAndValidation() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let bundle = dir.url.appendingPathComponent("bai-hat.tcbundle")
        try await source.store.exportBundle(presentationIDs: [source.songs[0].id], to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let inspection = try await target.inspectBundle(at: bundle)
        #expect(inspection.manifest.kind == .presentation)
        #expect(inspection.plans.isEmpty)
        #expect(inspection.presentations.map(\.id) == [source.songs[0].id])
        #expect(inspection.themes.map(\.id) == [source.theme.id])
        #expect(Set(inspection.media.map(\.id)) == [source.image.id, source.background.id])
        #expect(inspection.missingTranslations.isEmpty)

        let missing = UUID()
        await #expect(throws: LibraryStoreError.documentNotFound(missing)) {
            try await source.store.exportBundle(presentationIDs: [missing], to: bundle)
        }

        let notZip = dir.url.appendingPathComponent("hong.tcbundle")
        try Data("không phải ZIP".utf8).write(to: notZip)
        await #expect(throws: LibraryStoreError.self) { try await target.inspectBundle(at: notZip) }

        // Gói có media bị sửa nội dung: mã băm không khớp, không nhập tệp đó.
        let tampered = dir.url.appendingPathComponent("sua.tcbundle")
        try rewriteBundle(bundle, to: tampered) { path, data in
            if path == "media/\(source.image.id.rawValue).png" {
                data[0] ^= 0xFF
            }
        }
        await #expect(throws: LibraryStoreError.mediaChecksumMismatch(source.image.id)) {
            try await target.importBundle(at: tampered, resolutions: [:])
        }
        #expect(target.mediaURL(source.image.id) == nil)

        // Dò lỗi T27: tệp media dài hơn cỡ đã khai bị dừng giữa chừng, không ghi hết ra đĩa, không để lại tệp tạm.
        let inflated = dir.url.appendingPathComponent("phinh.tcbundle")
        try rewriteBundle(bundle, to: inflated) { path, data in
            if path == "media/\(source.image.id.rawValue).png" {
                data.append(Data(count: 4 * 1_024 * 1_024))
            }
        }
        let error = await #expect(throws: LibraryStoreError.self) {
            try await target.importBundle(at: inflated, resolutions: [:])
        }
        #expect(error != LibraryStoreError.mediaChecksumMismatch(source.image.id))
        #expect(target.mediaURL(source.image.id) == nil)
        let leftovers = try FileManager.default.contentsOfDirectory(
            atPath: target.layout.url(LibraryLayout.mediaDirectory).path)
        #expect(!leftovers.contains { $0.hasSuffix(".tmp") })
        await target.close()
        await source.store.close()
    }

    @Test("Hộp Mở gói (G2): ba ô số, dòng sẽ thêm, media, tiến độ chép và kết quả nhập")
    func importSummaryFirstImport() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await source.store.exportBundle(planID: source.plan.id, to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let summary = BundleImportSummary(try await target.inspectBundle(at: bundle))
        #expect(summary.addCount == 4)
        #expect(summary.unchangedCount == 0)
        #expect(summary.conflictCount == 0)
        #expect(summary.addBreakdown == "1 chương trình, 2 bộ, 1 mẫu")
        #expect(summary.additions.first?.detail == "Chương trình · 6 mục")
        #expect(
            summary.additions.contains {
                $0.title == "Ân Điển Lạ Lùng" && $0.isSong && $0.detail.hasPrefix("Bài hát · ")
            })
        #expect(summary.footnote(summary.defaultResolutions) == "Không có mục trùng")
        #expect(summary.subtitle(timeZone: .gmt).hasPrefix("Chương trình buổi nhóm · tạo "))
        #expect(summary.subtitle(timeZone: .gmt).hasSuffix(" · 4 mục, 3 tệp media"))
        let media = try #require(summary.mediaNote)
        #expect(media.lead == "Media: 3 tệp, 12 KB.")
        #expect(media.rest == "Chép cả 3 tệp vào thư viện.")
        #expect(summary.bibleNote?.lead == "Gói cần bản Kinh Thánh VI1925 mà thư viện chưa có.")

        var reports: [BundleImportProgress] = []
        let outcome = try await target.importBundle(at: bundle, resolutions: [:]) { reports.append($0) }
        #expect(reports.map(\.copiedFiles) == [0, 1, 2, 3])
        #expect(reports.last?.fraction == 1)
        #expect(reports.last?.text == "Đang chép media 3 / 3 · 12 / 12 KB")
        #expect(outcome.copiedMediaCount == 3)
        #expect(outcome.importedIDs.count == 4)
        #expect(outcome.planID == source.plan.id)
        #expect(summary.doneText(outcome).lead == "Đã thêm 4 mục và 3 tệp media.")
        #expect(summary.doneText(outcome).rest.isEmpty)
        await target.close()
        await source.store.close()
    }

    @Test("Hộp Mở gói (G2): mục trùng mặc định Giữ cả hai, mục đang lên màn không Thay, câu kết quả")
    func importSummaryConflicts() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await source.store.exportBundle(planID: source.plan.id, to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        try await target.importBundle(at: bundle, resolutions: [:])
        var first = try #require(target.presentations[source.songs[0].id])
        first.title = "Chúa Là Đá Muôn Đời (bản Hội Thánh B)"
        target.save(first)
        var second = try #require(target.presentations[source.songs[1].id])
        second.tags = ["đã sửa"]
        target.save(second)
        var plan = try #require(target.plans[source.plan.id])
        plan.title = "Chúa Nhật 30/11 (đã sửa)"
        target.save(plan)

        let summary = BundleImportSummary(try await target.inspectBundle(at: bundle))
        #expect(summary.addCount == 0)
        #expect(summary.addBreakdown == "Không có mục mới")
        #expect(summary.unchangedCount == 1)
        #expect(summary.conflictCount == 3)
        let firstRow = try #require(summary.conflicts.first { $0.id == first.id })
        #expect(firstRow.title == "Chúa Là Đá Muôn Đời")
        #expect(firstRow.detail == "Bài hát · thư viện đang có “Chúa Là Đá Muôn Đời (bản Hội Thánh B)”")
        #expect(summary.conflicts.first { $0.id == second.id }?.detail == "Bài hát · cùng tên, khác nội dung")
        #expect(summary.mediaNote?.rest == "Mọi tệp đã có trong thư viện (cùng nội dung) nên không chép lại.")
        #expect(summary.defaultResolutions.values.allSatisfy { $0 == .keepBoth })

        // Bài thứ hai đang lên màn: chọn Thay thì về Giữ cả hai.
        let picks = summary.resolutions(
            [second.id: .replace, plan.id: .skip, UUID(): .replace], locked: [second.id])
        #expect(picks == [first.id: .keepBoth, second.id: .keepBoth, plan.id: .skip])
        #expect(summary.footnote(picks) == "3 mục trùng: 2 giữ cả hai, 1 bỏ qua")
        let replacing = summary.resolutions([second.id: .replace, plan.id: .skip], locked: [])
        #expect(summary.footnote(replacing) == "3 mục trùng: 1 giữ cả hai, 1 thay, 1 bỏ qua")

        let outcome = try await target.importBundle(at: bundle, resolutions: replacing)
        #expect(outcome.copiedMediaCount == 0)
        #expect(outcome.replacedIDs == [second.id])
        #expect(outcome.skippedIDs == [plan.id])
        #expect(outcome.copies.keys.sorted() == [first.id])
        // Chương trình bỏ qua: mở chương trình của thư viện.
        #expect(outcome.planID == plan.id)
        let done = summary.doneText(outcome)
        #expect(done.lead == "Đã thêm 2 mục.")
        #expect(
            done.rest
                == "Bỏ qua 1 mục giống hệt. “Chúa Là Đá Muôn Đời (bản sao)” nằm cạnh bản cũ; “Ân Điển Lạ Lùng”: bản cũ "
                + "đã vào Thùng rác; “Chúa Nhật 30/11/2026”: giữ bản của thư viện.")
        await target.close()
        await source.store.close()
    }

    @Test("Hộp Mở gói (G2): Dừng giữa lúc chép media thì thư viện không đổi, không còn tệp tạm; nhập lại vẫn đủ")
    func importCancelLeavesNothing() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await source.store.exportBundle(planID: source.plan.id, to: bundle)
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        let plansBefore = target.plans.count
        let presentationsBefore = target.presentations.count

        final class Holder { var task: Task<BundleImportOutcome, any Error>? }
        let holder = Holder()
        let task = Task { @MainActor in
            try await target.importBundle(at: bundle, resolutions: [:]) { report in
                // Dừng ngay sau tệp media đầu tiên.
                if report.copiedFiles == 1 { holder.task?.cancel() }
            }
        }
        holder.task = task
        await #expect(throws: CancellationError.self) { _ = try await task.value }
        #expect(target.media.isEmpty)
        #expect(target.plans.count == plansBefore)
        #expect(target.presentations.count == presentationsBefore)
        #expect(target.themes[source.theme.id] == nil)
        let mediaDir = dir.url.appendingPathComponent("dich/media")
        let left = (try? FileManager.default.contentsOfDirectory(atPath: mediaDir.path)) ?? []
        #expect(left.isEmpty)

        // Nhập lại sau khi dừng: đủ như chưa từng dừng.
        let outcome = try await target.importBundle(at: bundle, resolutions: [:])
        #expect(outcome.copiedMediaCount == 3)
        #expect(target.plans[source.plan.id] == source.plan)
        #expect(target.media.count == 3)
        await target.close()
        await source.store.close()
    }

    @Test("Hộp Mở gói (G2): dung lượng và giờ tạo gói viết kiểu Việt")
    func importSummaryFormatting() {
        #expect(BundleImportSummary.size(3_240_000_000) == "3,2 GB")
        #expect(BundleImportSummary.size(400_000_000, unitOf: 1_100_000_000) == "0,4 GB")
        #expect(BundleImportSummary.size(640_400_000) == "640 MB")
        #expect(BundleImportSummary.size(12_288) == "12 KB")
        #expect(BundleImportSummary.size(10) == "1 KB")
        #expect(BundleImportSummary.size(0) == "0 KB")
        let date = Date(timeIntervalSince1970: 1_798_296_000)  // 26/12/2026 21:40 giờ Việt Nam
        let vietnam = TimeZone(secondsFromGMT: 7 * 3_600) ?? .gmt
        #expect(BundleImportSummary.stamp(date, timeZone: vietnam) == "26/12/2026 21:40")
        let progress = BundleImportProgress(copiedFiles: 2, totalFiles: 5, copiedBytes: 0, totalBytes: 0)
        #expect(progress.fraction == 0.4)
        #expect(progress.text == "Đang chép media 2 / 5")
    }

    /// Dò lỗi 25/12, T15: gói có hai tệp cùng mã tài liệu (tên UUID chữ hoa và chữ thường) làm văng hộp Mở gói
    /// ("Duplicate values for key"). Nay chỉ lấy tệp đầu, hộp Mở gói và nhập chạy bình thường.
    @Test("Gói có hai tệp cùng mã: không văng, chỉ lấy một bản")
    func duplicateDocumentID() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let source = try await makeSource(dir, clock: clock)
        let bundle = dir.url.appendingPathComponent("chua-nhat.tcbundle")
        try await source.store.exportBundle(planID: source.plan.id, to: bundle)
        let song = source.songs[0]
        let upper = "presentations/\(song.id.uuidString).json"
        let lower = "presentations/\(song.id.uuidString.lowercased()).json"
        let doubled = dir.url.appendingPathComponent("trung-ma.tcbundle")
        var songData = Data()
        try rewriteBundle(bundle, to: doubled) { path, data in
            if path == upper { songData = data }
            guard path == "manifest.json",
                var object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                let files = object["files"] as? [String]
            else { return }
            object["files"] = files + [lower]
            data = (try? JSONSerialization.data(withJSONObject: object)) ?? data
        }
        #expect(!songData.isEmpty)
        let archive = try Archive(url: doubled, accessMode: .update)
        let payload = songData
        try archive.addEntry(with: lower, type: .file, uncompressedSize: Int64(payload.count)) { position, size in
            payload.subdata(in: Int(position)..<min(Int(position) + size, payload.count))
        }

        // Thư viện đích đã có bài, để bài trong gói thành mục trùng (đường văng cũ).
        let target = try await LibraryStore.open(
            at: try dir.child("dich"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock))
        var changed = song
        changed.title = "Bản khác của bài"
        target.save(changed)
        let inspection = try await target.inspectBundle(at: doubled)
        #expect(inspection.presentations.filter { $0.id == song.id }.count == 1)
        let summary = BundleImportSummary(inspection)
        #expect(summary.conflicts.filter { $0.id == song.id }.count == 1)
        #expect(summary.defaultResolutions[song.id] == .keepBoth)
        let outcome = try await target.importBundle(at: doubled, resolutions: summary.defaultResolutions)
        _ = summary.doneText(outcome)
        #expect(target.presentations.values.filter { $0.title.hasPrefix(song.title) }.count == 1)
        await target.close()
        await source.store.close()
    }

    /// Chép gói sang tệp mới, cho phép sửa nội dung từng tệp. Hàm trả về thì tệp ZIP đã đóng.
    private func rewriteBundle(_ source: URL, to destination: URL, edit: (String, inout Data) -> Void) throws {
        let original = try Archive(url: source, accessMode: .read)
        let rebuilt = try Archive(url: destination, accessMode: .create)
        for entry in original {
            var data = Data()
            _ = try original.extract(entry) { data.append($0) }
            edit(entry.path, &data)
            let payload = data
            let provider: Provider = { position, size in
                let start = Int(position)
                return payload.subdata(in: start..<min(start + size, payload.count))
            }
            try rebuilt.addEntry(
                with: entry.path, type: .file, uncompressedSize: Int64(payload.count), provider: provider)
        }
    }
}
