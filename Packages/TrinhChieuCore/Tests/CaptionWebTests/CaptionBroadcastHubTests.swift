import Foundation
import LiveCaption
import Testing

@testable import CaptionWeb

@Suite("TP.7: hub phát phụ đề tới điện thoại")
struct CaptionBroadcastHubTests {
    @Test("So ảnh chụp theo id: dòng mới thành line, cùng id đổi chữ thành revise, không đổi thì im")
    func diffLinesAndRevisions() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let viewer = try #require(await hub.subscribe(language: .vietnamese).subscription)
        #expect(await hub.takePending(viewer).map(\.kind) == [.resync])
        await hub.update(frame: frame(vi: [line(1, "Chào mừng")]))
        await hub.update(frame: frame(vi: [line(1, "Chào mừng anh chị em"), line(2, "đến với buổi nhóm")]))
        await hub.update(frame: frame(vi: [line(1, "Chào mừng anh chị em"), line(2, "đến với buổi nhóm")]))
        let events = await hub.takePending(viewer)
        #expect(events.map(\.kind) == [.line, .revise, .line])
        #expect(events.map(\.sequence) == [1, 2, 3])
        #expect(events[1].data == #"{"id":"00000000-0000-0000-0000-000000000001","text":"Chào mừng anh chị em"}"#)
        let id = "00000000-0000-0000-0000-000000000001"
        let expected = #"{"at":1800000001,"id":""# + id + #"","origin":"machine","text":"Chào mừng"}"#
        #expect(events[0].data == expected)
    }

    @Test("Câu Kinh Thánh mang ref và origin scripture; ngôn ngữ ngoài vi, en bị bỏ qua")
    func scriptureAndUnknownLanguage() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let viewer = try #require(await hub.subscribe(language: .english).subscription)
        _ = await hub.takePending(viewer)
        let scripture = CaptionOrigin.scripture(translation: "KJV", reference: "John 3:16")
        let verse = line(5, "For God so loved the world", origin: scripture)
        var other = frame(en: [verse])
        other.lines[CaptionLanguage(rawValue: "fr")] = [line(6, "Car Dieu a tant aimé")]
        await hub.update(frame: other)
        let events = await hub.takePending(viewer)
        #expect(events.count == 1)
        #expect(events[0].data.contains(#""origin":"scripture","ref":"John 3:16""#))
        #expect(await hub.snapshot(.vietnamese).lines.isEmpty)
    }

    @Test("Tắt trang: closeAll đóng luồng mọi người xem, không còn ai giữ chỗ (D4)")
    func closeAllViewers() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let first = try #require(await hub.subscribe(language: .vietnamese).subscription)
        _ = try #require(await hub.subscribe(language: .english).subscription)
        _ = await hub.takePending(first)
        await hub.closeAll()
        #expect(await hub.viewerCount == 0)
        #expect(await hub.next(first) == nil)
    }

    @Test("Lời gốc đi riêng trên luồng src")
    func originalLanguage() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        await hub.update(original: [line(1, "Good morning, church.", origin: .passthrough)])
        let snapshot = await hub.snapshot(.source)
        #expect(snapshot.lines.map(\.text) == ["Good morning, church."])
        #expect(snapshot.lines.first?.origin == "passthrough")
    }

    @Test("Nối lại bằng Last-Event-ID: không lặp, không sót")
    func resumeWithoutGapsOrDuplicates() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        for number in 1...10 {
            await hub.update(frame: frame(vi: [line(number, "Dòng \(number)")]))
        }
        let viewer = try #require(await hub.subscribe(language: .vietnamese, lastEventID: 6).subscription)
        let events = await hub.takePending(viewer)
        #expect(events.map(\.sequence) == [7, 8, 9, 10])
        #expect(events.allSatisfy { $0.kind == .line })
        let current = try #require(await hub.subscribe(language: .vietnamese, lastEventID: 10).subscription)
        #expect(await hub.takePending(current).isEmpty)
    }

    @Test("Last-Event-ID quá cũ hoặc lớn hơn số hiện có (máy chủ khởi động lại): resync")
    func staleOrFutureIDResyncs() async throws {
        let hub = CaptionBroadcastHub(limits: .init(replay: 4), clock: TestClock())
        for number in 1...10 {
            await hub.update(frame: frame(vi: [line(number, "Dòng \(number)")]))
        }
        let stale = try #require(await hub.subscribe(language: .vietnamese, lastEventID: 2).subscription)
        let resync = await hub.takePending(stale)
        #expect(resync.map(\.kind) == [.resync])
        #expect(resync.first?.sequence == 10)
        let future = try #require(await hub.subscribe(language: .vietnamese, lastEventID: 99).subscription)
        #expect(await hub.takePending(future).map(\.kind) == [.resync])
        let edge = try #require(await hub.subscribe(language: .vietnamese, lastEventID: 6).subscription)
        #expect(await hub.takePending(edge).map(\.sequence) == [7, 8, 9, 10])
    }

    @Test("Người mới vào nhận 30 dòng cuối trong resync")
    func resyncCarriesLastThirtyLines() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        await hub.setTitle(church: "Hội Thánh Tin Lành", service: "Buổi nhóm sáng Chúa Nhật")
        await hub.setStatus(.live)
        for number in 1...45 {
            await hub.update(frame: frame(vi: [line(number, "Dòng \(number)")]))
        }
        let snapshot = await hub.snapshot(.vietnamese)
        #expect(snapshot.lines.count == 30)
        #expect(snapshot.lines.first?.text == "Dòng 16")
        #expect(snapshot.state == .live && snapshot.church == "Hội Thánh Tin Lành")
    }

    @Test("Người xem chậm: hàng đợi không quá 64; tràn thì thay cả hàng bằng một resync")
    func slowViewerGetsResync() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let slow = try #require(await hub.subscribe(language: .vietnamese).subscription)
        for number in 1...200 {
            await hub.update(frame: frame(vi: [line(number, "Dòng \(number)")]))
            #expect(await hub.queuedCount(slow) <= 64)
        }
        let events = await hub.takePending(slow)
        #expect(events.count <= 64)
        #expect(events.first?.kind == .resync)
        // Sau resync các sự kiện vẫn liên tục: số thứ tự tăng đúng 1.
        let sequences = events.map(\.sequence)
        #expect(zip(sequences, sequences.dropFirst()).allSatisfy { $1 == $0 + 1 })
        #expect(sequences.last == 200)
    }

    @Test("Người thứ 301 bị từ chối; rời đi thì có chỗ; giới hạn kẹp 50...1.000")
    func viewerCap() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        var subscriptions: [CaptionBroadcastHub.Subscription] = []
        for index in 0..<300 {
            let language = WebLanguage.allCases[index % 3]
            subscriptions.append(try #require(await hub.subscribe(language: language).subscription))
        }
        #expect(await hub.subscribe(language: .vietnamese) == .full)
        #expect(await hub.viewerCounts() == [.vietnamese: 100, .english: 100, .source: 100])
        await hub.unsubscribe(subscriptions[0])
        await hub.unsubscribe(subscriptions[0])
        #expect(await hub.subscribe(language: .vietnamese).subscription != nil)
        #expect(CaptionBroadcastHub.Limits(maxViewers: 5).maxViewers == 50)
        #expect(CaptionBroadcastHub.Limits(maxViewers: 99_999).maxViewers == 1_000)
    }

    @Test("Đang chờ sự kiện thì nhận ngay khi có; huỷ đăng ký thì next trả nil")
    func waitingReaderWakes() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let viewer = try #require(await hub.subscribe(language: .vietnamese).subscription)
        #expect(await hub.next(viewer)?.kind == .resync)
        async let waiting = hub.next(viewer)
        try await Task.sleep(nanoseconds: 20_000_000)
        await hub.update(frame: frame(vi: [line(1, "A-men")]))
        #expect(await waiting?.kind == .line)
        async let closed = hub.next(viewer)
        try await Task.sleep(nanoseconds: 20_000_000)
        await hub.unsubscribe(viewer)
        #expect(await closed == nil)
        #expect(await hub.next(viewer) == nil)
    }

    @Test("Luồng AsyncStream: đọc được, dừng đọc thì huỷ đăng ký")
    func streamUnsubscribesOnTermination() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let viewer = try #require(await hub.subscribe(language: .vietnamese).subscription)
        let stream = hub.events(viewer)
        var iterator = stream.makeAsyncIterator()
        #expect(await iterator.next()?.kind == .resync)
        await hub.update(frame: frame(vi: [line(1, "Ha-lê-lu-gia")]))
        #expect(await iterator.next()?.kind == .line)
        await hub.unsubscribe(viewer)
        #expect(await iterator.next() == nil)
        #expect(await hub.viewerCount == 0)
    }

    @Test("Giữ kết nối: 15 giây không có gì thì gửi dòng chú thích SSE")
    func keepAlive() async throws {
        let clock = TestClock()
        let hub = CaptionBroadcastHub(clock: clock)
        let viewer = try #require(await hub.subscribe(language: .vietnamese).subscription)
        _ = await hub.next(viewer)
        clock.advance(by: 10)
        await hub.sendKeepAlives()
        #expect(await hub.takePending(viewer).isEmpty)
        clock.advance(by: 5)
        await hub.sendKeepAlives()
        let events = await hub.takePending(viewer)
        #expect(events == [.keepAlive])
        #expect(WebEvent.keepAlive.sse.hasPrefix(":"))
    }

    @Test("Trạng thái phát tới mọi ngôn ngữ, chỉ khi đổi")
    func statusBroadcast() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        let vi = try #require(await hub.subscribe(language: .vietnamese).subscription)
        let src = try #require(await hub.subscribe(language: .source).subscription)
        _ = await hub.takePending(vi)
        _ = await hub.takePending(src)
        await hub.setStatus(.live)
        await hub.setStatus(.live)
        await hub.setStatus(.paused)
        #expect(await hub.takePending(vi).map(\.data) == [#"{"state":"live"}"#, #"{"state":"paused"}"#])
        #expect(await hub.takePending(src).count == 2)
    }

    @Test("Đặt lại: người đang xem nhận resync rỗng; người nối lại bằng số cũ cũng nhận resync")
    func resetClearsHistory() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        await hub.update(frame: frame(vi: [line(1, "Dòng cũ")]))
        let viewer = try #require(await hub.subscribe(language: .vietnamese).subscription)
        _ = await hub.takePending(viewer)
        await hub.reset()
        let events = await hub.takePending(viewer)
        #expect(events.map(\.kind) == [.resync])
        #expect(events.first?.data.contains(#""lines":[]"#) == true)
        let back = try #require(await hub.subscribe(language: .vietnamese, lastEventID: 1).subscription)
        #expect(await hub.takePending(back).map(\.kind) == [.resync])
    }

    @Test("Bộ nhớ có trần: 300 người xem, 2.000 sự kiện")
    func boundedMemory() async throws {
        let hub = CaptionBroadcastHub(clock: TestClock())
        for index in 0..<300 {
            _ = await hub.subscribe(language: WebLanguage.allCases[index % 3])
        }
        for number in 1...2_000 {
            await hub.update(frame: frame(vi: [line(number, "Dòng \(number)")], en: [line(100_000 + number, "Line")]))
            if number.isMultiple(of: 3) {
                await hub.update(original: [line(200_000 + number, "Source")])
            }
        }
        let limits = await hub.limits
        let bound = 3 * (limits.history + limits.replay) + 300 * limits.maxQueue
        #expect(await hub.bufferedCount() <= bound)
    }

    @Test("Định dạng SSE: id, event, data, dòng trống")
    func sseFormat() {
        let event = WebEvent(sequence: 12, kind: .status, data: #"{"state":"live"}"#)
        #expect(event.sse == "id: 12\nevent: status\ndata: {\"state\":\"live\"}\n\n")
    }
}
