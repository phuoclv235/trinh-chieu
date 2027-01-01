import CoreModel
import Foundation
import Testing

@testable import LibraryStore

/// TS.4: Bản sao lưu chương trình (chính sách thuần và xuất an toàn).
@Suite("Bản sao lưu chương trình")
@MainActor
struct BundleBackupTests {
    static let vietnam: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 7 * 3_600) ?? .current
        return calendar
    }()

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, calendar: Calendar = vietnam) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))
            ?? Date(timeIntervalSince1970: 0)
    }

    static func plan(_ date: String, start: String? = nil, title: String = "Buổi nhóm sáng", id: UUID = UUID())
        -> ServicePlan
    {
        ServicePlan(id: id, title: title, date: date, plannedStart: start)
    }

    static func policy(calendar: Calendar = vietnam, keep: Int = 4) -> BundleBackupPolicy {
        BundleBackupPolicy(settings: BundleBackupSettings(enabled: true, keep: keep), calendar: calendar)
    }

    static func record(_ plan: ServicePlan, at date: Date, fingerprint: String = "f") -> BundleBackupRecord {
        BundleBackupRecord(planID: plan.id, planFingerprint: fingerprint, fileName: "x", finishedAt: date, byteCount: 1)
    }

    @Test("Chọn chương trình: gần nhất từ hôm nay, trùng ngày thì giờ sớm hơn")
    func targetPlan() {
        let sunday = Self.plan("2026-12-20", start: "09:00")
        let sundayEvening = Self.plan("2026-12-20", start: "18:00")
        let wednesday = Self.plan("2026-12-23")
        let past = Self.plan("2026-12-13")
        let policy = Self.policy()
        let plans = [wednesday, sundayEvening, sunday, past]
        #expect(policy.targetPlan(in: plans, today: Self.at(18, 10))?.id == sunday.id)
        #expect(policy.targetPlan(in: plans, today: Self.at(20, 23))?.id == sunday.id)
        #expect(policy.targetPlan(in: [past], today: Self.at(18, 10)) == nil)
        // Bảng Kiểm tra chỉ báo cho chương trình mà "Sao lưu ngay" sẽ sao lưu (Phuoc 31/12).
        #expect(policy.isBackupTarget(sunday, in: plans, today: Self.at(18, 10)))
        #expect(!policy.isBackupTarget(past, in: plans, today: Self.at(18, 10)))
    }

    @Test("Một tuần mô phỏng mỗi 5 phút: đúng một lần chạy theo lịch lúc 20:00 thứ Bảy")
    func weekSimulation() {
        let plan = Self.plan("2026-12-20")
        let policy = Self.policy()
        var last: BundleBackupRecord? = Self.record(plan, at: Self.at(13, 8))
        var runs: [(Date, BundleBackupDecision.Reason)] = []
        var now = Self.at(14, 0)
        while now < Self.at(20, 23, 55) {
            let decision = policy.decide(
                now: now, plans: [plan], fingerprint: { _ in "f" }, last: last, isLive: false,
                lastUserActivity: Self.at(1, 0))
            if case .run(_, _, let reason) = decision {
                runs.append((now, reason))
                last = Self.record(plan, at: now)
            }
            now = now.addingTimeInterval(300)
        }
        #expect(runs.count == 1)
        #expect(runs.first?.0 == Self.at(19, 20))
        #expect(runs.first?.1 == .scheduled)
    }

    @Test("Máy tắt tối thứ Bảy, mở 07:30 Chúa Nhật: chạy bù")
    func missedSchedule() {
        let plan = Self.plan("2026-12-20")
        let decision = Self.policy().decide(
            now: Self.at(20, 7, 30), plans: [plan], fingerprint: { _ in "f" },
            last: Self.record(plan, at: Self.at(18, 9)),
            isLive: false, lastUserActivity: Self.at(1, 0))
        #expect(decision == .run(planID: plan.id, fileName: Self.policy().fileName(for: plan), reason: .missedSchedule))
    }

    @Test("Sửa chương trình sau lịch: chờ rảnh 10 phút rồi xuất lại; đang gõ thì chưa")
    func planChanged() {
        let plan = Self.plan("2026-12-20")
        let policy = Self.policy()
        let last = Self.record(plan, at: Self.at(19, 20), fingerprint: "a")
        func decide(_ now: Date, activity: Date) -> BundleBackupDecision {
            policy.decide(
                now: now, plans: [plan], fingerprint: { _ in "b" }, last: last, isLive: false,
                lastUserActivity: activity)
        }
        #expect(decide(Self.at(19, 21), activity: Self.at(19, 21)) == .waitIdle(until: Self.at(19, 21, 10)))
        #expect(decide(Self.at(19, 21, 9), activity: Self.at(19, 21, 9)) == .waitIdle(until: Self.at(19, 21, 19)))
        #expect(
            decide(Self.at(19, 21, 10), activity: Self.at(19, 21))
                == .run(planID: plan.id, fileName: policy.fileName(for: plan), reason: .planChanged))
        let same = policy.decide(
            now: Self.at(19, 22), plans: [plan], fingerprint: { _ in "a" }, last: last, isLive: false,
            lastUserActivity: Self.at(19, 22))
        #expect(same == .notDue(next: Self.at(26, 20)))
    }

    @Test("Đang nhóm thì không xuất; tắt thì không xuất")
    func busyAndDisabled() {
        let plan = Self.plan("2026-12-20")
        let decision = Self.policy().decide(
            now: Self.at(19, 20), plans: [plan], fingerprint: { _ in "f" }, last: nil, isLive: true,
            lastUserActivity: Self.at(1, 0))
        #expect(decision == .busy)
        let off = BundleBackupPolicy(settings: BundleBackupSettings(), calendar: Self.vietnam)
        #expect(
            off.decide(
                now: Self.at(19, 20), plans: [plan], fingerprint: { _ in "f" }, last: nil, isLive: false,
                lastUserActivity: Self.at(1, 0)) == .notDue(next: nil))
        #expect(
            Self.policy().decide(
                now: Self.at(19, 20), plans: [], fingerprint: { _ in "f" }, last: nil, isLive: false,
                lastUserActivity: Self.at(1, 0)) == .noPlan)
    }

    @Test("Đồng hồ lùi một giờ, múi giờ có đổi giờ mùa hè: không chạy hai lần cho cùng mốc")
    func clockGoesBack() throws {
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let policy = Self.policy(calendar: newYork)
        let plan = Self.plan("2026-12-20")
        let slot = Self.at(19, 20, calendar: newYork)
        let last = Self.record(plan, at: slot.addingTimeInterval(60))
        for offset in [-3_600.0, -1_800, 0, 300, 3_600] {
            let decision = policy.decide(
                now: slot.addingTimeInterval(offset), plans: [plan], fingerprint: { _ in "f" }, last: last,
                isLive: false, lastUserActivity: Self.at(1, 0))
            if case .run = decision {
                Issue.record("Chạy lại lúc lệch \(offset) giây")
            }
        }
    }

    @Test("Tên tệp: bỏ ký tự cấm, giữ dấu, cắt 120 byte, tên rỗng có tên thay")
    func fileNames() {
        let policy = Self.policy()
        #expect(
            policy.fileName(for: Self.plan("2026-12-20", title: "Buổi nhóm  sáng / Chúa Nhật"))
                == "2026-12-20 Buổi nhóm sáng Chúa Nhật (sao lưu).tcbundle")
        let decomposed = "Thánh ca".decomposedStringWithCanonicalMapping
        #expect(
            policy.fileName(for: Self.plan("2026-12-20", title: decomposed))
                == "2026-12-20 Thánh ca (sao lưu).tcbundle".precomposedStringWithCanonicalMapping)
        let long = policy.fileName(for: Self.plan("2026-12-20", title: String(repeating: "Đ", count: 300)))
        #expect(long.utf8.count <= BundleBackupPolicy.maxFileNameBytes)
        #expect(long.hasSuffix(BundleBackupPolicy.label))
        #expect(
            policy.fileName(for: Self.plan("2026-12-20", title: "/:*")) == "2026-12-20 Chuong-trinh (sao lưu).tcbundle")
    }

    @Test("Dọn bản cũ: giữ đủ số bản, không đụng tệp lạ, không xoá tệp vừa ghi")
    func prune() {
        let policy = Self.policy(keep: 2)
        let label = BundleBackupPolicy.label
        let files = [
            "2026-12-06 A\(label)", "2026-12-13 A\(label)", "2026-12-20 A\(label)", "2026-11-29 A\(label)",
            "ghi-chu.txt", "2026-12-01 khac.tcbundle", "20261201 A\(label)", "2026-13-xx A\(label)",
        ]
        #expect(
            Set(policy.filesToPrune(existing: files, justWritten: "2026-12-20 A\(label)")) == [
                "2026-12-06 A\(label)", "2026-11-29 A\(label)",
            ])
        let oldWrite = policy.filesToPrune(existing: files, justWritten: "2026-11-29 A\(label)")
        #expect(!oldWrite.contains("2026-11-29 A\(label)"))
        #expect(BundleBackupPolicy.hasRoom(estimatedBytes: 100, freeBytes: 300 * 1_024 * 1_024))
        #expect(!BundleBackupPolicy.hasRoom(estimatedBytes: 1_000 * 1_024 * 1_024, freeBytes: 1_200 * 1_024 * 1_024))
    }

    @Test("Cài đặt giải mã khoan dung")
    func lenientSettings() throws {
        let empty = try JSONDecoder().decode(BundleBackupSettings.self, from: Data("{}".utf8))
        #expect(empty == BundleBackupSettings())
        let odd = try JSONDecoder().decode(
            BundleBackupSettings.self,
            from: Data(#"{"enabled":true,"keep":0,"time":"25:99","weekday":9,"idleMinutes":"x"}"#.utf8))
        #expect(odd.enabled && odd.keep == 1 && odd.time == "20:00" && odd.weekday == 7 && odd.idleMinutes == 10)
    }

    @Test("Xuất an toàn: đọc lại được, media mất thì ghi vào bản ghi; thư mục hỏng thì không để tệp dở")
    func exportBackup() async throws {
        let dir = try TemporaryDirectory()
        let clock = FakeClock()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(), configuration: testConfiguration(clock: clock)
        )
        let files = try dir.child("tep")
        func media(_ name: String, seed: Int) async throws -> MediaAssetInfo {
            let url = files.appendingPathComponent(name)
            try Data((0..<256).map { UInt8(($0 &* seed) % 256) }).write(to: url)
            return try await store.importMedia(from: url)
        }
        let kept = try await media("nen.png", seed: 3)
        let lost = try await media("mat.png", seed: 5)
        var song = makeSong(1, title: "Bài thử")
        song.groups[0].slides[0] = Slide(background: .media(kept.id))
        store.save(song)
        let plan = ServicePlan(
            title: "Chúa Nhật", date: "2026-12-20",
            items: [
                .presentation(PlanPresentationItem(presentationID: song.id)), .media(PlanMediaItem(mediaID: lost.id)),
            ])
        store.save(plan)
        try FileManager.default.removeItem(at: store.root.appendingPathComponent("media/\(lost.id.rawValue).png"))

        let out = try dir.child("sao-luu")
        let name = Self.policy().fileName(for: plan)
        let record = try await store.exportBackup(planID: plan.id, to: out, fileName: name)
        #expect(record.missingMedia == [lost.id])
        #expect(record.planFingerprint == store.backupFingerprint(of: plan))
        #expect(record.byteCount > 0)
        let inspection = try await store.inspectBundle(at: out.appendingPathComponent(name))
        #expect(inspection.plans.map(\.id) == [plan.id])
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path) == [name])
        // Xuất lại đè bản cũ cùng tên.
        _ = try await store.exportBackup(planID: plan.id, to: out, fileName: name)
        #expect(try FileManager.default.contentsOfDirectory(atPath: out.path) == [name])

        let notFolder = out.appendingPathComponent("la-tep")
        try Data("x".utf8).write(to: notFolder)
        await #expect(throws: (any Error).self) {
            _ = try await store.exportBackup(planID: plan.id, to: notFolder, fileName: name)
        }
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: out.path)) == [name, "la-tep"])
        #expect(store.estimatedBundleBytes(planID: plan.id) > 1_024 * 1_024)
        await store.close()
    }

    @Test("Dấu vân tay đổi khi sửa bài trong chương trình, không đổi khi sửa bài khác")
    func fingerprint() async throws {
        let dir = try TemporaryDirectory()
        let store = try await LibraryStore.open(
            at: try dir.child("thu-vien"), fileWatcher: NoFileWatching(),
            configuration: testConfiguration(clock: FakeClock()))
        var inPlan = makeSong(1, title: "Trong chương trình")
        var other = makeSong(2, title: "Bài khác")
        store.save(inPlan)
        store.save(other)
        let plan = ServicePlan(
            title: "Chúa Nhật", date: "2026-12-20",
            items: [.presentation(PlanPresentationItem(presentationID: inPlan.id))])
        store.save(plan)
        let first = store.backupFingerprint(of: plan)
        other.title = "Bài khác đã sửa"
        store.save(other)
        #expect(store.backupFingerprint(of: plan) == first)
        inPlan.title = "Trong chương trình đã sửa"
        store.save(inPlan)
        let edited = store.backupFingerprint(of: plan)
        #expect(edited != first)
        // Dò lỗi T33: ghi nhịp trang cho bài trong chương trình cũng đổi dấu vân tay.
        let slide = try #require(inPlan.groups.first?.slides.first)
        store.save(
            PageTimingTrack(
                presentationID: inPlan.id, mediaID: MediaID(String(repeating: "a", count: 64)), mediaDuration: 30,
                cues: [.init(at: 0, slideID: slide.id)], recordedAt: Date(timeIntervalSince1970: 1_790_000_000),
                name: "Bản thu"))
        #expect(store.backupFingerprint(of: plan) != edited)
        await store.close()
    }

    @Test("Quá 24 giờ sau lịch chưa có bản: báo; có bản sau mốc, chưa đủ 24 giờ, hay đang tắt: không")
    func overdueSlot() {
        let policy = Self.policy()
        let slot = Self.at(19, 20)
        #expect(policy.overdueSlot(lastFinished: nil, now: Self.at(20, 21)) == slot)
        #expect(policy.overdueSlot(lastFinished: Self.at(12, 20, 5), now: Self.at(20, 21)) == slot)
        #expect(policy.overdueSlot(lastFinished: Self.at(19, 20, 5), now: Self.at(20, 21)) == nil)
        #expect(policy.overdueSlot(lastFinished: nil, now: Self.at(20, 19)) == nil)
        // Đồng hồ lùi: bản ghi ở tương lai coi như đã có bản.
        #expect(policy.overdueSlot(lastFinished: Self.at(30, 9), now: Self.at(20, 21)) == nil)
        let off = BundleBackupPolicy(settings: BundleBackupSettings(), calendar: Self.vietnam)
        #expect(off.overdueSlot(lastFinished: nil, now: Self.at(20, 21)) == nil)
    }
}
