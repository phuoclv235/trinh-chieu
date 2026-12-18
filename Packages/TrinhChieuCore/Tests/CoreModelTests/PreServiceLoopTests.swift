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

    @Test("Số giây riêng từng ảnh: thay số giây chung, kẹp 3...120, không phải số thì dùng số chung; video bỏ qua")
    func perImageSeconds() {
        func entry(_ number: Int, _ hold: Double?) -> PreServiceLoop.Entry {
            PreServiceLoop.Entry(mediaID: Self.image(number).mediaID, kind: .image, holdSeconds: hold)
        }
        let video = PreServiceLoop.Entry(mediaID: "b00000000001", kind: .video, duration: 30, holdSeconds: 5)
        let entries = [entry(1, nil), entry(2, 12), entry(3, 1), entry(4, 500), entry(5, .nan), video]
        let (presentation, warnings) = Self.build(entries, options: PreServiceLoop.Options(secondsPerImage: 6))
        #expect(warnings.isEmpty)
        let seconds = presentation.groups.flatMap(\.slides).map { $0.autoAdvance?.after }
        #expect(seconds == [6, 12, 3, 120, 6, 32])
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

    @Test("TB.5 PR 3: đếm ngược trên LED thay khối chữ; trang đầu đặt đồng hồ tới giờ, chạy, đưa khối lên")
    func ledCountdown() throws {
        let style = CountdownStyle.corner.id
        let led = PreServiceLoop.LedCountdown(slot: 1, hour: 9, minute: 30, style: style)
        let options = PreServiceLoop.Options(ledCountdown: led)
        let (presentation, _) = Self.build([Self.image(1), Self.image(2)], options: options)
        let slides = presentation.groups.flatMap(\.slides)
        #expect(slides.allSatisfy { $0.elements.isEmpty })
        #expect(
            slides[0].actions.prefix(3) == [
                .setTimer(1, .countdownTo(hour: 9, minute: 30)), .startTimer(1),
                .setLedCountdown(slot: 1, style: style),
            ])
        #expect(slides[1].actions.count == 1)
        #expect(PreServiceLoop.isLoop(presentation))
        // Giờ sai: về khối chữ như cũ.
        let bad = PreServiceLoop.Options(
            ledCountdown: PreServiceLoop.LedCountdown(slot: 1, hour: 25, minute: 0, style: nil))
        let (fallback, _) = Self.build([Self.image(1)], options: bad)
        #expect(fallback.groups.first?.slides.first?.elements.count == 1)
        #expect(PreServiceLoop.anchor(for: .bottomLeading) == .bottomLeft)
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
