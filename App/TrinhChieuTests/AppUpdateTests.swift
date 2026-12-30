import Foundation
import Testing

@testable import TrinhChieu

@Suite("Tự cập nhật (TU.1)")
struct AppUpdateTests {
    @Test("Không có gì đang phát thì được cập nhật")
    func idleAllows() {
        #expect(UpdateGate.verdict(.idle) == .allowed)
    }

    @Test("Đang chiếu, đang dịch hay camera ảo đang dùng thì chặn, kèm đủ lý do")
    func liveBlocks() {
        #expect(!UpdateGate.verdict(.init(showingOnProgram: true)).isAllowed)
        #expect(!UpdateGate.verdict(.init(interpreting: true)).isAllowed)
        #expect(!UpdateGate.verdict(.init(virtualCameraInUse: true)).isAllowed)
        #expect(!UpdateGate.verdict(.init(recording: true)).isAllowed)
        let all = UpdateGate.verdict(.init(showingOnProgram: true, interpreting: true, virtualCameraInUse: true))
        guard case .blocked(let reasons) = all else {
            Issue.record("Phải chặn")
            return
        }
        #expect(reasons.count == 3)
    }

    @Test("Bản mới đã hoãn chỉ cài khi đã yên liên tục 10 phút (dò lỗi R1)")
    func relaunchNeedsQuietPeriod() {
        let start = ContinuousClock.now
        #expect(!UpdateGate.mayRelaunch(quietSince: nil, now: start))
        #expect(!UpdateGate.mayRelaunch(quietSince: start, now: start + .seconds(30)))
        #expect(!UpdateGate.mayRelaunch(quietSince: start, now: start + .seconds(599)))
        #expect(UpdateGate.mayRelaunch(quietSince: start, now: start + .seconds(600)))
    }

    @Test("Kiểm khi mở app: yên thì kiểm ngay, mở lúc đang chiếu thì chờ yên 10 phút chứ không bỏ lượt")
    func launchCheckWaitsForQuiet() {
        let start = ContinuousClock.now
        #expect(UpdateGate.mayRunLaunchCheck(firstLook: true, quietSince: start, now: start))
        #expect(!UpdateGate.mayRunLaunchCheck(firstLook: true, quietSince: nil, now: start))
        #expect(!UpdateGate.mayRunLaunchCheck(firstLook: false, quietSince: start, now: start + .seconds(30)))
        #expect(UpdateGate.mayRunLaunchCheck(firstLook: false, quietSince: start, now: start + .seconds(600)))
    }

    @Test("Mở app bình thường thì LIVE tắt để kiểm được bản mới; chỉ lần trước sập mới chiếu tiếp (Phuoc 30/12)")
    func liveOffOnNormalLaunch() {
        #expect(!MainOutputLaunch.startsLive(previousCleanExit: true))
        #expect(!MainOutputLaunch.startsLive(previousCleanExit: nil))
        #expect(MainOutputLaunch.startsLive(previousCleanExit: false))
    }

    @Test("Hộp có bản mới của lượt kiểm khi mở app hiện ngay, không chờ rời app rồi quay lại (Phuoc 30/12)")
    func launchUpdateShownImmediately() {
        // Sparkle quá 3 giây "vừa mở app" nên định hoãn: Hệ thống tự đưa hộp lên.
        #expect(UpdateGate.showsLaunchUpdateItself(immediateFocus: false, fromLaunchCheck: true, appActive: true))
        // Sparkle tự hiện ngay được thì để Sparkle làm.
        #expect(!UpdateGate.showsLaunchUpdateItself(immediateFocus: true, fromLaunchCheck: true, appActive: true))
        // Lượt 6 giờ giữ cách hoãn của Sparkle (không bật hộp giữa lúc đang dùng app).
        #expect(!UpdateGate.showsLaunchUpdateItself(immediateFocus: false, fromLaunchCheck: false, appActive: true))
        // App đang ở sau: Sparkle hiện hộp lúc bạn quay lại app.
        #expect(!UpdateGate.showsLaunchUpdateItself(immediateFocus: false, fromLaunchCheck: true, appActive: false))
    }

    @Test("Chỉ bản phát hành có khoá và địa chỉ https mới bật bộ cập nhật")
    func availability() {
        let feed = "https://github.com/phuoclv235/trinh-chieu/releases/latest/download/appcast.xml"
        #expect(UpdateGate.availability(channel: "release", publicKey: "abc=", feedURL: feed) == .enabled)
        #expect(UpdateGate.availability(channel: "local", publicKey: "abc=", feedURL: feed) != .enabled)
        #expect(UpdateGate.availability(channel: nil, publicKey: "abc=", feedURL: feed) != .enabled)
        #expect(UpdateGate.availability(channel: "release", publicKey: "", feedURL: feed) != .enabled)
        #expect(UpdateGate.availability(channel: "release", publicKey: nil, feedURL: feed) != .enabled)
        #expect(UpdateGate.availability(channel: "release", publicKey: "abc=", feedURL: "http://x/a.xml") != .enabled)
    }

    @Test("Bản dựng để test là bản tại máy: bộ cập nhật tắt")
    func testBuildIsLocal() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "TCUpdateChannel") as? String != "release")
    }

    /// Dựng một gói .app giả có Info.plist.
    private func fakeApp(in folder: URL, version: String, build: String) throws -> URL {
        let app = folder.appendingPathComponent("Nguon-\(build)/TrinhChieu.app", isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "app.trinhchieu.TrinhChieu", "CFBundleShortVersionString": version,
            "CFBundleVersion": build, "CFBundlePackageType": "APPL",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }

    @Test("Lưu bản trước rồi đọc lại; lưu lần hai thay bản cũ")
    func saveAndReadPrevious() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tu1-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("Bản trước", isDirectory: true)
        #expect(PreviousVersion.saved(in: folder) == nil)

        try PreviousVersion.save(from: try fakeApp(in: root, version: "0.9.0", build: "400"), in: folder)
        #expect(PreviousVersion.saved(in: folder)?.version == "0.9.0")
        #expect(PreviousVersion.saved(in: folder)?.build == "400")

        try PreviousVersion.save(from: try fakeApp(in: root, version: "0.9.1", build: "412"), in: folder)
        #expect(PreviousVersion.saved(in: folder)?.build == "412")
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(leftovers == [PreviousVersion.appName])
    }

    @Test("Lệnh quay về: thay bản đang cài bằng bản trước, giữ bản đang cài nếu chép lỗi")
    func restoreScriptSwapsBundles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tu1-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let previous = try fakeApp(in: root, version: "0.9.0", build: "400")
        let installed = try fakeApp(in: root, version: "0.9.1", build: "412")
        // Bỏ bước mở lại ứng dụng trong test.
        let script = PreviousVersion.restoreScript.replacingOccurrences(of: "open \"$dst\"", with: "true")

        let mark = root.appendingPathComponent("quay-ve-that-bai")
        func run(source: String, mark: String?) throws -> Int32 {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            // Mã tiến trình 999999 không tồn tại: không phải chờ.
            process.arguments =
                ["-c", script, "tc-quay-ve", "999999", source, installed.path] + (mark.map { [$0] } ?? [])
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        }

        func installedBuild() throws -> String? {
            let data = try Data(contentsOf: installed.appendingPathComponent("Contents/Info.plist"))
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            return plist?["CFBundleVersion"] as? String
        }

        let missing = root.appendingPathComponent("khong-co.app").path
        // Chép lỗi: giữ bản đang cài, ghi dấu thất bại để lần mở sau báo (R20).
        #expect(try run(source: missing, mark: mark.path) == 0)
        #expect(try installedBuild() == "412")
        #expect(FileManager.default.fileExists(atPath: mark.path))
        try FileManager.default.removeItem(at: mark)
        // Không có tham số đánh dấu, hay chỗ ghi dấu không ghi được: vẫn giữ bản đang cài, không hỏng lệnh.
        #expect(try run(source: missing, mark: nil) == 0)
        #expect(try run(source: missing, mark: root.appendingPathComponent("khong-co/dau").path) == 0)
        #expect(try installedBuild() == "412")

        // Chép đạt: thay bản, không ghi dấu.
        #expect(try run(source: previous.path, mark: mark.path) == 0)
        #expect(try installedBuild() == "400")
        #expect(!FileManager.default.fileExists(atPath: mark.path))
        let siblings = try FileManager.default.contentsOfDirectory(atPath: installed.deletingLastPathComponent().path)
        #expect(siblings == ["TrinhChieu.app"])
    }
}
