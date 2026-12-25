import CoreModel
import Foundation

/// Đồng hồ đơn điệu của máy con (giây từ lúc máy khởi động, không nhảy khi máy chỉnh giờ). Máy con không cần `Date`
/// của chính nó: mọi mốc giờ máy chủ đi qua `ClockEstimator`.
public struct NodeClientTime: Sendable, Hashable, Comparable {
    public var uptime: TimeInterval

    public init(uptime: TimeInterval) {
        self.uptime = uptime
    }

    public static func < (lhs: NodeClientTime, rhs: NodeClientTime) -> Bool {
        lhs.uptime < rhs.uptime
    }
}

/// Một máy chủ tìm thấy (Bonjour `_trinhchieu-node._tcp` hoặc địa chỉ nhập tay).
public struct NodeMasterEndpoint: Sendable, Hashable {
    /// `masterID` quảng bá kèm dịch vụ; `nil` khi nhập địa chỉ tay.
    public var masterID: UUID?
    /// Tên máy chủ quảng bá (hiện cạnh mã ghép); `nil` khi không biết.
    public var name: String?
    public var host: String
    public var port: Int
    /// Nhiệm kỳ quảng bá trong TXT Bonjour (TM.11, ``NodeBonjour/parse(_:)``); `nil` khi không biết (địa chỉ nhập tay):
    /// đợi `hello`.
    public var term: Int?
    /// Địa chỉ từ đâu (TM.19 mục 4.2): tìm qua Bonjour thì `addr` của câu chứng minh phải bằng địa chỉ đã gọi; người
    /// trực gõ tay thì không so (đường VPN có thể đổi địa chỉ giữa đường).
    public var source: Source

    public enum Source: String, Sendable, Hashable {
        case bonjour
        case manual
    }

    public init(
        masterID: UUID?, name: String? = nil, host: String, port: Int, term: Int? = nil, source: Source = .bonjour
    ) {
        self.masterID = masterID
        self.name = name
        self.host = host
        self.port = port
        self.term = term
        self.source = source
    }

    /// Cùng địa chỉ (không kể tên, nhiệm kỳ).
    func isSameAddress(as other: NodeMasterEndpoint) -> Bool {
        host == other.host && port == other.port
    }
}

/// Mã một yêu cầu `NodeClient` phát ra; tầng ứng dụng trả kết quả kèm mã này.
public struct NodeRequestID: Sendable, Hashable, Comparable, CustomStringConvertible {
    public var rawValue: UInt64

    public init(_ rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public var description: String { "#\(rawValue)" }

    public static func < (lhs: NodeRequestID, rhs: NodeRequestID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Một yêu cầu HTTP tới máy chủ. Tầng ứng dụng gửi tới `endpoint` (`http://host:port` + `path`).
public struct NodeRequest: Sendable, Hashable {
    public var id: NodeRequestID
    public var endpoint: NodeMasterEndpoint
    public var method: String
    public var path: String
    /// Tên tiêu đề viết như gửi (`Authorization`, `Last-Event-ID`, `X-Node-Epoch`, `Content-Type`).
    public var headers: [String: String]
    /// Thân JSON một dòng; rỗng khi không có.
    public var body: String

    public init(
        id: NodeRequestID,
        endpoint: NodeMasterEndpoint,
        method: String,
        path: String,
        headers: [String: String] = [:],
        body: String = ""
    ) {
        self.id = id
        self.endpoint = endpoint
        self.method = method
        self.path = path
        self.headers = headers
        self.body = body
    }
}

/// Các hẹn giờ của `NodeClient`. Mỗi loại tối đa một hẹn giờ đang chạy; hẹn lại là thay hẹn cũ.
public enum NodeTimer: String, Sendable, Hashable, CaseIterable {
    /// Hỏi kết quả ghép (`GET /node/pair/<id>`), 2 giây một lần.
    case pairPoll
    /// Gửi lại `POST /node/pair` sau lỗi, `429`, hay khác phiên bản.
    case pairRetry
    /// Nối lại luồng sự kiện theo `NodeReconnectPolicy`.
    case reconnect
    /// Đo đồng hồ kế tiếp (`ClockEstimator.nextSampleDelay()`).
    case clock
    /// Gửi báo cáo (2 giây một lần, hoặc sớm hơn khi có thay đổi đáng kể).
    case report
    /// Kiểm luồng im lặng quá 35 giây.
    case silence
    /// Tới mốc áp của cảnh đang giữ ("Đổi đồng khung", TM.7b, ``NodeApplySchedule``), và của phụ đề, nhạc nền đang chờ độ
    /// trễ phát (TM.16).
    case apply
    /// Mất máy chủ đủ lâu để hiện Trang chờ, hay đủ lâu sau khi nối lại để thôi hiện (TM.18). Chỉ hẹn khi máy chủ có đặt
    /// Trang chờ.
    case holding
}

/// Trạng thái chính của máy con, lộ ra cho giao diện.
public enum NodeClientPhase: Sendable, Hashable {
    /// Đang tìm máy chủ.
    case searching
    /// Đang hiện mã ghép, chờ người trực gõ mã ở máy chủ.
    case pairing(code: String)
    /// Đã có mã thiết bị, đang mở luồng lần đầu.
    case connecting
    /// Luồng sự kiện đang mở.
    case online
    /// Mất kết nối, đang thử lại (lần thứ `attempt` kể từ lần cuối nối được).
    case reconnecting(attempt: Int)
    /// Vừa bị gỡ ở máy chủ; ngay sau đó là `pairing`.
    case revoked
    /// Máy chủ khác phiên bản giao thức (`409` khi ghép, hay `hello` khác `proto`). Thử lại mỗi 60 giây.
    case incompatible(masterProto: Int)
}

/// Sự kiện tầng ứng dụng (hay công cụ phát lại) đưa vào `NodeClient`.
public enum NodeClientEvent: Sendable {
    /// Mở ứng dụng ở chế độ máy con, với mã thiết bị và máy chủ đã lưu (Keychain), nếu có.
    /// `savedTerm`: nhiệm kỳ cao nhất từng thấy của máy chủ đó (``NodeClientEffect/termRaised(_:)``, TM.11).
    case start(savedToken: String?, savedMasterID: UUID?, savedTerm: Int = 0, secured: Bool = false)
    case masterFound(NodeMasterEndpoint)
    case masterLost
    /// Các màn đang cắm vào máy con.
    case displaysChanged([NodeDisplay])
    /// Trả lời của một `request`, hay trả lời không phải `200` của một `openStream`. Tên tiêu đề không phân biệt hoa
    /// thường.
    case response(NodeRequestID, status: Int, headers: [String: String], body: String)
    /// Yêu cầu hỏng ở tầng mạng (không nối được, hết giờ).
    case requestFailed(NodeRequestID)
    /// Luồng `openStream` đã nhận `200` `text/event-stream`.
    case streamOpened(NodeRequestID)
    /// Byte của luồng, cắt ở bất kỳ đâu.
    case streamBytes(NodeRequestID, Data)
    /// Luồng đóng từ phía máy chủ hay mạng.
    case streamClosed(NodeRequestID)
    case timerFired(NodeTimer)
    /// Bộ đệm media vừa đổi (tệp mới đủ, hoặc kế hoạch chép đổi). `NodeClient` không tự đọc đĩa.
    case mediaChanged(available: Set<MediaID>, plan: NodeMediaReport?)
    case health(NodeHealthReport)
    case fontsMissing([String])
    /// Nguồn vào đang có hình từ máy chủ (TM.9): không còn tính là "nguồn vào thiếu" trong báo cáo.
    case inputsReceiving(Set<InputSourceID>)
    /// Công tắc "Cho máy chủ dùng camera của máy này" và các camera đang cắm (TM.12), cho báo cáo. Danh sách chỉ gửi
    /// khi `share` là `on`.
    case camerasChanged(share: NodeCameraShare, cameras: [NodeCameraInfo])
    /// Tình trạng phát tiếng chương trình (TM.15, ``NodeProgramAudioHealth/report(state:now:)``), cho báo cáo. `state` đổi
    /// thì báo cáo ngay; số đổi thì đi theo nhịp 2 giây.
    case programAudioStatus(NodeProgramAudioReport?)
    /// Luồng nguồn vào hay tiếng vừa đứng quá ``NodeLinkMeter/stallAfter`` giây (TM.14; mỗi lần đứng báo một lần).
    case streamStalled
    /// Hệ thống có đang giữ được máy thức không (TM.18), cho báo cáo của máy con đường xa.
    case awake(Bool)
    /// Máy con đang phát gì (TM.18), cho báo cáo của máy con đường xa.
    case presenting(NodePresentingReport?)
    /// Máy này giải nén được gì (TM.17), cho báo cáo của máy con đường xa. Chưa báo thì máy chủ không cấp hồ sơ `far`.
    case decodeCapability(NodeDecodeReport)
    /// Các nguồn đang nhận, theo hồ sơ (TM.17), cho báo cáo của máy con đường xa; đi theo nhịp 2 giây.
    case inputsReceived([NodeReceivedInput])
}

/// Việc `NodeClient` yêu cầu tầng ứng dụng làm.
public enum NodeClientEffect: Sendable, Equatable {
    /// Bắt đầu tìm máy chủ (Bonjour).
    case browse
    case request(NodeRequest)
    /// Mở luồng `GET /node/events`.
    case openStream(NodeRequest)
    case closeStream(NodeRequestID)
    /// Bỏ một yêu cầu đang chờ (hàng đợi đầy, hay đã quá cũ); kết quả về sau bị bỏ qua.
    case cancelRequest(NodeRequestID)
    case setTimer(NodeTimer, after: TimeInterval)
    case cancelTimer(NodeTimer)
    /// Vẽ cảnh cho Đầu ra đích `scene.target`; ứng dụng tra màn theo `assignment`.
    case present(NodePresentedScene)
    case assignment(NodeAssignment)
    case showPairingCode(String, masterName: String?)
    case hidePairingCode
    case saveCredentials(token: String, masterID: UUID)
    case clearCredentials
    /// Danh sách cần có mới (đã lấy `GET /node/manifest`); ứng dụng lập kế hoạch chép bằng `MediaSyncPlanner` rồi báo
    /// lại bằng `mediaChanged`.
    case manifestReceived(MediaManifest)
    case phaseChanged(NodeClientPhase)
    /// Máy chủ thoát có chủ ý: ứng dụng làm theo cài đặt "Khi máy chủ thoát". `NodeClient` vẫn tự nối lại.
    case masterSaysBye
    /// Tuỳ chọn máy chủ đặt (sự kiện `config`, TM.7): tiếng, "Khi máy chủ thoát".
    case options(NodeOptions)
    /// Các màn hiện Ảnh thử (sự kiện `testPattern`, TM.7).
    case testPattern(NodeTestPattern)
    /// Vị trí thật các video trên máy chủ (sự kiện `videoClock`, TM.7), cho ``VideoSyncBook``.
    case videoClock(NodeVideoClock)
    /// Phụ đề lớp hiệu ứng của Đầu ra chính (sự kiện `captions`, TM.10): vẽ bằng `CaptionOverlay` trên các màn vai Đầu
    /// ra chính; `off` là bỏ lớp phủ. Cũng ra khi bị thu hồi (`off`) và khi máy chủ mở lại (`off`).
    case captions(NodeCaptions)
    /// Nguồn vào máy chủ đang chuyển tiếp (sự kiện `inputs`, TM.9): ứng dụng mở `GET /node/input/<id>` cho nguồn vừa có
    /// trong đây vừa có trong cảnh đang chiếu (``NodeInputSubscriptions``). Cũng ra rỗng khi bị thu hồi và khi máy chủ
    /// mở lại.
    case inputs(NodeInputs)
    /// Camera của máy này máy chủ đang cần (sự kiện `uplinks`, TM.12): ứng dụng đưa vào ``NodeUplinkSenderState``.
    /// Cũng ra rỗng khi bị thu hồi, khi máy chủ mở lại và khi mất máy chủ quá ``NodeClient/uplinkHold`` giây.
    case uplinks(NodeUplinks)
    /// Lớp Âm thanh của máy chủ (sự kiện `audio`, TM.13): ứng dụng đổi mốc sang giờ máy con rồi đưa cho bộ phát (chỉ khi
    /// "Tiếng trên máy con" bật). Cũng ra `NodeAudio.stopped` khi bị thu hồi. Mất máy chủ thì không ra gì: nhạc chạy tiếp.
    case audio(NodeAudio)
    /// Tiếng chương trình (sự kiện `programAudio`, TM.15): đưa vào ``NodeProgramAudioSubscription``. `nil` khi bị thu hồi
    /// và khi máy chủ mở lại (bản mới tới trong lời chào).
    case programAudio(NodeProgramAudio?)
    /// Độ trễ phát của máy này vừa đổi (sự kiện `playout`, TM.16), cho cửa sổ máy con. Cảnh, phụ đề, nhạc nền đã được
    /// `NodeClient` giữ tới mốc; nguồn vào, tiếng, video lấy ``NodeClient/playoutClock(now:)`` và
    /// ``NodeClient/playoutDelay(now:)`` mỗi lần xét. Cũng ra `.immediate` khi máy chủ mở lại và khi bị thu hồi.
    case playout(NodePlayout)
    /// Hàng chờ của độ trễ phát vừa bị bỏ (`resync`, `bye`, máy chủ mở lại, bị gỡ, máy ngủ dậy): ứng dụng bỏ khung
    /// Nguồn vào đang chờ (``NodeInputPlayoutQueue/flush()``). Không ra khi không có độ trễ.
    case playoutFlushed
    /// Mất máy chủ quá lâu: hiện Trang chờ (TM.18, ``NodeHoldingPage/scene(media:fileExtension:canvas:playbackID:startedAt:)``)
    /// trên mọi màn đang được gán. `nil`: Trang chờ cấp sẵn (``NodeHoldingPage/builtInScene(canvas:)``); tệp hỏng hay mất
    /// thì ứng dụng cũng dùng bản cấp sẵn.
    case showHolding(MediaID?)
    /// Thôi Trang chờ: vẽ lại cảnh đang có của từng màn. Luôn ra trước cảnh đầu tiên sau khi nối lại.
    case leaveHolding
    /// Nhiệm kỳ cao nhất từng thấy vừa đổi (TM.11): ghi xuống đĩa cạnh mã thiết bị, đưa lại ở `start`. Về 0 khi mã thiết
    /// bị bị xoá (máy chủ sau có thể là máy khác).
    case termRaised(Int)
    /// Máy chủ vừa nối có nhiệm kỳ thấp hơn số từng thấy (máy chính cũ quay lại): đã đóng luồng, không áp gì của nó, đang
    /// tìm máy khác và nối lại (TM.11).
    case staleMaster(term: Int)
    /// TM.19: máy chủ đã ghép vừa chứng minh được lần đầu; ứng dụng lưu `secured` cùng mã thiết bị.
    case masterSecured
    /// TM.19: máy tự nhận là máy chủ không chứng minh được (hay máy chủ bản cũ); dòng tình trạng ở cửa sổ máy con.
    case masterUnverified(NodeMasterUnverified)
    /// Việc của máy dự phòng (TM.11), cho ``TakeoverPolicy`` và bản sao. Máy con thường không bao giờ nhận việc này.
    case standby(StandbyClientEffect)
}

/// Việc `NodeClient` ra khi máy này là máy dự phòng (TM.11).
public enum StandbyClientEffect: Sendable, Equatable {
    /// `assign.standby` đổi. Mất vai (máy chủ bỏ đánh dấu, bị gỡ) là `false`.
    case role(Bool)
    /// `hello` của máy chủ được chấp nhận.
    case connected(term: Int)
    case beat(StandbyBeat)
    /// Ảnh chụp mới hơn bản đang giữ: giữ trong bộ nhớ và ghi vào sổ của bản sao.
    case state(StandbyStateEnvelope)
    /// Số phiên bản các phần phải kéo.
    case notice(StandbyNotice)
    case handover(StandbyHandover)
}

/// Lý do máy chủ chưa xác minh được (TM.19 mục 4.3 điều 7).
public enum NodeMasterUnverified: String, Sendable, Hashable {
    /// Máy chủ không nhận ra máy này (`unknown-node`).
    case refused
    /// Có câu trả lời nhưng không chứng minh được (sai `proof`, sai `addr`, sai `masterID`).
    case mismatch
    /// Máy chủ bản cũ chưa có `prove` (sau khi đã từng xác minh, hay chế độ cũ).
    case outdated
}
