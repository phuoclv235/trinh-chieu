import CoreModel
import Foundation
import SettingsTransfer
import Testing

@testable import TrinhChieu

/// Xuất, nhập cấu hình không mang mật mã phòng Zoom (dò lỗi 25/12, E7; Phuoc chọn 26/12).
@Suite("Cài đặt > Xuất, nhập cấu hình: mật mã phòng Zoom")
@MainActor
struct SettingsExportTests {
    private let passcode = "ma-gia-khong-that-7319"

    private func makeRoom() throws -> ZoomRoom {
        try #require(ZoomRoom(name: "Phòng thử", meetingNumber: "1234567890"))
    }

    @Test("Tên khoá xuất ra bỏ mật mã phòng và mã làm mới đăng nhập, giữ khoá API")
    func exportedNamesSkipPasscodes() throws {
        let room = try makeRoom()
        let names = SettingsTransferController.exportedKeyNames(
            stored: ["anthropic", room.passcodeKey, ZoomAccount.refreshKey])
        #expect(names.contains("anthropic"))
        #expect(!names.contains(room.passcodeKey))
        #expect(!names.contains(ZoomAccount.refreshKey))
        #expect(!names.contains { $0.hasPrefix(ZoomRoom.passcodeKeyPrefix) })
    }

    @Test("Xuất trọn vòng: mở gói đã mã hoá không thấy mật mã phòng ở chỗ nào")
    func sealedBundleHasNoPasscode() throws {
        let room = try makeRoom()
        let keychain = ["anthropic": "khoa-gia", room.passcodeKey: passcode]
        let entries = SettingsTransferController.exportedKeyNames(stored: Array(keychain.keys)).compactMap { name in
            keychain[name].map { SettingsTransferController.secretEntry(name: name, value: $0) }
        }
        let bundle = SettingsBundle(createdAt: Date(), sourceDevice: "thu", appVersion: "0", entries: entries)
        let data = try SettingsArchive.seal(bundle, password: "mat-khau-thu", crypto: SystemSettingsCrypto())
        let opened = try SettingsArchive.open(data, password: "mat-khau-thu", crypto: SystemSettingsCrypto())
        let json = String(decoding: try JSONEncoder().encode(opened), as: UTF8.self)
        #expect(!json.contains(passcode))
        #expect(!opened.entries.contains { SettingsTransferController.isRoomPasscodeEntry($0.id) })
        #expect(opened.entries.contains { $0.id.hasSuffix("anthropic") })
    }

    @Test("Nhập tệp cũ có mật mã phòng: bỏ mục mật mã, đếm số mục bỏ, giữ phần còn lại")
    func importDropsOldPasscodes() throws {
        let room = try makeRoom()
        let bundle = SettingsBundle(
            createdAt: Date(), sourceDevice: "thu", appVersion: "0",
            entries: [
                SettingsTransferController.secretEntry(name: room.passcodeKey, value: passcode),
                SettingsTransferController.secretEntry(name: "anthropic", value: "khoa-gia"),
            ])
        let (kept, dropped) = SettingsTransferController.droppingRoomPasscodes(bundle)
        #expect(dropped == 1)
        #expect(kept.entries.count == 1)
        #expect(!kept.entries.contains { SettingsTransferController.isRoomPasscodeEntry($0.id) })
    }
}
