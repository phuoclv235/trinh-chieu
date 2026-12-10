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
        var streams: [Stream]?
        /// Với `send` (TZ.14): gửi hình của Hệ thống lên phòng như camera của Cầu nối; `audio` để dành cho TZ.13b.
        var video: Bool?
        var audio: Bool?
        /// Với `audio`: Hệ thống muốn nhận tiếng trộn của phòng (gửi trước `join`).
        var on: Bool?

        static func configure(jwt: String, name: String) -> Command {
            Command(cmd: "configure", jwt: jwt, name: name)
        }

        static func join(meeting: String, passcode: String) -> Command {
            Command(cmd: "join", meeting: meeting, passcode: passcode)
        }

        static let leave = Command(cmd: "leave")

        /// Bật, tắt gửi hình (và sau này tiếng) lên phòng. Gửi lại sau mỗi lần cầu nối mở lại.
        static func sending(video: Bool, audio: Bool = false) -> Command {
            Command(cmd: "send", video: video, audio: audio)
        }

        static func audio(on: Bool) -> Command {
            Command(cmd: "audio", on: on)
        }

        static func subscribe(_ streams: [Stream]) -> Command {
            Command(cmd: "subscribe", streams: streams)
        }

        func encoded() -> Data {
            (try? JSONEncoder().encode(self)) ?? Data()
        }
    }

    /// Một luồng muốn nhận: `kind` là `participant` hoặc `share`, `res` là 90, 180, 360, 720.
    struct Stream: Codable, Equatable {
        var kind: String
        var id: UInt32
        var res: Int
    }

    // MARK: Sự kiện

    struct Participant: Codable, Equatable {
        var id: UInt32
        var name: String?
        var video: Bool?
        var talking: Bool?
        var host: Bool?
        var me: Bool?

        private enum CodingKeys: String, CodingKey { case id, name, video, talking, host, me }

        init(id: UInt32, name: String?, video: Bool?, talking: Bool?, host: Bool?, me: Bool?) {
            self.id = id
            self.name = name
            self.video = video
            self.talking = talking
            self.host = host
            self.me = me
        }

        /// Khoan dung: cờ gửi dạng số 0/1 (NSNumber của Objective-C) cũng nhận; trường hỏng thì bỏ trường đó.
        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(UInt32.self, forKey: .id)
            name = try? c.decodeIfPresent(String.self, forKey: .name)
            video = Self.flag(c, .video)
            talking = Self.flag(c, .talking)
            host = Self.flag(c, .host)
            me = Self.flag(c, .me)
        }

        private static func flag(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Bool? {
            if let value = try? c.decodeIfPresent(Bool.self, forKey: key) { return value }
            if let number = try? c.decodeIfPresent(Int.self, forKey: key) { return number != 0 }
            return nil
        }
    }

    struct Share: Codable, Equatable {
        var id: UInt32
        var owner: UInt32
    }

    struct Event: Codable, Equatable {
        /// `status`, `roster`, `spotlight`, `send`, `audio` (`state`: `receiving`, `failed`, `noMuteSpeaker`).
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
        /// Với `send`: `state` là `off`, `waiting` (đã gắn nguồn, chờ Zoom cho gửi), `sending`, `failed`; cỡ Zoom nhận.
        var width: Int?
        var height: Int?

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
