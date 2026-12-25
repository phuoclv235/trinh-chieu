import CoreModel
import Foundation

/// Một lớp cảnh viết gọn trong kịch bản `node-replay`: `text:"…"`, `image:<MediaID>`, `video:<MediaID>`,
/// `input:<id>`, `pip:<id>` (nguồn vào ở ô nhỏ góc màn).
public enum NodeScriptLayer: Sendable, Hashable {
    case text(String)
    case image(MediaID)
    case video(MediaID)
    case input(InputSourceID)
    /// Nguồn vào ở ô nhỏ góc dưới phải (TM.17: nguồn phụ của máy con đường xa).
    case inset(InputSourceID)

    /// Đọc dạng gọn; `nil` khi không hiểu.
    public init?(compact: String) {
        guard let colon = compact.firstIndex(of: ":") else {
            return nil
        }
        let kind = String(compact[..<colon])
        var value = String(compact[compact.index(after: colon)...])
        switch kind {
        case "text":
            if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
            }
            self = .text(value)
        case "image", "video", "input", "pip":
            guard !value.isEmpty, !value.contains(where: { $0.isWhitespace || $0 == "\"" }) else {
                return nil
            }
            switch kind {
            case "image": self = .image(MediaID(value))
            case "video": self = .video(MediaID(value))
            case "pip": self = .inset(InputSourceID(value))
            default: self = .input(InputSourceID(value))
            }
        default:
            return nil
        }
    }
}

/// Một mục Danh sách cần có trong kịch bản.
public struct NodeScriptMediaItem: Sendable, Hashable {
    public var id: MediaID
    public var bytes: Int
    public var fileExtension: String

    public init(id: MediaID, bytes: Int, fileExtension: String = "jpg") {
        self.id = id
        self.bytes = bytes
        self.fileExtension = fileExtension
    }
}

/// Một camera máy chủ cần trong bước `camera-demand` (TM.12).
public struct NodeScriptCameraDemand: Sendable, Hashable {
    public var node: String
    public var key: String
    public var rank: NodeUplinkRank

    public init(node: String, key: String, rank: NodeUplinkRank) {
        self.node = node
        self.key = key
        self.rank = rank
    }
}

/// Một bước của kịch bản `node-replay` (đã trải `repeat`).
public struct NodeScriptStep: Sendable, Hashable {
    public enum Action: Sendable, Hashable {
        /// Hạt giống cho nhiễu đường nối và mã ghép.
        case seed(UInt64)
        /// Thêm một máy con: tên, các màn, lệch đồng hồ (giây), trễ và nhiễu mạng (mili giây, mỗi chiều); `acceptsLooks`
        /// `false` là máy con bản cũ không hiểu kênh riêng (TM.8).
        case node(
            name: String, displays: [String], skew: Double, latencyMs: Double, jitterMs: Double,
            acceptsLooks: Bool = true)
        /// Người trực gõ mã đang hiện trên máy con (`wrong`: gõ sai).
        case approve(node: String, wrong: Bool)
        /// Gán một màn của máy con; `nil` là Không dùng. `look`: tên ngắn của Cảnh đầu ra riêng (TM.8), `nil` là theo
        /// máy chủ.
        case assign(node: String, display: String, target: OutputTarget?, look: String? = nil)
        /// Phát cảnh của một vai gốc, hay (có `look`, TM.8) của kênh riêng vai gốc + Cảnh `look`.
        case publish(target: OutputTarget, layers: [NodeScriptLayer], look: String? = nil)
        case manifest([NodeScriptMediaItem])
        case mediaArrive(node: String, media: MediaID)
        case linkDown(node: String)
        case linkUp(node: String)
        case masterRestart
        case revoke(node: String)
        case bye
        case corrupt(node: String)
        /// Bật, tắt "Đổi đồng khung" ở máy chủ (TM.7b): cảnh phát sau đó mang `applyAt` khi có máy con đang nối.
        case frameSync(Bool)
        /// Công tắc chia sẻ camera và các camera đang cắm ở một máy con (TM.12); camera là `key` và tên.
        case cameras(node: String, share: NodeCameraShare, cameras: [NodeCameraInfo])
        /// Các camera máy con máy chủ đang cần, theo thứ tự (TM.12); rỗng là thôi cần.
        case cameraDemand([NodeScriptCameraDemand])
        /// Lớp Âm thanh của máy chủ (TM.13): `media` là bản đang phát (`nil` là dừng hẳn), `paused` tạm dừng.
        case audio(media: MediaID?, paused: Bool)
        /// Công tắc "Gửi tiếng chương trình" ở máy chủ (TM.15) và lựa chọn tiếng riêng của các máy con nêu tên (máy không
        /// nêu giữ lựa chọn cũ).
        case programAudio(on: Bool, delayMs: Int, sources: [String: NodeAudioSource])
        /// Máy con nối bằng đường nào từ lần mở kết nối kế tiếp (TM.14): `far` là địa chỉ trong dải VPN.
        case link(node: String, link: NodeLink)
        /// Phần trăm lượt yêu cầu của máy con bị mất trên đường (TM.14); byte luồng bị mất thì tới trễ 200 ms (TCP gửi lại).
        case loss(node: String, percent: Double)
        /// Máy chủ đặt độ trễ phát cho một máy con (mili giây, TM.16); chỉ có hiệu lực ở đường xa.
        case playout(node: String, delayMs: Int)
        /// Trễ mạng mỗi chiều của một máy con từ lúc này (mili giây, TM.18): đường yếu rồi tốt lại giữa buổi.
        case latency(node: String, ms: Double)
        /// Trang chờ khi mất liên lạc máy chủ đặt cho máy con đường xa (TM.18); `media` `nil` là chưa đặt.
        case holding(media: MediaID?, afterSeconds: Int)
        /// Bật, tắt LIVE ở máy chủ (TM.18): có bước này thì mô phỏng ghi nhật ký buổi nhóm.
        case live(Bool)
        /// Sức chứa đường tới một máy con đường xa (Mb/giây, TM.17): có bước này thì mô phỏng chạy cả hồ sơ hình đường xa.
        case farCapacity(node: String, megabits: Double)
        /// Hàng chờ hình của máy con bỏ dữ liệu mỗi giây trong chừng này giây (TM.17).
        case congest(node: String, seconds: Double)
        /// Máy con ngừng đọc luồng sự kiện chừng này giây: hàng ở máy chủ tràn thành `resync` (C6).
        case stall(node: String, seconds: Double)
        /// Bật Ảnh thử trên các màn của máy con; danh sách rỗng là tắt (C6).
        case testPattern(node: String, displays: [String])
        /// Máy lạ trong mạng quảng bá cùng `masterID`, nhiệm kỳ cao (TM.19, C1); `nil` là tắt máy lạ.
        case impostor(NodeImpostorMode?)
        /// In nhật ký các buổi nhóm (TM.18).
        case journal
        /// Đánh dấu máy con làm máy dự phòng (`nil`: bỏ), kèm "Tự nhận sau" (giây) (TM.11).
        case standby(node: String?, autoTakeover: Int?)
        /// Luồng chính của máy chủ đứng (nhịp vẫn tới, `uiAge` tăng) hay chạy lại.
        case beatStall(Bool)
        /// Máy chính chết: tiến trình thoát (kết nối bị từ chối), hay mất điện (`silent`, chỉ im).
        case killMaster(silent: Bool)
        /// Người trực bấm "Nhận điều khiển" ở máy dự phòng.
        case takeover(node: String, confirmed: Bool)
        /// Máy chính cũ mở lại: dò rồi chạy hay hỏi.
        case masterReturns
        /// Máy chính giao quyền có chủ ý.
        case handover
        /// Máy dự phòng xin máy chính giao quyền ("Lấy lại quyền điều khiển").
        case requestHandover(node: String)
        /// Dây mạng giữa máy chính và máy dự phòng đứt (`true`) hay nối lại; máy con khác vẫn thấy cả hai.
        case split(Bool)
        case status
        case end
    }

    /// Giây kể từ đầu kịch bản.
    public var at: TimeInterval
    /// Số dòng trong tệp (1 trở đi).
    public var line: Int
    public var action: Action

    public init(at: TimeInterval, line: Int, action: Action) {
        self.at = at
        self.line = line
        self.action = action
    }
}

/// Lỗi cú pháp của kịch bản, kèm số dòng.
public struct NodeScriptError: Error, Sendable, Hashable, CustomStringConvertible {
    public var line: Int
    public var message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }

    public var description: String { "Dòng \(line): \(message)" }
}

/// Đọc kịch bản JSONL của `node-replay`. Mỗi dòng một đối tượng có `at` (giây) và `op`; dòng trống và dòng bắt đầu
/// `#` bị bỏ. Các bước:
///
/// ```text
/// {"at":0,"op":"seed","seed":7}
/// {"at":0,"op":"node","name":"A","displays":["D1"],"skew":3.2,"latency":2,"jitter":0}
/// {"at":1,"op":"approve","node":"A"}                 ({"wrong":true}: gõ sai)
/// {"at":2,"op":"assign","node":"A","display":"D1","target":"program"}   (target null: Không dùng)
/// {"at":2,"op":"assign","node":"A","display":"D2","target":"program","look":"sanh"}   (TM.8: Cảnh riêng "sanh")
/// {"at":3,"op":"publish","target":"program","look":"sanh","layers":["text:\"Lời\""]}   (cảnh của kênh riêng)
/// {"at":0,"op":"node","name":"C","displays":["D1"],"looks":false}   (máy con bản cũ, không hiểu kênh riêng)
/// {"at":2,"op":"frame-sync","on":true}   (TM.7b: bật "Đổi đồng khung" ở máy chủ)
/// {"at":3,"op":"cameras","node":"A","share":"on","cameras":[{"key":"c1","name":"Camera 1"}]}   (TM.12)
/// {"at":4,"op":"camera-demand","demand":[{"node":"A","key":"c1","rank":"onAir"}]}   (TM.12: onAir, keepWarm, preview)
/// {"at":3,"op":"program-audio","on":true,"delay":200,"sources":{"A":"program","B":"local"}}   (TM.15)
/// {"at":0,"op":"link","node":"A","link":"far"}   {"at":5,"op":"loss","node":"A","percent":1}   (TM.14: đường xa)
/// {"at":2,"op":"playout","node":"A","delay":1000}   (TM.16: độ trễ phát của máy con đường xa, mili giây)
/// {"at":2,"op":"holding","media":"trang-cho","after":30}   {"at":5,"op":"latency","node":"A","ms":160}   (TM.18)
/// {"at":4,"op":"stall","node":"A","seconds":5}   {"at":4,"op":"test-pattern","node":"A","displays":["D1"]}   (C6)
/// {"at":4,"op":"far-cap","node":"A","mbps":3}   {"at":9,"op":"congest","node":"A","seconds":5}   (TM.17: hình đường xa)
/// {"at":3,"op":"live","on":true}   {"at":99,"op":"journal"}   (TM.18: nhật ký buổi nhóm phòng phụ)
/// {"at":5,"op":"standby","node":"B","auto":5}   (TM.11: B là máy dự phòng; `node` vắng là bỏ; `auto` vắng là hỏi)
/// {"at":8,"op":"beat-stall","on":true}   {"at":9,"op":"kill-master","silent":true}   (TM.11: đứng; mất điện)
/// {"at":12,"op":"takeover","node":"B","confirm":true}   {"at":30,"op":"master-returns"}   (TM.11)
/// {"at":20,"op":"handover"}   {"at":20,"op":"split","on":true}   (TM.11: chuyển quyền; đứt dây giữa hai máy)
/// {"at":18,"op":"request-handover","node":"B"}   (TM.11: máy dự phòng xin lấy lại quyền; máy chính trả lời bằng `handover`)
/// {"at":3,"op":"publish","target":"program","layers":["text:\"Trang {n}\"","image:nen-1"],"repeat":50,"every":0.2}
/// {"at":3,"op":"manifest","items":[{"id":"nen-1","bytes":1000,"ext":"jpg"}]}
/// {"at":4,"op":"media-arrive","node":"A","media":"nen-1"}
/// {"at":5,"op":"link-down","node":"A"}    {"op":"link-up"}    {"op":"master-restart"}    {"op":"revoke"}
/// {"at":9,"op":"bye"}    {"op":"corrupt","node":"A"}    {"op":"status"}    {"op":"end"}
/// ```
///
/// `repeat` trải bước `publish` thành `repeat` bước cách nhau `every` giây, `{n}` trong lớp thay bằng 1, 2, ...
public enum NodeScript {
    public static let maxRepeat = 10_000
    public static let maxSteps = 100_000

    private struct Raw: Decodable {
        var at: Double?
        var op: String?
        var seed: UInt64?
        var name: String?
        var node: String?
        var displays: [String]?
        var skew: Double?
        var latency: Double?
        var jitter: Double?
        var wrong: Bool?
        var display: String?
        var target: String?
        var layers: [String]?
        var items: [RawItem]?
        var media: String?
        var `repeat`: Int?
        var every: Double?
        var look: String?
        var looks: Bool?
        var on: Bool?
        var share: String?
        var cameras: [RawCamera]?
        var demand: [RawDemand]?
        var paused: Bool?
        var delay: Int?
        var sources: [String: String]?
        var link: String?
        var percent: Double?
        var ms: Double?
        var after: Int?
        var mbps: Double?
        var seconds: Double?
        var auto: Int?
        var silent: Bool?
        var confirm: Bool?
        var mode: String?
    }

    private struct RawCamera: Decodable {
        var key: String
        var name: String?
    }

    private struct RawDemand: Decodable {
        var node: String
        var key: String
        var rank: String?
    }

    private struct RawItem: Decodable {
        var id: String
        var bytes: Int
        var ext: String?
    }

    public static func parse(_ text: String) -> Result<[NodeScriptStep], NodeScriptError> {
        var steps: [NodeScriptStep] = []
        var nodes = Set<String>()
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        for (index, rawLine) in lines.enumerated() {
            let number = index + 1
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else {
                continue
            }
            guard let raw = try? JSONDecoder().decode(Raw.self, from: Data(line.utf8)) else {
                return .failure(NodeScriptError(line: number, message: "không đọc được JSON"))
            }
            switch parse(raw, line: number, nodes: &nodes) {
            case .success(let parsed):
                steps.append(contentsOf: parsed)
                if steps.count > maxSteps {
                    return .failure(NodeScriptError(line: number, message: "quá \(maxSteps) bước"))
                }
            case .failure(let error):
                return .failure(error)
            }
        }
        return .success(steps)
    }

    private static func parse(
        _ raw: Raw,
        line: Int,
        nodes: inout Set<String>
    ) -> Result<[NodeScriptStep], NodeScriptError> {
        func fail(_ message: String) -> Result<[NodeScriptStep], NodeScriptError> {
            .failure(NodeScriptError(line: line, message: message))
        }
        guard let at = raw.at, at.isFinite, at >= 0 else {
            return fail("thiếu `at` (giây, không âm)")
        }
        guard let op = raw.op else {
            return fail("thiếu `op`")
        }
        func known(_ name: String?) -> String? {
            guard let name, nodes.contains(name) else {
                return nil
            }
            return name
        }
        let action: NodeScriptStep.Action
        switch op {
        case "seed":
            guard let seed = raw.seed else {
                return fail("seed cần `seed`")
            }
            action = .seed(seed)
        case "node":
            guard let name = raw.name, !name.isEmpty, !nodes.contains(name) else {
                return fail("node cần `name` mới, không trùng")
            }
            let latency = raw.latency ?? 1
            let jitter = raw.jitter ?? 0
            let skew = raw.skew ?? 0
            guard latency.isFinite, latency >= 0, jitter.isFinite, jitter >= 0, skew.isFinite else {
                return fail("latency, jitter không âm, skew hữu hạn")
            }
            nodes.insert(name)
            action = .node(
                name: name, displays: raw.displays ?? ["D1"], skew: skew, latencyMs: latency, jitterMs: jitter,
                acceptsLooks: raw.looks ?? true)
        case "approve":
            guard let node = known(raw.node) else {
                return fail("approve cần `node` đã khai báo")
            }
            action = .approve(node: node, wrong: raw.wrong ?? false)
        case "assign":
            guard let node = known(raw.node), let display = raw.display else {
                return fail("assign cần `node` đã khai báo và `display`")
            }
            var target: OutputTarget?
            if let name = raw.target {
                guard let parsed = OutputTarget(rawValue: name) else {
                    return fail("Đầu ra đích lạ: \(name)")
                }
                target = parsed
            }
            guard raw.look?.isEmpty != true else {
                return fail("assign: `look` rỗng")
            }
            action = .assign(node: node, display: display, target: target, look: raw.look)
        case "publish":
            guard let name = raw.target, let target = OutputTarget(rawValue: name) else {
                return fail("publish cần `target` là program, broadcast hay stage")
            }
            let count = raw.repeat ?? 1
            let every = raw.every ?? 0
            guard count >= 1, count <= maxRepeat, every.isFinite, every >= 0 else {
                return fail("repeat từ 1 tới \(maxRepeat), every không âm")
            }
            guard raw.look?.isEmpty != true else {
                return fail("publish: `look` rỗng")
            }
            var steps: [NodeScriptStep] = []
            for n in 1...count {
                var layers: [NodeScriptLayer] = []
                for compact in raw.layers ?? [] {
                    let text = compact.replacingOccurrences(of: "{n}", with: String(n))
                    guard let layer = NodeScriptLayer(compact: text) else {
                        return fail("lớp lạ: \(compact)")
                    }
                    layers.append(layer)
                }
                steps.append(
                    NodeScriptStep(
                        at: at + Double(n - 1) * every, line: line,
                        action: .publish(target: target, layers: layers, look: raw.look)))
            }
            return .success(steps)
        case "manifest":
            var items: [NodeScriptMediaItem] = []
            for item in raw.items ?? [] {
                guard item.bytes >= 0, !item.id.isEmpty else {
                    return fail("mục Danh sách cần có cần `id` và `bytes` không âm")
                }
                items.append(
                    NodeScriptMediaItem(id: MediaID(item.id), bytes: item.bytes, fileExtension: item.ext ?? "jpg"))
            }
            action = .manifest(items)
        case "media-arrive":
            guard let node = known(raw.node), let media = raw.media, !media.isEmpty else {
                return fail("media-arrive cần `node` đã khai báo và `media`")
            }
            action = .mediaArrive(node: node, media: MediaID(media))
        case "link-down", "link-up", "revoke", "corrupt":
            guard let node = known(raw.node) else {
                return fail("\(op) cần `node` đã khai báo")
            }
            switch op {
            case "link-down": action = .linkDown(node: node)
            case "link-up": action = .linkUp(node: node)
            case "revoke": action = .revoke(node: node)
            default: action = .corrupt(node: node)
            }
        case "master-restart":
            action = .masterRestart
        case "frame-sync":
            guard let on = raw.on else {
                return fail("frame-sync cần `on` là true hay false")
            }
            action = .frameSync(on)
        case "cameras":
            guard let node = known(raw.node), let share = raw.share.flatMap(NodeCameraShare.init(rawValue:)) else {
                return fail("cameras cần `node` đã khai báo và `share` là off, denied hay on")
            }
            var list: [NodeCameraInfo] = []
            for camera in raw.cameras ?? [] {
                guard let info = NodeCameraInfo(key: camera.key, name: camera.name ?? camera.key) else {
                    return fail("camera: `key` chỉ chữ thường và số")
                }
                list.append(info)
            }
            action = .cameras(node: node, share: share, cameras: list)
        case "camera-demand":
            var list: [NodeScriptCameraDemand] = []
            for entry in raw.demand ?? [] {
                guard nodes.contains(entry.node), NodeCameraInfo.isValidKey(entry.key) else {
                    return fail("camera-demand: `node` chưa khai báo hay `key` lạ")
                }
                let rank: NodeUplinkRank
                switch entry.rank ?? "onAir" {
                case "onAir": rank = .onAir
                case "keepWarm": rank = .keepWarm
                case "preview": rank = .preview
                default: return fail("camera-demand: `rank` là onAir, keepWarm hay preview")
                }
                list.append(NodeScriptCameraDemand(node: entry.node, key: entry.key, rank: rank))
            }
            action = .cameraDemand(list)
        case "audio":
            let media = raw.media.map { MediaID($0) }
            if let media, !MediaFileName.isValidID(media) {
                return fail("audio: `media` chỉ chữ, số, `-`, `_`")
            }
            action = .audio(media: media, paused: raw.paused ?? false)
        case "program-audio":
            guard let on = raw.on else {
                return fail("program-audio cần `on` là true hay false")
            }
            var sources: [String: NodeAudioSource] = [:]
            for (name, value) in raw.sources ?? [:] {
                guard nodes.contains(name), let source = NodeAudioSource(rawValue: value) else {
                    return fail("program-audio: `sources` cần máy con đã khai báo và off, local hay program")
                }
                sources[name] = source
            }
            action = .programAudio(on: on, delayMs: raw.delay ?? NodeProgramAudio.defaultDelayMs, sources: sources)
        case "link":
            guard let node = known(raw.node), let link = raw.link.flatMap(NodeLink.init(rawValue:)) else {
                return fail("link cần `node` đã khai báo và `link` là lan hay far")
            }
            action = .link(node: node, link: link)
        case "loss":
            guard let node = known(raw.node), let percent = raw.percent, (0...100).contains(percent) else {
                return fail("loss cần `node` đã khai báo và `percent` từ 0 tới 100")
            }
            action = .loss(node: node, percent: percent)
        case "playout":
            guard let node = known(raw.node), let delay = raw.delay, NodePlayout.range.contains(delay) else {
                return fail("playout cần `node` đã khai báo và `delay` từ 0 tới \(NodePlayout.range.upperBound)")
            }
            action = .playout(node: node, delayMs: delay)
        case "latency":
            guard let node = known(raw.node), let ms = raw.ms, (0...5000).contains(ms) else {
                return fail("latency cần `node` đã khai báo và `ms` từ 0 tới 5000")
            }
            action = .latency(node: node, ms: ms)
        case "far-cap":
            guard let node = known(raw.node), let mbps = raw.mbps, (0...1000).contains(mbps) else {
                return fail("far-cap cần `node` đã khai báo và `mbps` từ 0 tới 1000")
            }
            action = .farCapacity(node: node, megabits: mbps)
        case "stall":
            guard let node = known(raw.node), let seconds = raw.seconds, (0...30).contains(seconds) else {
                return fail("stall cần `node` đã khai báo và `seconds` từ 0 tới 30")
            }
            action = .stall(node: node, seconds: seconds)
        case "impostor":
            guard let raw = raw.mode else {
                return fail("impostor cần `mode`: old, bad-proof, relay, 401 hay off")
            }
            if raw == "off" {
                action = .impostor(nil)
            } else if let mode = NodeImpostorMode(rawValue: raw) {
                action = .impostor(mode)
            } else {
                return fail("impostor: `mode` lạ \(raw)")
            }
        case "test-pattern":
            guard let node = known(raw.node) else {
                return fail("test-pattern cần `node` đã khai báo")
            }
            action = .testPattern(node: node, displays: raw.displays ?? [])
        case "congest":
            guard let node = known(raw.node), let seconds = raw.seconds, (0...3600).contains(seconds) else {
                return fail("congest cần `node` đã khai báo và `seconds` từ 0 tới 3600")
            }
            action = .congest(node: node, seconds: seconds)
        case "holding":
            let media = raw.media.map { MediaID($0) }
            if let media, !MediaFileName.isValidID(media) {
                return fail("holding: `media` chỉ chữ, số, `-`, `_`")
            }
            action = .holding(media: media, afterSeconds: raw.after ?? NodeHoldingPage.defaultAfterSeconds)
        case "live":
            guard let on = raw.on else {
                return fail("live cần `on` là true hay false")
            }
            action = .live(on)
        case "journal":
            action = .journal
        case "standby":
            if raw.node != nil, known(raw.node) == nil {
                return fail("standby: `node` chưa khai báo")
            }
            if let auto = raw.auto, !StandbyNotice.autoTakeoverChoices.contains(auto) {
                return fail("standby: `auto` là 5, 10 hay 30")
            }
            action = .standby(node: raw.node, autoTakeover: raw.auto)
        case "beat-stall", "split":
            guard let on = raw.on else {
                return fail("\(op) cần `on` là true hay false")
            }
            action = op == "split" ? .split(on) : .beatStall(on)
        case "kill-master":
            action = .killMaster(silent: raw.silent ?? false)
        case "takeover":
            guard let node = known(raw.node) else {
                return fail("takeover cần `node` đã khai báo")
            }
            action = .takeover(node: node, confirmed: raw.confirm ?? false)
        case "master-returns":
            action = .masterReturns
        case "request-handover":
            guard let node = known(raw.node) else {
                return fail("request-handover cần `node` đã khai báo")
            }
            action = .requestHandover(node: node)
        case "handover":
            action = .handover
        case "bye":
            action = .bye
        case "status":
            action = .status
        case "end":
            action = .end
        default:
            return fail("bước lạ: \(op)")
        }
        return .success([NodeScriptStep(at: at, line: line, action: action)])
    }
}

/// Kiểu trả lời của máy lạ giả máy chủ trong `node-replay` (TM.19).
public enum NodeImpostorMode: String, Sendable, Hashable {
    /// Không có `POST /node/prove` (như máy chủ bản cũ): `404 not-found`.
    case old
    /// Trả `200` với `proof` bịa.
    case badProof = "bad-proof"
    /// Chuyển câu hỏi sang máy chủ thật rồi chuyển câu trả lời về (ký địa chỉ của máy chủ thật).
    case relay
    /// Trả `401` cho mọi đường.
    case unauthorized = "401"
}
