// remote-replay: phát lại một kịch bản lệnh qua bảng đường remote web, không đụng mạng (giai đoạn 5, X2).
//
//   swift run --package-path Packages/TrinhChieuCore remote-replay <kịch bản.jsonl>
//
// Vào: tệp JSONL, mỗi dòng một bước (không có tệp thì đọc stdin):
//   {"op":"open-code"}                                      mở mã ghép
//   {"op":"pair","name":"iPhone GIA","from":"192.168.1.50","code":"123456"}   ghép (không có code thì dùng mã đang mở)
//   {"op":"role","device":0,"role":"operator"}              đổi quyền thiết bị thứ 0 (theo thứ tự ghép)
//   {"op":"listen","device":0}                              mở luồng sự kiện của thiết bị
//   {"op":"state","itemTitle":"...","slideIndex":0,"slideCount":3,"slideText":"...","nextText":"...","locked":false}
//   {"op":"content","planTitle":"...","items":["Mục 1","Mục 2"]}
//   {"op":"do","device":0,"seq":1,"action":{"type":"next"}}  gửi lệnh; `ignore` thay kết quả bằng {"result":"ignored"}
//   {"op":"advance","seconds":2}                            tua đồng hồ giả
//   {"op":"revoke","device":0}                              gỡ thiết bị từ Cài đặt
//   {"op":"raw","method":"GET","path":"/remote/state","device":0}   yêu cầu tuỳ ý
// Ra (stdout): mỗi yêu cầu một dòng `> <đường> <mã> <thân>`, rồi các sự kiện SSE mới của từng luồng đang mở, dạng
// `< <thiết bị> <event> <data>`. Mã thiết bị trong thân thay bằng `<mã>`. Đồng hồ và nguồn ngẫu nhiên là giả nên
// kết quả lặp lại được, dùng để so với tệp mẫu (`scripts/check.sh`) và làm máy chủ giả khi thử trang remote (X4).

import ControlWeb
import CoreModel
import Foundation
import LocalWeb

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = Date(timeIntervalSince1970: 1_765_000_000)

    var now: Date {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(_ seconds: TimeInterval) {
        lock.lock()
        value += seconds
        lock.unlock()
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var value: UInt8 = 0

    func bytes(_ count: Int) -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        return (0..<count).map { _ in
            value &+= 29
            return value
        }
    }
}

actor Performer {
    var ignoreNext = false

    func setIgnore() {
        ignoreNext = true
    }

    func perform(_ action: ControlAction) -> RemoteActionResult {
        if ignoreNext {
            ignoreNext = false
            return .ignored("locked")
        }
        return .applied
    }
}

struct Step: Decodable {
    var op: String
    var name: String?
    var from: String?
    var code: String?
    var device: Int?
    var role: RemoteRole?
    var seq: Int?
    var action: ControlAction?
    var ignore: Bool?
    var seconds: Double?
    var method: String?
    var path: String?
    var body: String?
    var itemTitle: String?
    var slideIndex: Int?
    var slideCount: Int?
    var slideText: String?
    var nextText: String?
    var locked: Bool?
    var frozen: Bool?
    var planTitle: String?
    var items: [String]?
}

let arguments = Array(CommandLine.arguments.dropFirst())
let input: String
if let path = arguments.first {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
        fail("Không đọc được \(path)")
    }
    input = text
} else {
    input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
}

let clock = Clock()
let counter = Counter()
let performer = Performer()
let registry = PairingRegistry(now: { clock.now }, randomBytes: { counter.bytes($0) })
let hub = RemoteHub(now: { clock.now })
let router = ControlWebRouter(
    registry: registry, hub: hub, now: { clock.now },
    perform: { action, _ in await performer.perform(action) }
)
let host = "192.168.1.20:8717"
var tokens: [String] = []
var deviceIDs: [String] = []
var listeners: [(device: Int, subscription: RemoteHub.Subscription)] = []
var currentCode = ""

@MainActor
func masked(_ text: String) -> String {
    var result = text
    for token in tokens where !token.isEmpty {
        result = result.replacingOccurrences(of: token, with: "<mã>")
    }
    return result
}

@MainActor
func send(_ method: String, _ path: String, body: String = "", device: Int? = nil, from address: String) async
    -> RemoteResponse
{
    var headers = ["host": host]
    if method == "POST" {
        headers["origin"] = "http://" + host
    }
    if let device, tokens.indices.contains(device) {
        headers["authorization"] = "Bearer " + tokens[device]
    }
    let pieces = path.split(separator: "?", maxSplits: 1)
    var query: [String: String] = [:]
    if pieces.count == 2 {
        for pair in pieces[1].split(separator: "&") {
            let keyValue = pair.split(separator: "=", maxSplits: 1)
            query[String(keyValue[0])] = keyValue.count == 2 ? String(keyValue[1]) : ""
        }
    }
    let request = HTTPRequest(
        method: method, path: String(pieces[0]), query: query, headers: headers, body: Array(body.utf8))
    let peer = RemotePeer(address: address, localAddresses: ["192.168.1.20"], hostName: "may-chieu")
    let response = await router.respond(to: request, from: peer)
    let reply = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any]
    if let token = reply?["token"] as? String, let id = reply?["deviceID"] as? String {
        tokens.append(token)
        deviceIDs.append(id)
    }
    let isJSON = response.headers["Content-Type"]?.hasPrefix("application/json") ?? false
    // Trang và tài nguyên chỉ in loại, để tệp mẫu không đổi mỗi lần sửa trang.
    let type = response.headers["Content-Type"] ?? ""
    let shown = isJSON ? String(decoding: response.body, as: UTF8.self) : (type.isEmpty ? "" : "<\(type)>")
    print("> \(method) \(masked(path)) \(response.status) \(masked(shown))")
    return response
}

@MainActor
func flushEvents() async {
    for listener in listeners {
        for message in await hub.takePending(listener.subscription) where !message.isKeepAlive {
            print("< \(listener.device) \(message.event) \(masked(message.data))")
        }
    }
}

for (number, line) in input.split(separator: "\n").enumerated() {
    let text = line.trimmingCharacters(in: .whitespaces)
    guard !text.isEmpty, !text.hasPrefix("#") else {
        continue
    }
    guard let step = try? JSONDecoder().decode(Step.self, from: Data(text.utf8)) else {
        fail("Dòng \(number + 1): không đọc được bước")
    }
    let address = step.from ?? "192.168.1.50"
    switch step.op {
    case "open-code":
        currentCode = await registry.openCode().code
        print("# mở mã ghép")
    case "pair":
        let code = step.code ?? currentCode
        let body = RemoteStateBuilder.json(["code": code, "name": step.name ?? ""])
        _ = await send("POST", "/remote/pair", body: body, from: address)
    case "role":
        guard let device = step.device, deviceIDs.indices.contains(device), let role = step.role else {
            fail("Dòng \(number + 1): role cần device và role")
        }
        await router.setRole(role, deviceID: deviceIDs[device])
        print("# thiết bị \(device) đổi quyền \(role.rawValue)")
    case "listen":
        guard let device = step.device, tokens.indices.contains(device) else {
            fail("Dòng \(number + 1): listen cần device đã ghép")
        }
        let response = await send("GET", "/remote/events?t=" + tokens[device], from: address)
        if case .eventStream(_, let subscription) = response {
            listeners.removeAll { $0.device == device }
            listeners.append((device, subscription))
        }
    case "state":
        let state = RemoteStateInput(
            itemTitle: step.itemTitle, slideIndex: step.slideIndex, slideCount: step.slideCount ?? 0,
            slideText: step.slideText, nextText: step.nextText, frozen: step.frozen ?? false,
            locked: step.locked ?? false)
        await hub.update(state)
    case "content":
        let items = (step.items ?? []).enumerated().map { index, title in
            RemotePlanItem(
                id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index + 1)) ?? UUID(),
                title: title, kind: "song")
        }
        await hub.updateContent(RemoteContentInput(planTitle: step.planTitle, items: items))
    case "do":
        if step.ignore == true {
            await performer.setIgnore()
        }
        let action = step.action.map { RemoteStateBuilder.json($0) } ?? "null"
        let body = "{\"seq\":\(step.seq ?? 0),\"action\":\(action)}"
        _ = await send("POST", "/remote/do", body: body, device: step.device, from: address)
    case "advance":
        clock.advance(step.seconds ?? 1)
        print("# tua \(step.seconds ?? 1) giây")
    case "revoke":
        guard let device = step.device, deviceIDs.indices.contains(device) else {
            fail("Dòng \(number + 1): revoke cần device đã ghép")
        }
        await router.revoke(deviceID: deviceIDs[device])
        print("# gỡ thiết bị \(device)")
    case "raw":
        _ = await send(
            step.method ?? "GET", step.path ?? "/remote/", body: step.body ?? "", device: step.device, from: address)
    default:
        fail("Dòng \(number + 1): bước lạ \(step.op)")
    }
    await flushEvents()
}
