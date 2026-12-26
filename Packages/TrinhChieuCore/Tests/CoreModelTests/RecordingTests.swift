import Foundation
import Testing

@testable import CoreModel

@Suite("Ghi hình (TG.1): cài đặt, tên tệp, chỗ trống, sổ ghi dở")
struct RecordingCoreTests {
    @Test("Cài đặt khứ hồi JSON; giá trị lạ về mặc định; JSON rỗng ra mặc định")
    func settingsCoding() throws {
        let settings = RecordingSettings(
            target: .program, frameRate: 25, codec: .hevc, folderPath: "/Volumes/Ghi/Buoi nhom",
            audio: .device(uid: "wing-usb", firstChannel: 25), audioOffsetMilliseconds: -120)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(RecordingSettings.self, from: data) == settings)
        let empty = try JSONDecoder().decode(RecordingSettings.self, from: Data("{}".utf8))
        #expect(empty == RecordingSettings())
        #expect(empty.target == .broadcast && empty.frameRate == 30 && empty.codec == .h264)
        #expect(empty.audio == .sameAsZoomSend && empty.folderPath == nil)
        let odd = """
            {"target":"stage","frameRate":60,"codec":"prores","folderPath":"   ",
             "audio":{"type":"device","firstChannel":0},"audioOffsetMilliseconds":99999}
            """
        let fixed = try JSONDecoder().decode(RecordingSettings.self, from: Data(odd.utf8))
        #expect(fixed.target == .broadcast && fixed.frameRate == 30 && fixed.codec == .h264)
        #expect(fixed.folderPath == nil && fixed.audio == .sameAsZoomSend && fixed.audioOffsetMilliseconds == 500)
        let channel = try JSONDecoder().decode(
            RecordingSettings.AudioSource.self, from: Data(#"{"type":"device","uid":"x","firstChannel":-3}"#.utf8))
        #expect(channel == .device(uid: "x", firstChannel: 1))
        #expect(RecordingSettings(audioOffsetMilliseconds: -9000).audioOffsetMilliseconds == -500)
    }

    @Test("Tốc độ bit và byte mỗi giây")
    func rates() {
        let h264 = RecordingSettings()
        #expect(h264.videoBitsPerSecond == 12_000_000)
        #expect(abs(h264.bytesPerSecond - (12_192_000.0 / 8 * 1.05)) < 0.001)
        #expect(RecordingSettings(codec: .hevc).videoBitsPerSecond == 8_000_000)
        #expect(RecordingSettings(audio: .none).bytesPerSecond == 12_000_000.0 / 8 * 1.05)
    }

    static let start: Date = {
        var parts = DateComponents()
        (parts.year, parts.month, parts.day, parts.hour, parts.minute) = (2026, 12, 20, 2, 5)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: parts) ?? Date(timeIntervalSince1970: 0)
    }()
    static let vietnam = TimeZone(secondsFromGMT: 7 * 3_600) ?? .current

    @Test("Tên tệp theo giờ +07, dấu tiếng Việt giữ nguyên, phần 2, trùng tên")
    func fileNames() {
        let name = RecordingFileNamer.name(
            start: Self.start, timeZone: Self.vietnam, planTitle: "Thờ phượng Chúa Nhật", part: 1, existing: [])
        #expect(name == "2026-12-20 09.05 Thờ phượng Chúa Nhật.mov")
        let second = RecordingFileNamer.name(
            start: Self.start, timeZone: Self.vietnam, planTitle: "Thờ phượng Chúa Nhật", part: 2, existing: [])
        #expect(second == "2026-12-20 09.05 Thờ phượng Chúa Nhật (phần 2).mov")
        var existing: Set<String> = []
        var names: [String] = []
        for _ in 0..<3 {
            let next = RecordingFileNamer.name(
                start: Self.start, timeZone: Self.vietnam, planTitle: "Buổi tối", part: 1, existing: existing)
            names.append(next)
            existing.insert(next.uppercased())
        }
        #expect(
            names == [
                "2026-12-20 09.05 Buổi tối.mov", "2026-12-20 09.05 Buổi tối 2.mov", "2026-12-20 09.05 Buổi tối 3.mov",
            ])
    }

    @Test("Tên chương trình: ký tự cấm, điều khiển, rỗng, 10.000 ký tự, dấu chấm đầu")
    func titles() {
        #expect(RecordingFileNamer.title("Lễ / Báp-têm: 2026?") == "Lễ Báp-têm 2026")
        #expect(RecordingFileNamer.title("a\u{0}\u{202E}b\n\tc") == "a b c")
        #expect(RecordingFileNamer.title(nil) == "Buổi nhóm")
        #expect(RecordingFileNamer.title("  *?<>|  ") == "Buổi nhóm")
        #expect(RecordingFileNamer.title("..ẩn") == "ẩn")
        let long = RecordingFileNamer.title(String(repeating: "Ha-lê-lu-gia ", count: 770))
        #expect(long.count <= RecordingFileNamer.maxTitleLength && !long.hasSuffix(" "))
        let name = RecordingFileNamer.name(
            start: Self.start, timeZone: Self.vietnam, planTitle: String(repeating: "x", count: 10_000), part: 1,
            existing: [])
        #expect(name.count < 100)
    }

    @Test("Canh chỗ trống đúng các ngưỡng; số âm, số cực lớn")
    func spaceGuard() {
        let settings = RecordingSettings()
        let perMinute = settings.bytesPerSecond * 60
        let floor = RecordingSpaceGuard.floorBytes
        #expect(RecordingSpaceGuard.level(freeBytes: floor - 1, settings: settings) == .full)
        #expect(RecordingSpaceGuard.level(freeBytes: -5, settings: settings) == .full)
        let fifteen = floor + Int64((perMinute * 15).rounded(.up))
        #expect(RecordingSpaceGuard.level(freeBytes: fifteen, settings: settings) == .ok)
        let fourteen = floor + Int64(perMinute * 14.9)
        #expect(RecordingSpaceGuard.level(freeBytes: fourteen, settings: settings) == .low(minutesLeft: 14))
        #expect(RecordingSpaceGuard.level(freeBytes: floor, settings: settings) == .low(minutesLeft: 0))
        #expect(RecordingSpaceGuard.level(freeBytes: .max, settings: settings) == .ok)
        #expect(RecordingSpaceGuard.minutesLeft(freeBytes: .max, settings: settings) > 1_000_000)
        let threeHours = floor + Int64((perMinute * 180).rounded(.up))
        #expect(RecordingSpaceGuard.coversPreflight(freeBytes: threeHours, settings: settings))
        #expect(!RecordingSpaceGuard.coversPreflight(freeBytes: threeHours - Int64(perMinute), settings: settings))
    }

    @Test("Sổ ghi dở: tệp còn thì báo; sổ hỏng, rỗng, tệp đã xoá thì không")
    func recovery() throws {
        let session = RecordingSession(
            startedAt: Self.start, parts: ["/a/1.mov", "/b/2.mov", "/a/1.mov", ""], appVersion: "0.9.16")
        let data = try JSONEncoder().encode(session)
        #expect(RecordingRecovery.unfinished(journal: data, fileExists: { _ in true }) == ["/a/1.mov", "/b/2.mov"])
        #expect(RecordingRecovery.unfinished(journal: data, fileExists: { $0 == "/b/2.mov" }) == ["/b/2.mov"])
        #expect(RecordingRecovery.unfinished(journal: data, fileExists: { _ in false }).isEmpty)
        #expect(RecordingRecovery.unfinished(journal: nil, fileExists: { _ in true }).isEmpty)
        #expect(RecordingRecovery.unfinished(journal: Data(), fileExists: { _ in true }).isEmpty)
        #expect(RecordingRecovery.unfinished(journal: Data("{hỏng".utf8), fileExists: { _ in true }).isEmpty)
    }

    @Test("Tỉ lệ khung rớt")
    func stats() {
        #expect(RecordingStats().dropRatio == 0)
        let stats = RecordingStats(framesWritten: 9_990, framesDropped: 10)
        #expect(stats.dropRatio == 0.001 && !stats.isDroppingTooMuch)
        #expect(RecordingStats(framesWritten: 100, framesDropped: 1).isDroppingTooMuch)
        #expect(RecordingStats(framesWritten: -5, framesDropped: -1).dropRatio == 0)
    }

    @Test("Dòng Khung rớt của bảng Ghi và cộng dồn các phần")
    func dropText() {
        #expect(RecordingStats().dropText == "0% · không rớt khung nào")
        #expect(
            RecordingStats(framesWritten: 119_988, framesDropped: 12).dropText == "0,01% · 12 khung, dưới ngưỡng 0,1%")
        #expect(RecordingStats(framesWritten: 98, framesDropped: 2).dropText == "2% · 2 khung, trên ngưỡng 0,1%")
        #expect(RecordingStats(framesWritten: 10_000_000, framesDropped: 1).dropText.hasPrefix("0,01% · 1 khung"))
        let total =
            RecordingStats(framesWritten: 10, framesDropped: 1, bytesWritten: 5)
            + RecordingStats(framesWritten: 20, framesDropped: 2, bytesWritten: 7)
        #expect(total == RecordingStats(framesWritten: 30, framesDropped: 3, bytesWritten: 12))
    }

    @Test("Hành động bật tắt ghi hình: khứ hồi JSON, có trong danh mục phím, không gán phím mặc định, remote đầy đủ")
    func controlAction() throws {
        let data = try JSONEncoder().encode(ControlAction.toggleRecording)
        #expect(String(decoding: data, as: UTF8.self).contains("toggleRecording"))
        #expect(try JSONDecoder().decode(ControlAction.self, from: data) == .toggleRecording)
        let rows = KeyBindingCatalog.groups(macros: [], bindings: []).flatMap(\.rows)
        #expect(rows.contains { $0.action == .toggleRecording })
        #expect(!KeyBindingDefaults.table.contains { $0.action == .toggleRecording })
        #expect(ControlAction.toggleRecording.isRemoteSafe && !ControlAction.toggleRecording.isAdvance)
    }

    @Test("Phép kiểm trước buổi nhóm: thư mục không ghi được, không đủ 3 giờ")
    func preflight() async throws {
        let settings = RecordingSettings()
        var facts = PreflightMachineFacts()
        let content = PreflightContent(plan: ServicePlan(title: "Chúa Nhật", date: "2026-12-20"), items: [])
        #expect(try await MachineFactsCheck(facts: facts).run(content).isEmpty)
        facts.recording = .init(path: "/Volumes/Ghi", isWritable: false, freeBytes: nil, settings: settings)
        let missing = try await MachineFactsCheck(facts: facts).run(content)
        #expect(missing.map(\.kind) == [.recordingFolderUnavailable])
        #expect(missing.first?.severity == .shouldFix)
        facts.recording = .init(path: "/Volumes/Ghi", isWritable: true, freeBytes: 10_000_000_000, settings: settings)
        let low = try await MachineFactsCheck(facts: facts).run(content)
        #expect(low.map(\.kind) == [.recordingSpaceLow])
        facts.recording?.freeBytes = 200_000_000_000
        #expect(try await MachineFactsCheck(facts: facts).run(content).isEmpty)
    }
}

@Suite("Ghi hình (TG.1): máy trạng thái")
struct RecordingMachineTests {
    @Test("Đường thẳng: bắt đầu, ghi, dừng, đóng xong")
    func happyPath() {
        var machine = RecordingMachine()
        #expect(machine.handle(.userStart, now: 0) == [.openPart(1, useFallbackFolder: false)])
        #expect(machine.nextDeadline == 5)
        #expect(machine.handle(.writerStarted, now: 1) == [.writeJournal])
        #expect(machine.phase == .recording(part: 1, startedAt: 1) && machine.nextDeadline == nil)
        #expect(machine.handle(.userStop, now: 100) == [.closePart])
        #expect(machine.nextDeadline == 110)
        #expect(machine.handle(.writerFinished, now: 101) == [.clearJournal])
        #expect(machine.phase == .idle && !machine.isActive)
    }

    @Test("Ổ ngoài lỗi: đổi sang dự phòng, ghi tiếp phần 2; lỗi lần hai thì dừng hẳn")
    func fallback() {
        var machine = RecordingMachine()
        _ = machine.handle(.userStart, now: 0)
        _ = machine.handle(.writerStarted, now: 1)
        #expect(machine.handle(.writerFailed, now: 50) == [.closePart, .openPart(2, useFallbackFolder: true)])
        #expect(machine.phase == .switching(toPart: 2, since: 50) && machine.nextDeadline == 52)
        #expect(machine.handle(.writerStarted, now: 51) == [.writeJournal, .warn(.switchedToFallback)])
        #expect(machine.phase == .recording(part: 2, startedAt: 51))
        #expect(machine.handle(.writerFailed, now: 60) == [.closePart, .clearJournal, .clearWarning])
        #expect(machine.phase == .failed(.writerFailed))
        // Bấm Ghi lại khi đang lỗi: thử lại từ đầu, ở thư mục người dùng chọn.
        #expect(machine.handle(.userStart, now: 70) == [.openPart(1, useFallbackFolder: false)])
    }

    @Test("Ổ đầy: đóng phần rồi dừng; sắp đầy chỉ báo một lần, có lại chỗ thì gỡ báo")
    func diskFull() {
        var machine = RecordingMachine()
        _ = machine.handle(.userStart, now: 0)
        _ = machine.handle(.writerStarted, now: 1)
        #expect(machine.handle(.space(.low(minutesLeft: 12)), now: 2) == [.warn(.lowSpace(minutesLeft: 12))])
        #expect(machine.handle(.space(.low(minutesLeft: 12)), now: 3).isEmpty)
        #expect(machine.handle(.space(.ok), now: 4) == [.clearWarning])
        #expect(machine.handle(.space(.ok), now: 5).isEmpty)
        #expect(machine.handle(.space(.full), now: 6) == [.closePart, .clearJournal])
        #expect(machine.phase == .failed(.diskFull))
        #expect(machine.handle(.space(.full), now: 7).isEmpty)
    }

    @Test("Quá hạn mở: dừng; quá hạn đóng: về nghỉ, giữ sổ ghi dở")
    func timeouts() {
        var machine = RecordingMachine()
        _ = machine.handle(.userStart, now: 0)
        #expect(machine.handle(.tick, now: 4.9).isEmpty)
        #expect(machine.handle(.tick, now: 5) == [.closePart, .clearJournal])
        #expect(machine.phase == .failed(.startTimedOut))
        _ = machine.handle(.userStart, now: 10)
        _ = machine.handle(.writerStarted, now: 11)
        _ = machine.handle(.userStop, now: 20)
        let late = machine.handle(.tick, now: 30)
        #expect(!late.contains(.clearJournal))
        #expect(machine.phase == .idle)
        // Đổi ổ quá hạn: dừng hẳn.
        _ = machine.handle(.userStart, now: 40)
        _ = machine.handle(.writerStarted, now: 41)
        _ = machine.handle(.writerFailed, now: 42)
        _ = machine.handle(.tick, now: 44)
        #expect(machine.phase == .failed(.writerFailed))
    }

    @Test("Bấm dừng khi đang đổi ổ: đóng, không mở lại; sự kiện lạc pha bị bỏ qua")
    func stopWhileSwitching() {
        var machine = RecordingMachine()
        _ = machine.handle(.userStart, now: 0)
        _ = machine.handle(.writerStarted, now: 1)
        _ = machine.handle(.writerFailed, now: 2)
        #expect(machine.handle(.userStop, now: 2.5) == [.closePart])
        #expect(machine.handle(.writerStarted, now: 2.6).isEmpty)
        #expect(machine.handle(.writerFailed, now: 2.7).isEmpty)
        #expect(machine.handle(.writerFinished, now: 3) == [.clearJournal])
        var idle = RecordingMachine()
        for event: RecordingMachine.Event in [.userStop, .writerStarted, .writerFinished, .writerFailed, .tick] {
            #expect(idle.handle(event, now: 1).isEmpty)
        }
        #expect(idle.handle(.space(.full), now: 1).isEmpty)
        #expect(idle.handle(.noFolder, now: 1) == [.clearJournal])
        #expect(idle.phase == .failed(.noFolder))
    }

    @Test("10.000 sự kiện ngẫu nhiên: không sập, hạn chờ luôn nằm sau lúc pha bắt đầu, phần không lùi")
    func randomEvents() {
        var machine = RecordingMachine()
        var generator = SplitMix(seed: 2026)
        let events: [RecordingMachine.Event] = [
            .userStart, .userStop, .writerStarted, .writerFinished, .writerFailed, .noFolder, .space(.ok),
            .space(.low(minutesLeft: 3)), .space(.full), .tick,
        ]
        var now = 0.0
        var lastPart = 0
        for _ in 0..<10_000 {
            now += Double(generator.next() % 4000) / 1000
            let event = events[Int(generator.next() % UInt64(events.count))]
            let before = machine.phase
            _ = machine.handle(event, now: now)
            if let deadline = machine.nextDeadline, machine.phase != before {
                #expect(deadline > now - 0.0001 && deadline <= now + RecordingMachine.stopTimeoutSeconds)
            }
            if case .recording(let part, _) = machine.phase {
                #expect(part >= 1 && part <= 2)
                if part < lastPart, case .recording = before {
                    Issue.record("phần lùi trong cùng phiên")
                }
                lastPart = part
            }
        }
    }
}

/// Bộ sinh số giả ngẫu nhiên tất định cho test.
struct SplitMix {
    var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

@Suite("Ghi hình (TG.1): mốc chương")
struct RecordingChapterLogTests {
    @Test("Không mốc nào; một mốc; mục lên trước khi ghi thành mốc 00:00:00")
    func emptyAndSingle() {
        var log = RecordingChapterLog()
        #expect(log.render(part: 0).isEmpty)
        log.beginPart(at: 100)
        #expect(log.render(part: 0).isEmpty)
        log.itemChanged(title: "Thờ phượng", index: 0, at: 130)
        #expect(log.render(part: 0) == "00:00:00 Thờ phượng")
        var early = RecordingChapterLog()
        early.itemChanged(title: "Chào đón", index: 0, at: 5)
        early.beginPart(at: 50)
        early.itemChanged(title: "Thờ phượng", index: 1, at: 50 + 750)
        #expect(early.render(part: 0) == "00:00:00 Chào đón\n00:12:30 Thờ phượng")
        #expect(early.render(part: 3).isEmpty && early.render(part: -1).isEmpty)
    }

    @Test("Z17: hai mục liền nhau trùng tên vẫn là hai chương; cùng một mục báo lại không thêm dòng")
    func sameTitleNextItem() {
        var log = RecordingChapterLog()
        log.beginPart(at: 0)
        log.itemChanged(title: "Thánh ca", index: 0, at: 0)
        log.itemChanged(title: "Thánh ca", index: 1, at: 300)
        log.itemChanged(title: "Thánh ca", index: 1, at: 320)
        #expect(log.render(part: 0) == "00:00:00 Thánh ca\n00:05:00 Thánh ca")
    }

    @Test("Đổi mục liên tục: dưới 10 giây giữ mốc sau; trở về mục cũ không lặp dòng")
    func rapidChanges() {
        var log = RecordingChapterLog()
        log.beginPart(at: 0)
        log.itemChanged(title: "A", index: 0, at: 0)
        log.itemChanged(title: "B", index: 1, at: 60)
        log.itemChanged(title: "C", index: 2, at: 63)
        log.itemChanged(title: "D", index: 3, at: 65)
        log.itemChanged(title: "E", index: 4, at: 200)
        #expect(log.render(part: 0) == "00:00:00 A\n00:01:05 D\n00:03:20 E")
        log.itemChanged(title: "D", index: 3, at: 205)
        #expect(log.render(part: 0) == "00:00:00 A\n00:01:05 D")
        for step in 0..<1000 {
            log.itemChanged(title: "X\(step % 3)", index: step, at: 300 + Double(step))
        }
        #expect(log.render(part: 0).split(separator: "\n").count <= 3 + 1000 / 10 + 1)
    }

    @Test("Tên có xuống dòng, ký tự điều khiển, rỗng")
    func titles() {
        var log = RecordingChapterLog()
        log.beginPart(at: 0)
        log.itemChanged(title: "Bài giảng\nChúa Nhật\t\u{0}", index: 0, at: 0)
        log.itemChanged(title: "  \n ", index: 4, at: 30)
        #expect(log.render(part: 0) == "00:00:00 Bài giảng Chúa Nhật\n00:00:30 Mục 5")
    }

    @Test("Bản ghi dài hơn 10 giờ; giờ lùi, NaN không làm hỏng thứ tự")
    func longAndOddTimes() {
        var log = RecordingChapterLog()
        log.beginPart(at: 1000)
        log.itemChanged(title: "A", index: 0, at: 1000)
        log.itemChanged(title: "B", index: 1, at: 1000 + 10 * 3600 + 61)
        log.itemChanged(title: "C", index: 2, at: 1000 + 123 * 3600)
        log.itemChanged(title: "D", index: 3, at: .nan)
        log.itemChanged(title: "E", index: 4, at: 5)
        let lines = log.render(part: 0).split(separator: "\n")
        #expect(lines.first == "00:00:00 A")
        #expect(lines.dropFirst().first == "10:01:01 B")
        #expect(lines.last == "123:00:00 E")
    }

    @Test("Hai phần: giờ tính lại từ đầu phần, mục đang lên thành mốc đầu phần 2")
    func parts() {
        var log = RecordingChapterLog()
        log.beginPart(at: 0)
        log.itemChanged(title: "A", index: 0, at: 0)
        log.itemChanged(title: "B", index: 1, at: 600)
        log.beginPart(at: 900)
        log.itemChanged(title: "C", index: 2, at: 1500)
        #expect(log.render(part: 0) == "00:00:00 A\n00:10:00 B")
        #expect(log.render(part: 1) == "00:00:00 B\n00:10:00 C")
        #expect(log.parts.count == 2)
    }
}
