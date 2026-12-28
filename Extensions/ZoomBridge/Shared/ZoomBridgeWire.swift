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
        /// Với `join` (TZ.17): mã ZAK của tài khoản Zoom đã đăng nhập; có thì Cầu nối vào như người trong tài khoản.
        var zak: String?
        var streams: [Stream]?
        /// Với `send` (TZ.14): gửi hình của Hệ thống lên phòng như camera của Cầu nối; `audio` để dành cho TZ.13b.
        var video: Bool?
        var audio: Bool?
        /// Với `send`: bật khử vọng của Zoom cho tiếng gửi lên (Phuoc 19/12: công tắc ở Cài đặt, mặc định tắt cho hi-fi).
        /// Cầu nối cũ bỏ qua khoá này.
        var echo: Bool?
        /// Với `audio`: Hệ thống muốn nhận tiếng trộn của phòng (gửi trước `join`).
        var on: Bool?
        /// Với `roomSpotlight` (TZ.20): `set`, `add`, `remove`, `clear`; `id` là mã người dự (không có với `clear`).
        var op: String?
        var id: UInt32?

        static func configure(jwt: String, name: String) -> Command {
            Command(cmd: "configure", jwt: jwt, name: name)
        }

        static func join(meeting: String, passcode: String, zak: String? = nil) -> Command {
            Command(cmd: "join", meeting: meeting, passcode: passcode, zak: zak)
        }

        static let leave = Command(cmd: "leave")

        /// Bật, tắt gửi hình (và sau này tiếng) lên phòng. Gửi lại sau mỗi lần cầu nối mở lại.
        static func sending(video: Bool, audio: Bool = false, echo: Bool = false) -> Command {
            Command(cmd: "send", video: video, audio: audio, echo: echo)
        }

        static func audio(on: Bool) -> Command {
            Command(cmd: "audio", on: on)
        }

        /// Tiêu điểm phòng Zoom (TZ.20). Cầu nối trả một tin `roomSpotlight` (`state` `ok` hay `failed` kèm `failure`).
        /// Cầu nối cũ bỏ qua lệnh lạ: Hệ thống thôi chờ sau ``ZoomRoomSpotlight/replyTimeout``.
        static func roomSpotlight(op: String, id: UInt32?) -> Command {
            Command(cmd: "roomSpotlight", op: op, id: id)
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

    /// Một luồng trong tin `streams` (TZ.15): `key` là `p:<mã>` hoặc `s:<mã>`, `res` là cỡ đang chạy thật (0 khi
    /// không có bộ nhận), `state` là `ok` hoặc `failed`.
    struct StreamReport: Codable, Equatable, Sendable {
        var key: String
        var res: Int
        var state: String
        /// Luồng bị từ chối (hoặc nâng cỡ bị từ chối) vì hết ngân sách của Zoom (L1). `nil`: Kit cũ không báo, coi như
        /// hết ngân sách như trước.
        var budget: Bool? = nil
    }

    /// Mảng giải mã khoan dung: phần tử hỏng thì bỏ phần tử đó, không bỏ cả tin.
    struct Lossy<Element: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
        var elements: [Element]

        init(_ elements: [Element]) {
            self.elements = elements
        }

        init(from decoder: any Decoder) throws {
            var container = try decoder.unkeyedContainer()
            var result: [Element] = []
            while !container.isAtEnd {
                if let element = try? container.decode(Element.self) {
                    result.append(element)
                } else {
                    _ = try? container.decode(Skip.self)
                }
            }
            elements = result
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(elements)
        }

        /// Đọc qua một phần tử bất kỳ để đi tiếp.
        private struct Skip: Decodable {
            init(from decoder: any Decoder) throws {}
        }
    }

    struct Event: Codable, Equatable {
        /// `status`, `roster`, `spotlight`, `send`, `audio` (`state`: `receiving`, `failed`, `noMuteSpeaker`).
        /// `sendAudio` (`state`: `off`, `waiting`, `sending`, `recovering` kèm `failure` là `stalled`, `notStarted`,
        /// `roomChange`; `failed` kèm `code`; `noMuteSpeaker`). `room` (`state` `switched`, `code` là mã trạng thái
        /// đổi phòng của SDK: 14 tới 17).
        var ev: String
        /// Với `status`: `idle`, `loaded`, `joining`, `waitingRoom`, `needsPermission`, `receiving`, `permissionRevoked`,
        /// `reconnecting`, `ended`, `failed`. Với `role` (TZ.20): vai của Cầu nối, `host`, `cohost`, `attendee`. Với
        /// `roomSpotlight`: `ok` hay `failed` (kèm `failure`: `noPrivilege`, `notEnoughCameras`, `full`, `cameraOff`,
        /// `notAllowed`, `notSpotlighted`, `sdk`; `code` là mã SDK).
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
        /// Với `send` khi `sending`: khung/giây Zoom nhận ở cỡ đó (Cầu nối cũ không gửi: Hệ thống dùng 25).
        var fps: Int?
        /// Với `streams` (TZ.15): cỡ đang chạy thật của từng luồng Hệ thống xin, sau mỗi lần Cầu nối áp lệnh
        /// `subscribe`. Phần tử hỏng bị bỏ; cả mảng hỏng thì `nil`.
        var streams: Lossy<StreamReport>?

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

extension ZoomBridgeWire.Event {
    /// Khoan dung với `streams`: mảng hỏng thì bỏ trường đó, các trường khác giải mã như thường.
    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(ev: try c.decode(String.self, forKey: .ev))
        state = try c.decodeIfPresent(String.self, forKey: .state)
        failure = try c.decodeIfPresent(String.self, forKey: .failure)
        code = try c.decodeIfPresent(Int.self, forKey: .code)
        participants = try c.decodeIfPresent([ZoomBridgeWire.Participant].self, forKey: .participants)
        shares = try c.decodeIfPresent([ZoomBridgeWire.Share].self, forKey: .shares)
        ids = try c.decodeIfPresent([UInt32].self, forKey: .ids)
        width = try c.decodeIfPresent(Int.self, forKey: .width)
        height = try c.decodeIfPresent(Int.self, forKey: .height)
        fps = try? c.decodeIfPresent(Int.self, forKey: .fps)
        streams = try? c.decodeIfPresent(ZoomBridgeWire.Lossy<ZoomBridgeWire.StreamReport>.self, forKey: .streams)
    }
}
