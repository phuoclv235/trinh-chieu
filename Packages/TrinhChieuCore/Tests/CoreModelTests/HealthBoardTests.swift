import Foundation
import Testing

@testable import CoreModel

/// TR.9 PR 4: phần thuần của Bảng Tình trạng (dải nhịp, trạng thái hàng, kết luận, ô sức khoẻ, dòng thời gian).
@Suite("Chẩn đoán: Bảng Tình trạng (TR.9)")
struct HealthBoardTests {
    static let launched = Date(timeIntervalSince1970: 1_800_000_000)
    static let utc = TimeZone(identifier: "UTC") ?? .current

    private func at(_ offset: TimeInterval) -> Date { Self.launched.addingTimeInterval(offset) }

    private func event(_ offset: TimeInterval, _ code: EventCode, role: DeviceRole? = nil, duration: Double? = nil)
        -> DiagnosticEvent
    {
        DiagnosticEvent(at: at(offset), code: code, role: role, duration: duration)
    }

    @Test("Không có sự kiện: màn và loa luôn hiện, Ổn; vạch trước lúc mở app là chưa có dữ liệu")
    func quietBoard() {
        let rows = HealthBoard.devices(events: [], launchedAt: Self.launched, now: at(300), timeZone: Self.utc)
        #expect(rows.map(\.role) == [.audioOutput, .display])
        for row in rows {
            #expect(row.level == .ok)
            #expect(row.marks.count == HealthBoard.bucketCount)
            #expect(row.marks.prefix(30).allSatisfy { $0 == .unknown })
            #expect(row.marks.suffix(30).allSatisfy { $0 == .present })
        }
        let verdict = HealthBoard.verdict(devices: rows, health: [])
        #expect(verdict.level == .ok)
    }

    @Test("Màn đang vắng: hàng Vắng mức lỗi, vạch từ lúc rớt là vắng; kết luận đếm một việc")
    func displayAbsent() {
        let events = [event(500, .outputDisplayLost, role: .display)]
        let rows = HealthBoard.devices(events: events, launchedAt: Self.launched, now: at(600), timeZone: Self.utc)
        let display = rows.first { $0.role == .display }
        #expect(display?.level == .problem)
        #expect(display?.drops == 1)
        #expect(display?.hint != nil)
        // 100 giây vắng = 10 vạch cuối.
        #expect(display?.marks.suffix(10).allSatisfy { $0 == .absent } == true)
        #expect(display?.marks.dropLast(10).last == .present)
        let verdict = HealthBoard.verdict(devices: rows, health: [])
        #expect(verdict.level == .problem)
        #expect(verdict.title.contains("1"))
    }

    @Test("Rớt rồi có lại: hàng Ổn ghi giờ có lại, quãng vắng hiện trên dải")
    func backAgain() {
        let events = [
            event(400, .audioOutputLost, role: .audioOutput),
            event(430, .audioOutputBack, role: .audioOutput, duration: 30),
        ]
        let rows = HealthBoard.devices(events: events, launchedAt: Self.launched, now: at(600), timeZone: Self.utc)
        let audio = rows.first { $0.role == .audioOutput }
        #expect(audio?.level == .ok)
        #expect(audio?.drops == 1)
        #expect(audio?.status.contains("08:07") == true)  // 1_800_000_430 = 08:07:10 UTC
        #expect(audio?.marks.contains(.absent) == true)
    }

    @Test("Sự kiện mất bị gộp: dựng lại quãng vắng từ thời lượng của sự kiện có lại")
    func gapFromDuration() {
        let events = [event(580, .audioOutputBack, role: .audioOutput, duration: 40)]
        let rows = HealthBoard.devices(events: events, launchedAt: Self.launched, now: at(600), timeZone: Self.utc)
        let audio = rows.first { $0.role == .audioOutput }
        #expect(audio?.marks.suffix(6).filter { $0 == .absent }.count ?? 0 >= 4)
    }

    @Test("Chập chờn: có sự kiện chập chờn gần đây thì hàng Chập chờn mức cần xem, có lời khuyên")
    func flapping() {
        var events: [DiagnosticEvent] = []
        for index in 0..<3 {
            let base = 500 + Double(index) * 10
            events.append(event(base, .inputCameraLost, role: .camera))
            events.append(event(base + 2, .inputCameraBack, role: .camera, duration: 2))
        }
        events.append(DiagnosticEvent(at: at(525), code: DeviceRole.camera.flappingCode, role: .camera, count: 3))
        let rows = HealthBoard.devices(events: events, launchedAt: Self.launched, now: at(560), timeZone: Self.utc)
        let camera = rows.first { $0.role == .camera }
        #expect(camera?.level == .attention)
        #expect(camera?.drops == 3)
        #expect(camera?.hint?.isEmpty == false)
        #expect(camera?.marks.contains(.unsteady) == true || camera?.marks.contains(.absent) == true)
        // Sau 2 phút yên thì về Ổn.
        let later = HealthBoard.devices(events: events, launchedAt: Self.launched, now: at(800), timeZone: Self.utc)
        #expect(later.first { $0.role == .camera }?.level == .ok)
    }

    @Test("Sự kiện trước lúc mở app không tính")
    func beforeLaunchIgnored() {
        let events = [event(-100, .outputDisplayLost, role: .display)]
        let rows = HealthBoard.devices(events: events, launchedAt: Self.launched, now: at(60), timeZone: Self.utc)
        #expect(rows.first { $0.role == .display }?.level == .ok)
    }

    @Test("Ô sức khoẻ: chưa có số đo, có số đo, bộ nhớ tăng đều, đĩa gần đầy, nhiệt cao")
    func metrics() {
        let empty = HealthBoard.metrics(samples: [], events: [], now: at(5), timeZone: Self.utc)
        #expect(empty.first { $0.id == "memory" }?.value == "–")

        let sample = HealthSample(
            at: at(590), footprintMB: 1_843, cpuPercent: 23.4, thermal: .serious, diskFreeGB: 3.2)
        let growth = DiagnosticEvent(at: at(500), code: .diagMemoryGrowth, value: 5.3)
        let rows = HealthBoard.metrics(samples: [sample], events: [growth], now: at(600), timeZone: Self.utc)
        let memory = rows.first { $0.id == "memory" }
        #expect(memory?.value == "1,8 GB")
        #expect(memory?.level == .attention)
        #expect(memory?.detail?.contains("5,3") == true)
        #expect(rows.first { $0.id == "cpu" }?.value == "23%")
        #expect(rows.first { $0.id == "thermal" }?.level == .attention)
        #expect(rows.first { $0.id == "disk" }?.level == .attention)

        let verdict = HealthBoard.verdict(devices: [], health: rows)
        #expect(verdict.title.contains("3"))

        // Số đo cũ hơn 1 phút thì không dùng.
        let stale = HealthBoard.metrics(samples: [sample], events: [], now: at(900), timeZone: Self.utc)
        #expect(stale.first { $0.id == "memory" }?.value == "–")
    }

    @Test("Ổ thư viện, mạng, máy con vắng: câu gợi ý riêng, không dùng câu cắm lại gắn đúng vai cũ")
    func absentHintPerRole() {
        let generic = HealthBoard.absentHint(.display)
        for role in [DeviceRole.libraryDrive, .network, .node, .zoomBridge] {
            #expect(HealthBoard.absentHint(role) != generic)
        }
        let events = [event(500, DeviceRole.libraryDrive.lostCode, role: .libraryDrive)]
        let rows = HealthBoard.devices(events: events, launchedAt: Self.launched, now: at(600), timeZone: Self.utc)
        let drive = rows.first { $0.role == .libraryDrive }
        #expect(drive?.level == .problem)
        #expect(drive?.hint == HealthBoard.absentHint(.libraryDrive))
    }

    @Test("Đĩa trống dưới 1 GB hiện MB (46 MB không thành 0 GB), vẫn cần xem")
    func diskBelowOneGB() {
        #expect(HealthBoard.diskText(0.045) == "46 MB")
        #expect(HealthBoard.diskText(0) == "0 MB")
        #expect(HealthBoard.diskText(3.2) == "3,2 GB")
        let sample = HealthSample(at: at(590), footprintMB: 500, cpuPercent: 5, thermal: .nominal, diskFreeGB: 0.045)
        let rows = HealthBoard.metrics(samples: [sample], events: [], now: at(600), timeZone: Self.utc)
        let disk = rows.first { $0.id == "disk" }
        #expect(disk?.value == "46 MB")
        #expect(disk?.level == .attention)
    }

    @Test("Ô khung hình: đếm khung rớt trong 1 phút qua theo đầu ra; từ 30 khung là cần xem")
    func frameRows() {
        let samples = [
            HealthSample(at: at(530), footprintMB: 500, droppedFrames: ["program": 40]),
            HealthSample(at: at(550), footprintMB: 500, droppedFrames: ["stage": 2]),
            HealthSample(at: at(590), footprintMB: 500, droppedFrames: ["stage": 1]),
        ]
        let rows = HealthBoard.metrics(samples: samples, events: [], now: at(600), timeZone: Self.utc)
        #expect(rows.first { $0.id == "frames-program" }?.level == .ok)  // 40 khung lúc 530 đã quá 1 phút
        #expect(rows.first { $0.id == "frames-stage" }?.value == "rớt 3")
        #expect(rows.first { $0.id == "frames-broadcast" } == nil)
        let burst = HealthBoard.metrics(
            samples: [HealthSample(at: at(595), footprintMB: 500, droppedFrames: ["program": 31])], events: [],
            now: at(600), timeZone: Self.utc)
        #expect(burst.first { $0.id == "frames-program" }?.level == .attention)
    }

    @Test("Ô màn điều khiển: vừa đứng trong 10 phút là cần xem; khựng nhẹ vẫn mượt")
    func controllerHitch() {
        let hitch = DiagnosticEvent(at: at(100), code: .diagHitch, duration: 0.31)
        let rows = HealthBoard.metrics(samples: [], events: [hitch], now: at(200), timeZone: Self.utc)
        let ui = rows.first { $0.id == "ui" }
        #expect(ui?.level == .ok)
        #expect(ui?.detail?.contains("0,3") == true)
        let stall = DiagnosticEvent(at: at(150), code: .diagStall, duration: 3)
        let stalled = HealthBoard.metrics(samples: [], events: [hitch, stall], now: at(200), timeZone: Self.utc)
        #expect(stalled.first { $0.id == "ui" }?.level == .attention)
    }

    @Test("Dòng thời gian: mới trước, lọc theo mức, mốc đánh dấu luôn hiện, giờ có giây")
    func timeline() {
        let events = [
            event(10, .diagMark),
            event(20, .outputDisplayLost, role: .display),
            event(25, .outputDisplayBack, role: .display, duration: 5),
            event(30, .diagHitch, duration: 0.2),
        ]
        let all = HealthBoard.timeline(events, filter: .all, timeZone: Self.utc)
        #expect(all.count == 4)
        #expect(all.first?.code == EventCode.diagHitch.rawValue)
        #expect(all.first?.time == "08:00:30")
        #expect(all.first { $0.code == EventCode.outputDisplayBack.rawValue }?.text.contains("5") == true)
        let errors = HealthBoard.timeline(events, filter: .errors, timeZone: Self.utc)
        #expect(errors.map(\.code) == [EventCode.outputDisplayLost.rawValue, EventCode.diagMark.rawValue])
        #expect(errors.last?.isMark == true)
        let limited = HealthBoard.timeline(events, filter: .all, limit: 2, timeZone: Self.utc)
        #expect(limited.count == 2)
        #expect(Set(all.map(\.id)).count == all.count)
    }

    @Test("Cảnh báo chập chờn gộp một dòng, viết hoa tên vai")
    func flappingText() {
        let text = HealthBoard.flappingWarning(role: .audioOutput, drops: 4, minutes: 0)
        #expect(text.contains("4"))
        #expect(text.contains("1 phút"))
        #expect(text.first?.isUppercase == true)
    }
}
