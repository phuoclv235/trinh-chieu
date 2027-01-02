import CoreModel
import Foundation

/// Phòng Zoom mẫu để chụp lớp nổi Phòng Zoom (chỉ bản Debug; coordinator dặn 2027-01-02). `TC_DIAG_FAKE_ZOOM_ROOMS=N`
/// (1 đến 12): app coi như đã có Client ID, danh sách phòng là N phòng mẫu chỉ trong bộ nhớ; không đọc ghi khoá
/// `zoom.rooms` hay Keychain (lưu, xoá phòng chỉ đổi bộ nhớ). Bản phát hành không có.
enum ZoomRoomsSample {
    #if DEBUG
        static let count: Int = {
            guard let raw = ProcessInfo.processInfo.environment["TC_DIAG_FAKE_ZOOM_ROOMS"], let value = Int(raw)
            else { return 0 }
            return min(max(value, 0), 12)
        }()
    #else
        static let count = 0
    #endif

    static var enabled: Bool { count > 0 }

    /// Tên mẫu (giữ tiếng Việt: chỉ có ở bản Debug), số phòng giả 11 chữ số.
    static var book: ZoomRoomBook {
        let names = ["Buổi nhóm Chúa Nhật", "Nhóm cầu nguyện", "Lớp Kinh Thánh", "Ban nhạc tập dượt"]
        let rooms = (0..<count).compactMap { index -> ZoomRoom? in
            let name = index < names.count ? names[index] : "Phòng mẫu \(index + 1)"
            return ZoomRoom(
                name: name, meetingNumber: String(format: "9000000%04d", index + 1), hasPasscode: false,
                lastJoined: index == 0 ? Date() : nil)
        }
        return ZoomRoomBook(rooms: rooms)
    }
}
