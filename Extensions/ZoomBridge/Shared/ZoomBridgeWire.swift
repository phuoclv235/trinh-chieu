import Foundation

/// Lệnh và sự kiện JSON giữa Hệ thống và bộ máy Cầu nối (`ZoomBridgeKit`, Objective-C đọc cùng định dạng). Một đối
/// tượng mỗi tin, khoá `cmd` (lệnh) hoặc `ev` (sự kiện). Không bao giờ ghi khoá, mã JWT hay mật khẩu ra nhật ký.
enum ZoomBridgeWire {
    // MARK: Lệnh

    struct Command: Codable, Equatable {
        var cmd: String
        var jwt: String?
        var name: String?
        var meeting: String?
        var passcode: String?

        static func configure(jwt: String, name: String) -> Command {
            Command(cmd: "configure", jwt: jwt, name: name)
        }

        static func join(meeting: String, passcode: String) -> Command {
            Command(cmd: "join", meeting: meeting, passcode: passcode)
        }

        static let leave = Command(cmd: "leave")

        func encoded() -> Data {
            (try? JSONEncoder().encode(self)) ?? Data()
        }
    }

    // MARK: Sự kiện

    struct Participant: Codable, Equatable {
        var id: UInt32
        var name: String?
        var video: Bool?
        var talking: Bool?
        var host: Bool?
        var me: Bool?
    }

    struct Share: Codable, Equatable {
        var id: UInt32
        var owner: UInt32
    }

    struct Event: Codable, Equatable {
        /// `status`, `roster`, `spotlight`.
        var ev: String
        /// Với `status`: `idle`, `loaded`, `joining`, `waitingRoom`, `needsPermission`, `receiving`, `permissionRevoked`,
        /// `reconnecting`, `ended`, `failed`.
        var state: String?
        /// Với `state == failed`: `kitMissing`, `kitInvalid`, `invalidCredentials`, `meetingNotFound`,
        /// `wrongPasscode`, `sdkOutdated`, `sdk`.
        var failure: String?
        var code: Int?
        var participants: [Participant]?
        var shares: [Share]?
        var ids: [UInt32]?

        static func status(_ state: String, failure: String? = nil, code: Int? = nil) -> Event {
            Event(ev: "status", state: state, failure: failure, code: code)
        }

        func encoded() -> Data {
            (try? JSONEncoder().encode(self)) ?? Data()
        }

        /// Tin hỏng hoặc thiếu `ev` thì `nil`.
        static func decode(_ data: Data) -> Event? {
            try? JSONDecoder().decode(Event.self, from: data)
        }
    }
}
