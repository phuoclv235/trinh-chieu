import Foundation
import Testing

@testable import TrinhChieu

/// Camera ảo (TZ.2): phần thuần dùng chung với tiện ích (chọn khung tươi hay khung chờ, đọc số phần mềm đang dùng)
/// và trạng thái trên giao diện.
@Suite("Camera ảo")
struct VirtualCameraTests {
    private let second: UInt64 = 1_000_000_000

    @Test("Chưa nhận khung nào: phát khung chờ")
    func placeholderBeforeFirstFrame() {
        #expect(VirtualCameraFeed().choice(at: 5 * second) == .placeholder)
    }

    @Test("Khung mới trong 1 giây: phát khung của ứng dụng")
    func latestWhileFresh() {
        var feed = VirtualCameraFeed()
        feed.received(at: 10 * second)
        #expect(feed.choice(at: 10 * second) == .latest)
        #expect(feed.choice(at: 10 * second + 999_000_000) == .latest)
    }

    @Test("Quá 1 giây không có khung (ứng dụng tắt, treo): về khung chờ")
    func placeholderWhenStale() {
        var feed = VirtualCameraFeed()
        feed.received(at: 10 * second)
        #expect(feed.choice(at: 11 * second) == .placeholder)
        #expect(feed.choice(at: 60 * second) == .placeholder)
    }

    @Test("Đồng hồ lùi: khung chờ, không giữ khung cũ")
    func placeholderWhenClockGoesBack() {
        var feed = VirtualCameraFeed()
        feed.received(at: 10 * second)
        #expect(feed.choice(at: 9 * second) == .placeholder)
    }

    @Test("Ứng dụng mở lại: khung mới đưa về hình ngay")
    func recoversAfterRestart() {
        var feed = VirtualCameraFeed()
        feed.received(at: 10 * second)
        #expect(feed.choice(at: 30 * second) == .placeholder)
        feed.received(at: 31 * second)
        #expect(feed.choice(at: 31 * second) == .latest)
    }

    @Test(
        "Số phần mềm đang dùng: chuỗi lạ, rỗng, âm đều là 0",
        arguments: [
            ("1", 1), ("3", 3), (" 2 ", 2), ("0", 0), ("-1", 0), ("abc", 0), ("", 0),
        ])
    func clientsParsing(text: String, expected: Int) {
        #expect(VirtualCameraFeed.clients(from: text) == expected)
    }

    @Test("Không đọc được thuộc tính: 0")
    func clientsMissing() {
        #expect(VirtualCameraFeed.clients(from: nil) == 0)
    }

    @Test("Mã bốn ký tự của thuộc tính tuỳ biến khớp tên thuộc tính")
    func fourCharCode() {
        #expect(VirtualCameraIdentity.clientsSelector == 0x7463_7573)
        #expect(VirtualCameraIdentity.clientsPropertyName == "4cc_tcus_glob_0000")
    }

    @Test("Trạng thái từ lần dò thiết bị")
    func stateFromProbe() {
        #expect(VirtualCameraState.from(devicePresent: false, clients: 0, awaitingApproval: false) == .notInstalled)
        #expect(VirtualCameraState.from(devicePresent: false, clients: 0, awaitingApproval: true) == .needsApproval)
        #expect(VirtualCameraState.from(devicePresent: true, clients: 0, awaitingApproval: true) == .installed)
        #expect(VirtualCameraState.from(devicePresent: true, clients: 2, awaitingApproval: false) == .inUse(clients: 2))
        // Vừa duyệt xong mà ứng dụng chưa thấy camera: phải mở lại.
        #expect(
            VirtualCameraState.from(devicePresent: false, clients: 0, awaitingApproval: false, installedThisRun: true)
                == .needsRelaunch)
        #expect(
            VirtualCameraState.from(devicePresent: true, clients: 0, awaitingApproval: false, installedThisRun: true)
                == .installed)
    }

    @Test("Chỉ cài được khi ứng dụng nằm trong /Applications")
    func applicationsFolder() {
        #expect(VirtualCameraController.isInApplicationsFolder(URL(fileURLWithPath: "/Applications/TrinhChieu.app")))
        #expect(
            !VirtualCameraController.isInApplicationsFolder(
                URL(fileURLWithPath: "/Users/a/Library/Developer/Xcode/DerivedData/TrinhChieu.app")))
        #expect(!VirtualCameraController.isInApplicationsFolder(URL(fileURLWithPath: "/Applicationsx/TrinhChieu.app")))
    }

    @Test("Chú giải đèn Phát thêm dòng camera ảo khi có phần mềm dùng")
    @MainActor func meterTooltip() {
        #expect(BroadcastMeter.tooltip(status: .off, cameraInUse: false).isEmpty)
        let both = BroadcastMeter.tooltip(status: .live, cameraInUse: true)
        #expect(both.split(separator: "\n").count == 2)
        #expect(BroadcastMeter.tooltip(status: .off, cameraInUse: true).split(separator: "\n").count == 1)
    }

    @Test("Luồng nhận kẹt: hàng đợi đầy hơn 2 giây không nhận khung nào thì mở lại")
    func sinkStall() {
        // Chưa từng đầy: không kẹt.
        #expect(!VirtualCameraSink.isStalled(lastAccepted: 5 * second, lastFull: 0, now: 6 * second))
        // Đầy thoáng qua (tiện ích chậm một nhịp): không kẹt.
        #expect(!VirtualCameraSink.isStalled(lastAccepted: 5 * second, lastFull: 6 * second, now: 6 * second))
        // Đầy liên tục 2 giây, không nhận khung nào: kẹt.
        #expect(VirtualCameraSink.isStalled(lastAccepted: 5 * second, lastFull: 7 * second, now: 7 * second))
        // Đầy đã lâu (không còn gửi khung, ví dụ không ai dùng camera): không mở lại liên tục.
        #expect(!VirtualCameraSink.isStalled(lastAccepted: 5 * second, lastFull: 7 * second, now: 20 * second))
    }

    @Test("Tên camera đúng như phần mềm họp sẽ thấy")
    func deviceName() {
        #expect(VirtualCameraIdentity.deviceName == "Hệ thống: Camera ảo")
        #expect(
            VirtualCameraIdentity.extensionBundleID(hostBundleID: "app.trinhchieu.TrinhChieu")
                == "app.trinhchieu.TrinhChieu.Camera")
        #expect(
            VirtualCameraIdentity.extensionBundleID(hostBundleID: "app.trinhchieu.TrinhChieu.thu")
                == "app.trinhchieu.TrinhChieu.thu.Camera")
    }
}
