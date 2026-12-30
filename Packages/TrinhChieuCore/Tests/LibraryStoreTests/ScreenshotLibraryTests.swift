import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// Bộ dữ liệu thử dùng chung cho chụp giao diện (`docs/tieu-chi-kiem-giao-dien.md` mục 2): ba chương trình Thường, Khó,
/// Trống; bài hát 8 đoạn trở lên, bài 40 trang, tên dài; 30 media tên dài (28 ảnh, 1 video, 1 âm thanh tự tạo trong
/// `scripts/du-lieu-thu/media/`, không bản quyền); một danh sách phát dài và một danh sách trống.
///
/// Chạy thường (CI): dựng vào thư mục tạm, mở lại và kiểm không tệp nào lỗi, để bộ dữ liệu luôn khớp định dạng hiện tại.
/// Biến môi trường `TRINHCHIEU_DU_LIEU_THU=<thư mục>` (do `scripts/du-lieu-thu.sh nap` đặt): dựng thẳng vào thư mục đó.
@MainActor struct ScreenshotLibraryTests {
    static let environmentKey = "TRINHCHIEU_DU_LIEU_THU"
    static let marker = ".du-lieu-thu"

    @Test("Bộ dữ liệu thử chụp giao diện dựng được và mở lại không lỗi")
    func buildsAndReopens() async throws {
        let temporary = try TemporaryDirectory()
        let target = ProcessInfo.processInfo.environment[Self.environmentKey].map {
            URL(fileURLWithPath: $0, isDirectory: true)
        }
        let root = try target ?? temporary.child("thu-vien")
        try Self.requireEmptyOrMarked(root)
        try await ScreenshotLibrary.build(at: root, mediaSources: Self.mediaSources)

        let reopened = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock()))
        #expect(reopened.loadProblems.isEmpty)
        #expect(reopened.plans.count == 3)
        #expect(reopened.plans.values.contains { $0.items.isEmpty })
        #expect(reopened.media.count == 30)
        #expect(reopened.presentations.values.contains { $0.groups.count >= 8 })
        #expect(reopened.presentations.values.contains { $0.groups.flatMap(\.slides).count >= 40 })
        #expect(reopened.mediaPlaylists.values.contains { $0.items.isEmpty })
        await reopened.close()
    }

    static var mediaSources: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("scripts/du-lieu-thu/media", isDirectory: true)
    }

    /// Chỉ ghi vào thư mục trống hoặc thư mục có dấu `.du-lieu-thu` (đã là bộ dữ liệu thử): không bao giờ ghi vào thư viện
    /// thật. Thư mục có dấu thì xoá sạch rồi dựng lại.
    static func requireEmptyOrMarked(_ root: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        let contents = try manager.contentsOfDirectory(atPath: root.path)
        guard !contents.isEmpty else { return }
        guard contents.contains(marker) else { throw ScreenshotLibrary.Refusal.notEmpty(root.path) }
        try manager.removeItem(at: root)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
    }
}

@MainActor enum ScreenshotLibrary {
    enum Refusal: Error { case notEmpty(String) }

    static let created = Date(timeIntervalSince1970: 1_798_000_000)

    static func build(at root: URL, mediaSources: URL) async throws {
        try Data("Bộ dữ liệu thử chụp giao diện. Xoá được.\n".utf8)
            .write(to: root.appendingPathComponent(ScreenshotLibraryTests.marker))
        let store = try await LibraryStore.open(
            at: root, fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: FakeClock(created)))

        // Media: tên gốc dài có dấu, xếp vào ba ngăn.
        var images: [MediaID] = []
        for number in 1...28 {
            let file = mediaSources.appendingPathComponent(String(format: "anh-%02d.png", number))
            var info = try await store.importMedia(from: file)
            let names = number <= 15 ? backgroundNames : (number <= 22 ? overlayNames : clipNames)
            info.originalName = names[number % names.count] + " \(number).png"
            info.pixelSize = PixelSize(width: 320, height: 180)
            try await store.updateMediaInfo(info)
            images.append(info.id)
        }
        var video = try await store.importMedia(from: mediaSources.appendingPathComponent("video-thu.mp4"))
        video.originalName = "Video mở đầu buổi nhóm Chúa Nhật cuối năm, bản dựng lại có phụ đề hai thứ tiếng.mp4"
        video.pixelSize = PixelSize(width: 640, height: 360)
        video.duration = 6
        try await store.updateMediaInfo(video)
        var audio = try await store.importMedia(from: mediaSources.appendingPathComponent("am-thanh-thu.m4a"))
        audio.originalName = "Nhạc nền chờ trước giờ nhóm, đàn dương cầm êm nhẹ không lời.m4a"
        audio.duration = 8
        try await store.updateMediaInfo(audio)
        var roles: [MediaID: MediaRole?] = [video.id: .clip]
        for (index, id) in images.enumerated() {
            roles[id] = index < 15 ? .background : (index < 22 ? .overlay : .clip)
        }
        try await store.setMediaRoles(roles)
        store.createMediaPlaylist(
            name: "Nền cho phần thờ phượng và cầu nguyện chung của Hội Thánh, tuần cuối năm",
            defaultLayer: .background, items: Array(images.prefix(15)))
        store.createMediaPlaylist(name: "Danh sách trống", defaultLayer: .overlay)

        // Bài hát (lời tự viết, không lấy từ bài có bản quyền).
        let normal = (1...5).map { song(number: $0, title: normalTitles[$0 - 1], verses: 3) }
        let manyGroups = manySectionSong()
        let forty = song(
            number: 40, title: "Bài ca dài bốn mươi trang để thử lưới Trang chiếu khi có rất nhiều thẻ cùng lúc",
            verses: 10, slidesPerGroup: 4, chorus: false)
        let announcement = Presentation(
            kind: .generic,
            title: "Thông báo tuần này: lịch tĩnh nguyện, lớp Kinh Thánh thiếu nhi và buổi thông công cuối năm",
            createdAt: created, modifiedAt: created,
            groups: [
                SlideGroup(
                    label: GroupLabel(kind: .custom, custom: "Thông báo"),
                    slides: [
                        textSlide("Lớp Kinh Thánh thiếu nhi\nSáng Chúa Nhật, 8 giờ"),
                        textSlide(
                            "Tĩnh nguyện đầu năm\nMỗi sáng lúc 5 giờ 30, từ thứ Hai đến thứ Bảy, tại phòng nhóm nhỏ"),
                        textSlide("Thông công cuối năm\nMời cả gia đình cùng đến"),
                    ])
            ], category: .announcement)
        for presentation in normal + [manyGroups, forty, announcement] {
            store.save(presentation)
        }

        // Chương trình Thường, Khó, Trống.
        func songItem(_ presentation: Presentation) -> ServicePlanItem {
            .presentation(PlanPresentationItem(presentationID: presentation.id))
        }
        store.save(
            ServicePlan(
                title: "Buổi nhóm Chúa Nhật", date: "2027-01-03", plannedStart: "09:00",
                items: [
                    .header(PlanHeaderItem(title: "Thờ phượng")),
                    songItem(normal[0]), songItem(normal[1]), songItem(normal[2]),
                    .header(PlanHeaderItem(title: "Lời Chúa")),
                    .note(PlanNoteItem(text: "Mục sư giảng")),
                    songItem(normal[3]),
                    .media(PlanMediaItem(mediaID: video.id)),
                    songItem(announcement),
                ]))
        store.save(
            ServicePlan(
                title: "Chương trình thờ phượng và cảm tạ cuối năm của Hội Thánh cùng các ban ngành, có tên rất dài",
                date: "2027-01-10", plannedStart: "18:30",
                items: [
                    .header(PlanHeaderItem(title: "Phần một: thờ phượng, cầu nguyện và cảm tạ Chúa vì năm qua")),
                    songItem(manyGroups), songItem(forty), songItem(normal[4]), songItem(normal[0]),
                    .media(
                        PlanMediaItem(
                            mediaID: images[0], title: "Hình nền phần cầu nguyện chung, đổi mỗi khi qua đoạn mới")),
                    .media(PlanMediaItem(mediaID: audio.id)),
                    .header(PlanHeaderItem(title: "Phần hai: Lời Chúa")),
                    .note(PlanNoteItem(text: "Mục sư giảng, khoảng 35 phút, nhắc màn hình nhắc trước 5 phút")),
                    songItem(normal[1]), songItem(normal[2]), songItem(normal[3]),
                    .media(PlanMediaItem(mediaID: video.id)),
                    songItem(announcement),
                ]))
        store.save(ServicePlan(title: "Chương trình trống", date: "2027-01-17"))
        await store.flush()
        await store.close()
    }

    // MARK: - Nội dung

    static let normalTitles = [
        "Ngợi Khen Đấng Ban Sự Sống", "Ân Điển Như Dòng Sông", "Ánh Sáng Giữa Đêm", "Dâng Trọn Đời Con",
        "Muôn Dân Hãy Hát",
    ]

    static let backgroundNames = [
        "Nền xanh thẳm cho phần cầu nguyện chung buổi tối", "Nền ấm cho phần thờ phượng mở đầu",
        "Nền sáng dịu cho phần đọc Lời Chúa",
    ]
    static let overlayNames = ["Lớp phủ khung tên người làm chứng ở góc dưới", "Lớp phủ dải thông báo mép trên"]
    static let clipNames = ["Ảnh bìa chương trình cảm tạ cuối năm bản ngang", "Ảnh tập thể ban hát thờ phượng"]

    static let lines = [
        "Ngợi khen Chúa, Đấng ban sự sống", "Lòng con dâng lên lời cảm tạ", "Ân điển Ngài như dòng sông mát",
        "Chảy tràn qua từng ngày con sống", "Ngài là ánh sáng giữa đêm tối", "Dẫn con qua mọi nẻo đường đời",
        "Con xin dâng trọn cả cuộc đời", "Cho Chúa yêu thương, Đấng Cứu Rỗi", "Hát lên, hỡi muôn dân khắp nơi",
        "Tôn vinh Danh Chúa đến muôn đời", "Dù sóng gió hay khi bình yên", "Ngài vẫn luôn thành tín với con",
        "Lời Ngài là đèn soi chân con, là ánh sáng cho đường lối con đi mỗi ngày", "Ha-lê-lu-gia, A-men",
    ]

    static func textSlide(_ text: String) -> Slide {
        Slide(elements: [.text(TextElement(slot: .body, text: text))])
    }

    static func lyricSlides(seed: Int, count: Int) -> [Slide] {
        (0..<count).map { index in
            let first = lines[(seed + index * 2) % lines.count]
            let second = lines[(seed + index * 2 + 1) % lines.count]
            return textSlide("\(first)\n\(second)")
        }
    }

    static func song(
        number: Int, title: String, verses: Int, slidesPerGroup: Int = 2, chorus: Bool = true
    ) -> Presentation {
        var groups = (1...verses).map { verse in
            SlideGroup(
                label: GroupLabel(kind: .verse, number: verse),
                slides: lyricSlides(seed: number + verse * 3, count: slidesPerGroup))
        }
        if chorus {
            groups.insert(
                SlideGroup(label: GroupLabel(kind: .chorus), slides: lyricSlides(seed: number, count: 2)), at: 1)
        }
        let order = chorus ? [groups[0], groups[1]] + groups.dropFirst(2).flatMap { [$0, groups[1]] } : groups
        let arrangement = Arrangement(name: "Mặc định", groupIDs: order.map(\.id))
        return Presentation(
            kind: .song, title: title, createdAt: created, modifiedAt: created, tags: ["thờ phượng"],
            song: SongInfo(number: String(number), hymnal: "Bài thử", authors: ["Nhóm soạn thử"]),
            groups: groups, arrangements: [arrangement], activeArrangementID: arrangement.id)
    }

    /// Bài 9 đoạn, thứ tự hát 12 chip: thử dải chip thứ tự hát và dải màu đoạn.
    static func manySectionSong() -> Presentation {
        let labels: [GroupLabel] = [
            GroupLabel(kind: .intro), GroupLabel(kind: .verse, number: 1), GroupLabel(kind: .verse, number: 2),
            GroupLabel(kind: .prechorus), GroupLabel(kind: .chorus), GroupLabel(kind: .verse, number: 3),
            GroupLabel(kind: .bridge), GroupLabel(kind: .tag), GroupLabel(kind: .ending),
        ]
        let groups = labels.enumerated().map { index, label in
            SlideGroup(label: label, slides: lyricSlides(seed: index * 5, count: 2))
        }
        let order = [0, 1, 3, 4, 2, 3, 4, 5, 6, 4, 7, 8].map { groups[$0].id }
        let arrangement = Arrangement(name: "Thứ tự hát buổi tối", groupIDs: order)
        return Presentation(
            kind: .song,
            title: "Con Đến Bên Ngài Với Tấm Lòng Cảm Tạ, Ngợi Khen Đấng Thành Tín Suốt Năm Qua (bản hòa âm cuối năm)",
            createdAt: created, modifiedAt: created, tags: ["thờ phượng", "cuối năm"],
            song: SongInfo(number: "9", hymnal: "Bài thử", authors: ["Nhóm soạn thử"]), groups: groups,
            arrangements: [arrangement], activeArrangementID: arrangement.id)
    }
}
