import Foundation
import Testing

@testable import CoreModel

@Suite("TD.6: dựng Vòng trước giờ nhóm")
struct PreServiceLoopTests {
    static let canvas = PixelSize(width: 1_920, height: 1_080)
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func image(_ number: Int) -> PreServiceLoop.Entry {
        PreServiceLoop.Entry(mediaID: MediaID(String(format: "a%011d", number)), kind: .image)
    }

    static func build(
        _ entries: [PreServiceLoop.Entry], options: PreServiceLoop.Options = PreServiceLoop.Options()
    ) -> (presentation: Presentation, warnings: [PreServiceLoop.BuildWarning]) {
        PreServiceLoop.build(title: "Thông báo", entries: entries, options: options, canvas: canvas, at: now)
    }

    @Test("Không có media: không trang, cảnh báo, không phải vòng")
    func empty() {
        let (presentation, warnings) = Self.build([])
        #expect(presentation.groups.isEmpty)
        #expect(warnings == [.empty])
        #expect(!PreServiceLoop.isLoop(presentation))
    }

    @Test("Một ảnh: một trang tự về chính nó")
    func single() {
        let (presentation, warnings) = Self.build([Self.image(1)])
        let slides = presentation.groups.flatMap(\.slides)
        #expect(warnings.isEmpty)
        #expect(slides.count == 1)
        #expect(slides.first?.autoAdvance?.after == 8)
        #expect(slides.first?.autoAdvance?.then == .firstSlideOfItem)
        #expect(slides.first?.background.mediaID == Self.image(1).mediaID)
        #expect(PreServiceLoop.isLoop(presentation))
        #expect(presentation.tags == [PreServiceLoop.tag])
    }

    @Test("50 media: đúng thứ tự, sang trang kế, trang cuối về đầu; video sang khi phát hết, trần theo thời lượng")
    func many() {
        var entries = (0..<48).map { Self.image($0) }
        entries.insert(PreServiceLoop.Entry(mediaID: "b00000000001", kind: .video, duration: 42), at: 10)
        entries.insert(PreServiceLoop.Entry(mediaID: "b00000000002", kind: .video, duration: 4_000), at: 20)
        let (presentation, warnings) = Self.build(entries, options: PreServiceLoop.Options(secondsPerImage: 5))
        let slides = presentation.groups.flatMap(\.slides)
        #expect(warnings.isEmpty)
        #expect(slides.count == 50)
        #expect(slides.map(\.background.mediaID) == entries.map(\.mediaID))
        for slide in slides.dropLast() {
            #expect(slide.autoAdvance?.then == .next)
        }
        #expect(slides.last?.autoAdvance?.then == .firstSlideOfItem)
        #expect(slides[0].autoAdvance?.after == 5)
        #expect(slides[10].autoAdvance?.after == 44)
        #expect(slides[20].autoAdvance?.after == 600)
        // T1.19: video sang khi phát hết; số giây chỉ là trần chờ. Ảnh vẫn hẹn giờ thường.
        #expect(slides[10].advancesOnMediaEnd)
        #expect(slides[20].advancesOnMediaEnd)
        #expect(!slides[0].advancesOnMediaEnd)
        // Video không lặp: hết video thì sang trang.
        #expect(slides[10].background.loop == false)
        #expect(slides[0].background.loop == true)
        #expect(PreServiceLoop.isLoop(presentation))
    }

    @Test("Số giây riêng từng ảnh: mặc định 8 giây, kẹp 3 đến 120, không hữu hạn thì lấy số giây chung; video bỏ qua")
    func perEntrySeconds() {
        var custom = Self.image(1)
        custom.seconds = 20
        var short = Self.image(2)
        short.seconds = 1
        var long = Self.image(3)
        long.seconds = 999
        var broken = Self.image(4)
        broken.seconds = .infinity
        // Video bỏ qua số giây riêng: sang trang khi phát hết, số giây chỉ là trần chờ.
        let video = PreServiceLoop.Entry(mediaID: "b00000000002", kind: .video, duration: 42, seconds: 15)
        let entries = [Self.image(0), custom, short, long, broken, video]
        let (presentation, warnings) = Self.build(entries)
        let slides = presentation.groups.flatMap(\.slides)
        let seconds = slides.prefix(5).compactMap { $0.autoAdvance?.after }
        let expected: [Double] = [8, 20, 3, 120, 8]
        #expect(seconds == expected)
        #expect(warnings.isEmpty)
        #expect(slides.last?.autoAdvance?.after == 42 + PreServiceLoop.videoCeilingMargin)
        #expect(Self.image(0).seconds == nil)
    }

    @Test("Video không có thời lượng: trần chờ 600 giây, vẫn sang khi phát hết, có cảnh báo; âm thanh bị bỏ")
    func unknownDurationAndAudio() {
        let entries = [
            PreServiceLoop.Entry(mediaID: "b00000000001", kind: .video, duration: nil),
            PreServiceLoop.Entry(mediaID: "b00000000002", kind: .video, duration: .nan),
            PreServiceLoop.Entry(mediaID: "c00000000001", kind: .audio),
            Self.image(1),
        ]
        let (presentation, warnings) = Self.build(entries, options: PreServiceLoop.Options(secondsPerImage: 12))
        let slides = presentation.groups.flatMap(\.slides)
        #expect(slides.count == 3)
        #expect(slides.compactMap { $0.autoAdvance?.after } == [600, 600, 12])
        #expect(slides.map(\.advancesOnMediaEnd) == [true, true, false])
        #expect(
            warnings == [
                .skippedAudio("c00000000001"), .unknownDuration("b00000000001"), .unknownDuration("b00000000002"),
            ])
    }

    @Test("Số giây mỗi ảnh kẹp 3...120; giá trị không phải số dùng 8", arguments: [(1.0, 3.0), (500, 120), (.nan, 8)])
    func clampSeconds(value: Double, expected: Double) {
        let (presentation, _) = Self.build([Self.image(1)], options: PreServiceLoop.Options(secondsPerImage: value))
        #expect(presentation.groups.first?.slides.first?.autoAdvance?.after == expected)
    }

    @Test("Đồng hồ đếm ngược: chữ động ở góc chọn, nằm trong khung vẽ; tắt thì trang không có chữ")
    func countdown() throws {
        for corner in PreServiceLoop.Corner.allCases {
            let options = PreServiceLoop.Options(countdownCorner: corner)
            let (presentation, _) = Self.build([Self.image(1)], options: options)
            let slide = try #require(presentation.groups.first?.slides.first)
            guard case .text(let element)? = slide.elements.first else {
                Issue.record("thiếu khối chữ đếm ngược")
                continue
            }
            #expect(element.text == "{{countdown}}")
            let frame = element.frame
            #expect(frame.x >= 0 && frame.y >= 0)
            #expect(frame.x + frame.width <= Self.canvas.width)
            #expect(frame.y + frame.height <= Self.canvas.height)
            let isLeft = corner == .topLeading || corner == .bottomLeading
            #expect((frame.x < Self.canvas.width / 2) == isLeft)
        }
        let (plain, _) = Self.build([Self.image(1)], options: PreServiceLoop.Options(countdown: false))
        #expect(plain.groups.first?.slides.first?.elements.isEmpty == true)
    }

    @Test("Quá 200 media: cắt bớt, có cảnh báo")
    func truncated() {
        let (presentation, warnings) = Self.build((0..<205).map { Self.image($0) })
        #expect(presentation.groups.flatMap(\.slides).count == PreServiceLoop.maxSlides)
        #expect(warnings == [.truncated(5)])
    }

    @Test("Khứ hồi tệp; trang tắt hay thiếu tự sang trang thì không còn là vòng")
    func roundTripAndIsLoop() throws {
        let (presentation, _) = Self.build([Self.image(1), Self.image(2), Self.image(3)])
        let data = try DocumentCoding.encode(presentation)
        let decoded = try DocumentCoding.decode(Presentation.self, from: data)
        #expect(decoded == presentation)
        #expect(PreServiceLoop.isLoop(decoded))

        var broken = presentation
        broken.groups[0].slides[1].setActions([])
        #expect(!PreServiceLoop.isLoop(broken))
        var lastDisabled = presentation
        lastDisabled.groups[0].slides[2].enabled = false
        #expect(!PreServiceLoop.isLoop(lastDisabled))
    }
}

@Suite("TD.6: trường atPlannedStart trong chương trình")
struct PlannedStartCodingTests {
    static func json(_ extra: String) -> String {
        """
        {"type":"presentation","id":"00000000-0000-4000-8000-000000000001",\
        "presentationID":"00000000-0000-4000-8000-000000000002"\(extra)}
        """
    }

    @Test("Khứ hồi ba giá trị; thiếu là nil và ghi lại không có trường")
    func roundTrip() throws {
        for behavior in PlannedStartBehavior.allCases {
            let item = ServicePlanItem.presentation(
                PlanPresentationItem(id: fixedID(1), presentationID: fixedID(2), atPlannedStart: behavior))
            let data = try JSONEncoder().encode(item)
            #expect(try JSONDecoder().decode(ServicePlanItem.self, from: data) == item)
        }
        let old = try JSONDecoder().decode(ServicePlanItem.self, from: Data(Self.json("").utf8))
        guard case .presentation(let item) = old else {
            Issue.record("sai loại mục")
            return
        }
        #expect(item.atPlannedStart == nil)
        let encoded = String(decoding: try JSONEncoder().encode(old), as: UTF8.self)
        #expect(!encoded.contains("atPlannedStart"))
    }

    @Test(
        "Giá trị lạ hoặc sai kiểu: nil, mục vẫn đọc được",
        arguments: [#","atPlannedStart":"dance""#, #","atPlannedStart":3"#]
    )
    func unknownValue(extra: String) throws {
        let decoded = try JSONDecoder().decode(ServicePlanItem.self, from: Data(Self.json(extra).utf8))
        guard case .presentation(let item) = decoded else {
            Issue.record("sai loại mục")
            return
        }
        #expect(item.id == fixedID(1))
        #expect(item.atPlannedStart == nil)
    }
}
