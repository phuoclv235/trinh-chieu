import Foundation
import Testing

@testable import CoreModel

/// TR.6: thiết bị rớt và cắm lại được ghi vào nhật ký sự cố, không ghi tên hay mã thiết bị.
@Suite("Nhật ký thiết bị rớt (TR.6)")
struct DeviceIncidentTrackerTests {
    static let start = Date(timeIntervalSince1970: 1_800_000_000)
    static let context = DeviceIncidentTracker.Context(
        activity: "đổi slide", recentCommands: ["goLive"], mode: "live", isShowing: true, appVersion: "0.9 (1)",
        osVersion: "15.2")

    @Test("Rớt rồi cắm lại: hai bản ghi cùng id, bản sau có thời lượng; báo lặp không ghi thêm")
    func lostThenRegained() throws {
        var tracker = DeviceIncidentTracker()
        let maybeLost = tracker.lost("wing-usb", role: .audioOutput, at: Self.start, context: Self.context)
        let lost = try #require(maybeLost)
        #expect(lost.kind == .deviceLost && lost.device == .audioOutput && lost.duration == nil)
        #expect(lost.isShowing && lost.mode == "live" && lost.recentCommands == ["goLive"])
        #expect(tracker.lost("wing-usb", role: .audioOutput, at: Self.start + 1, context: Self.context) == nil)
        #expect(tracker.missing(.audioOutput) == ["wing-usb"])
        let maybeBack = tracker.regained("wing-usb", at: Self.start + 3.5)
        let back = try #require(maybeBack)
        #expect(back.id == lost.id && back.duration == 3.5 && back.startedAt == Self.start)
        #expect(tracker.regained("wing-usb", at: Self.start + 4) == nil)
        #expect(tracker.missing(.audioOutput).isEmpty)
    }

    @Test("Cắm lại khi chưa từng ghi rớt (máy mở lúc thiết bị chưa cắm rồi cắm vào): không ghi gì")
    func regainedWithoutLoss() {
        var tracker = DeviceIncidentTracker()
        #expect(tracker.regained("loa", at: Self.start) == nil)
    }

    @Test("Đối chiếu danh sách màn vắng: màn mới vắng ghi rớt, màn có lại ghi thời lượng; vai khác không đụng")
    func reconcileDisplays() {
        var tracker = DeviceIncidentTracker()
        _ = tracker.lost("wing-usb", role: .audioOutput, at: Self.start, context: Self.context)
        let first = tracker.reconcile(missing: ["led", "nhac"], role: .display, at: Self.start, context: Self.context)
        #expect(first.count == 2 && first.allSatisfy { $0.device == .display && $0.duration == nil })
        #expect(
            tracker.reconcile(missing: ["led", "nhac"], role: .display, at: Self.start + 1, context: Self.context)
                .isEmpty)
        let second = tracker.reconcile(missing: ["nhac"], role: .display, at: Self.start + 10, context: Self.context)
        #expect(second.count == 1 && second[0].duration == 10 && second[0].id == first[0].id)
        #expect(tracker.missing(.display) == ["nhac"])
        #expect(tracker.missing(.audioOutput) == ["wing-usb"])
    }

    @Test("Bản ghi không mang khoá thiết bị; ghi rồi đọc lại giữ vai; vai lạ của bản mới hơn bỏ trường, giữ dòng")
    func privacyAndCoding() throws {
        var tracker = DeviceIncidentTracker()
        let maybeRecord = tracker.lost(
            "AppleUSBAudioEngine:Behringer:WING:SN-QZXW", role: .display, at: Self.start, context: Self.context)
        let record = try #require(maybeRecord)
        let data = try JSONEncoder().encode(record)
        let text = String(decoding: data, as: UTF8.self)
        // Số máy giả có chữ không thể xuất hiện trong mã UUID ngẫu nhiên hay mốc thời gian (từng dùng "1234" và trùng
        // ngẫu nhiên với chữ số của bản ghi, CI-14 17/12).
        #expect(!text.contains("Behringer") && !text.contains("SN-QZXW"))
        #expect(try JSONDecoder().decode(IncidentRecord.self, from: data) == record)

        let future = text.replacingOccurrences(of: "\"display\"", with: "\"midiController\"")
        let decoded = try JSONDecoder().decode(IncidentRecord.self, from: Data(future.utf8))
        #expect(decoded.kind == .deviceLost && decoded.device == nil)
    }

    @Test("Thiết bị rớt không phải sự cố nghiêm trọng: không báo lúc mở, chạm trần 200 bản ghi thì bị bỏ")
    func notSerious() {
        #expect(!IncidentKind.deviceLost.isSerious)
        let record = IncidentRecord(kind: .deviceLost, startedAt: Self.start, device: .audioOutput)
        #expect(IncidentNotice.previousRun([record], recoveryShown: false, now: Self.start) == nil)
        var throttle = IncidentThrottle()
        var written = 0
        for index in 0..<(IncidentThrottle.maxRecordsPerRun + 50) {
            let lost = IncidentRecord(
                kind: .deviceLost, startedAt: Self.start + Double(index), device: .display)
            written += throttle.admit(lost, now: Self.start + Double(index)).count
        }
        #expect(written == IncidentThrottle.maxRecordsPerRun)
        #expect(throttle.droppedCount == 50)
        let stall = IncidentRecord(kind: .stall, startedAt: Self.start, duration: 3)
        #expect(throttle.admit(stall, now: Self.start + 300).count == 1)
    }

    @Test("Lời báo cho bản ghi thiết bị rớt")
    func noticeText() {
        let back = IncidentRecord(kind: .deviceLost, startedAt: Self.start, duration: 3, device: .audioOutput)
        #expect(
            IncidentNotice.deviceLost(back, time: "10:42")
                == "Lần chạy trước thiết bị âm thanh đã chọn bị rớt lúc 10:42, có lại sau 3 giây")
        let gone = IncidentRecord(kind: .deviceLost, startedAt: Self.start, device: .display)
        #expect(
            IncidentNotice.deviceLost(gone, time: "10:42")
                == "Lần chạy trước màn của một đầu ra bị rớt lúc 10:42 và chưa có lại")
    }
}
