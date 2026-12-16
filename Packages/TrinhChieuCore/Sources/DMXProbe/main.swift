import Foundation
import Lighting
import LightingIO

// Thử tay đường xuất DMX (TL.0, `plans/den/TL.0-ban-thu-duong-xuat.md`). Dừng bằng Ctrl-C; không bao giờ gửi khung 0 khi
// dừng, để quan sát thiết bị làm gì khi mất tín hiệu.

let usage = """
    dmx-probe <lệnh> [tuỳ chọn]

      scan [--interface <ip>] [--seconds S]          gửi ArtPoll, in các bộ chuyển trả lời
      ports                                          liệt kê cổng nối tiếp có thể là dây ENTTEC
      set  --via sacn|artnet|enttec --universe N [--to <ip>|--port <đường dẫn>]
           --channel A[-B] --value 0..255 [--hold giây]   gửi đều 40 khung/giây, kênh khác bằng 0
      ramp --via … --universe N --channel A --seconds S     lên 0→255→0
      chase --via … --universe N --from A --to B --step ms  từng kênh sáng lần lượt
      listen --via sacn|artnet [--universe N] [--seconds S] in nguồn đang gửi vào
      jitter --via … --universe N --seconds S              đo độ lệch nhịp 40 khung/giây
      fade --via … --universe N [--to <ip>|--port <đường dẫn>] --fixture-profile <loại> [--mode M]
           --address A --color r,g,b [--seconds S] [--hold giây]
                                                     mờ một đèn lên màu qua máy đèn và vòng gửi thật
           <loại>: dimmer, hai-mau, rgb, rgbw, rgba, rgbaw, rgbawuv, spot8, spot16, wash16, bar8
           --mode: số thứ tự chế độ, từ 1 (mặc định chế độ cuối, thường đủ kênh nhất)
    """

/// Đọc tuỳ chọn dạng `--tên giá trị`.
struct Options {
    var values: [String: String] = [:]

    init(_ arguments: ArraySlice<String>) {
        var iterator = arguments.makeIterator()
        while let item = iterator.next() {
            guard item.hasPrefix("--") else { continue }
            values[String(item.dropFirst(2))] = iterator.next() ?? ""
        }
    }

    func string(_ name: String) -> String? { values[name] }
    func int(_ name: String, _ fallback: Int) -> Int { values[name].flatMap(Int.init) ?? fallback }
    func double(_ name: String, _ fallback: Double) -> Double { values[name].flatMap(Double.init) ?? fallback }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("dmx-probe: \(message)\n".utf8))
    exit(1)
}

func report(_ error: DMXIOError?) {
    guard let error else { return }
    FileHandle.standardError.write(Data("dmx-probe: \(error.errorDescription ?? "lỗi")\n".utf8))
}

/// Một đường gửi đã mở theo `--via`.
final class Output {
    let via: String
    let universe: Int
    private var udp: UDPSender?
    private var serial: SerialPort?
    private var host: String
    private var sequence: UInt8 = 0
    private let cid: [UInt8] = Array(UUID().uuidString.utf8.prefix(16))

    init(_ options: Options) {
        via = options.string("via") ?? "sacn"
        universe = options.int("universe", 1)
        host = options.string("to") ?? ""
        do {
            switch via {
            case "sacn":
                udp = try UDPSender(interface: options.string("interface"))
                if host.isEmpty { host = SACNPacket.multicastAddress(universe: universe) }
            case "artnet":
                udp = try UDPSender(interface: options.string("interface"))
                if host.isEmpty { host = "255.255.255.255" }
                sequence = 1
            case "enttec":
                guard let path = options.string("port") ?? SerialPort.candidatePorts().first else {
                    fail("không thấy dây ENTTEC; ghi --port /dev/cu.usbserial-…")
                }
                serial = try SerialPort(path: path)
                host = path
            default:
                fail("--via phải là sacn, artnet hoặc enttec")
            }
        } catch let error as DMXIOError {
            fail(error.errorDescription ?? "không mở được đường gửi")
        } catch {
            fail("không mở được đường gửi")
        }
        print("Gửi qua \(via) tới \(host), đường \(universe). Ctrl-C để dừng (không gửi khung 0).")
    }

    func send(_ slots: [UInt8]) {
        switch via {
        case "sacn":
            report(
                udp?.send(
                    SACNPacket.data(
                        universe: universe, sequence: sequence, cid: cid, sourceName: "dmx-probe", slots: slots),
                    to: host, port: SACNPacket.port))
            sequence = SACNPacket.nextSequence(sequence)
        case "artnet":
            report(
                udp?.send(
                    ArtNetPacket.dmx(universe: universe, sequence: sequence, slots: slots), to: host,
                    port: ArtNetPacket.port)
            )
            sequence = ArtNetPacket.nextSequence(sequence)
        default:
            report(serial?.write(EnttecProPacket.sendDMX(slots: slots)))
        }
    }
}

/// Chạy `body` 40 lần mỗi giây theo mốc tuyệt đối trong `seconds` giây (vô hạn khi `nil`). Trả độ lệch nhịp (giây).
@discardableResult
func every25ms(for seconds: Double?, _ body: (Double) -> Void) -> [Double] {
    let interval = 0.025
    let start = DispatchTime.now().uptimeNanoseconds
    var tick: UInt64 = 0
    var lateness: [Double] = []
    while true {
        let target = start + tick * UInt64(interval * 1e9)
        let now = DispatchTime.now().uptimeNanoseconds
        if now < target { usleep(useconds_t((target - now) / 1_000)) }
        let actual = DispatchTime.now().uptimeNanoseconds
        lateness.append(Double(actual - min(actual, target)) / 1e9)
        let elapsed = Double(actual - start) / 1e9
        if let seconds, elapsed > seconds { break }
        body(elapsed)
        tick += 1
        // Lỡ quá 100 ms thì bỏ các nhịp lỡ, không gửi bù dồn.
        let behind = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9 - Double(tick) * interval
        if behind > 0.1 { tick += UInt64(behind / interval) }
    }
    return lateness
}

func channels(_ text: String?) -> ClosedRange<Int> {
    let parts = (text ?? "1").split(separator: "-").compactMap { Int($0) }
    let low = min(max(parts.first ?? 1, 1), 512)
    let high = min(max(parts.last ?? low, low), 512)
    return low...high
}

/// Loại đèn dựng sẵn theo tên gọn cho `fade`.
let probeProfiles: [String: UUID] = [
    "dimmer": BuiltInProfiles.dimmer, "hai-mau": BuiltInProfiles.warmCoolWhite, "rgb": BuiltInProfiles.rgb,
    "rgbw": BuiltInProfiles.rgbw, "rgba": BuiltInProfiles.rgba, "rgbaw": BuiltInProfiles.rgbaw,
    "rgbawuv": BuiltInProfiles.rgbawuv, "spot8": BuiltInProfiles.spot8, "spot16": BuiltInProfiles.spot16,
    "wash16": BuiltInProfiles.wash16, "bar8": BuiltInProfiles.bar8,
]

/// `fade`: dựng giàn một đèn, một nguồn mờ vào, chạy qua ``LightingRunner`` thật (TL.2 mục 3).
func runFade(_ options: Options) {
    let universe = options.int("universe", 1)
    guard let profileID = probeProfiles[options.string("fixture-profile") ?? "rgb"],
        let profile = BuiltInProfiles.byID[profileID]
    else { fail("--fixture-profile phải là một trong: \(probeProfiles.keys.sorted().joined(separator: ", "))") }
    let modeIndex = min(max(options.int("mode", profile.modes.count), 1), profile.modes.count) - 1
    let mode = profile.modes[modeIndex]
    let address = min(max(options.int("address", 1), 1), 512)
    let parts = (options.string("color") ?? "255,255,255").split(separator: ",").compactMap { Double($0) }
    let color = LightColor(
        red: (parts.first ?? 255) / 255, green: (parts.dropFirst().first ?? 255) / 255,
        blue: (parts.dropFirst(2).first ?? 255) / 255)
    let destination: OutputDestination
    let host = options.string("to")
    switch options.string("via") ?? "sacn" {
    case "sacn": destination = .sacn(universe: universe, unicastHost: host, priority: 100)
    case "artnet": destination = .artNet(host: host ?? "255.255.255.255", portAddress: universe)
    case "enttec": destination = .enttecPro(serial: options.string("port") ?? "", port: 1)
    default: fail("--via phải là sacn, artnet hoặc enttec")
    }
    let fixtureID = UUID()
    let rig = LightRig(
        name: "dmx-probe",
        fixtures: [
            Fixture(
                id: fixtureID, number: 1, name: profile.name, profileID: profileID, modeID: mode.id,
                address: DMXAddress(universe: universe, channel: address))
        ], routes: [OutputRoute(universe: universe, destination: destination)])
    let cid = Array(UUID().uuidString.utf8.prefix(16))
    let runner = LightingRunner { route in
        switch route.destination {
        case .sacn(_, let unicastHost, let priority):
            SACNTransport(
                universe: route.universe, unicastHost: unicastHost, priority: priority, cid: cid,
                sourceName: "dmx-probe", interface: options.string("interface"))
        case .artNet(let host, let portAddress):
            ArtNetTransport(host: host, portAddress: portAddress, interface: options.string("interface"))
        case .enttecPro(let serial, _):
            EnttecProTransport(serial: serial) { path in
                path.isEmpty ? SerialPort.candidatePorts().first : path
            }
        }
    }
    let seconds = max(options.double("seconds", 3), 0)
    let source = ActiveSource(
        activatedAt: runner.now(),
        values: [
            AttributeKey(fixtureID: fixtureID, attribute: .dimmer): .level(1),
            AttributeKey(fixtureID: fixtureID, attribute: .color): .color(color),
        ], fadeIn: seconds)
    runner.submit(
        LightingSnapshot(revision: 1, rig: rig, profiles: [profileID: profile], sources: [source]))
    runner.start()
    print(
        "Mờ \(profile.name) (\(mode.name)) ở \(DMXAddress(universe: universe, channel: address)) lên màu "
            + "\(parts.map { String(Int($0)) }.joined(separator: ",")) trong \(seconds) giây. Ctrl-C để dừng (giữ khung)."
    )
    let hold = options.string("hold").flatMap(Double.init)
    let started = monotonicSeconds()
    var lastHealth = ""
    while hold.map({ monotonicSeconds() - started < seconds + $0 }) ?? true {
        Thread.sleep(forTimeInterval: 0.5)
        let health = runner.healthSummary().values.map { "\($0)" }.joined(separator: ", ")
        if health != lastHealth {
            print("Đường gửi: \(health)")
            lastHealth = health
        }
    }
    runner.stop(mode: .hold)
}

let arguments = CommandLine.arguments.dropFirst()
let options = Options(arguments.dropFirst())
switch arguments.first {
case "scan":
    do {
        let receiver = try UDPReceiver(port: ArtNetPacket.port)
        let sender = try UDPSender(interface: options.string("interface"))
        report(sender.send(ArtNetPacket.poll(), to: "255.255.255.255", port: ArtNetPacket.port))
        let deadline = Date().addingTimeInterval(options.double("seconds", 3))
        var seen = Set<String>()
        while Date() < deadline {
            guard let packet = receiver.receive(timeout: 0.2),
                let node = ArtNetPacket.parsePollReply(packet.bytes), seen.insert(node.ip).inserted
            else { continue }
            print("\(node.ip)  \(node.shortName)  \(node.longName)  cổng ra: \(node.outputPortAddresses)")
        }
        if seen.isEmpty { print("Không thấy bộ chuyển Art-Net nào trả lời.") }
    } catch let error as DMXIOError {
        fail(error.errorDescription ?? "lỗi")
    }
case "ports":
    let ports = SerialPort.candidatePorts()
    print(ports.isEmpty ? "Không thấy cổng nối tiếp nào." : ports.joined(separator: "\n"))
case "set":
    let output = Output(options)
    var slots = [UInt8](repeating: 0, count: 512)
    let value = UInt8(min(max(options.int("value", 255), 0), 255))
    for channel in channels(options.string("channel")) { slots[channel - 1] = value }
    let hold = options.string("hold").flatMap(Double.init)
    every25ms(for: hold) { _ in output.send(slots) }
case "ramp":
    let output = Output(options)
    let channel = channels(options.string("channel")).lowerBound
    let seconds = max(options.double("seconds", 10), 0.5)
    var slots = [UInt8](repeating: 0, count: 512)
    every25ms(for: nil) { elapsed in
        let phase = elapsed.truncatingRemainder(dividingBy: seconds) / seconds
        let level = phase < 0.5 ? phase * 2 : (1 - phase) * 2
        slots[channel - 1] = UInt8((level * 255).rounded())
        output.send(slots)
    }
case "chase":
    let output = Output(options)
    let range = channels("\(options.int("from", 1))-\(options.int("to", 32))")
    let step = max(options.double("step", 500), 25) / 1_000
    var slots = [UInt8](repeating: 0, count: 512)
    var current = -1
    every25ms(for: nil) { elapsed in
        let index = range.lowerBound + Int(elapsed / step) % range.count
        if index != current {
            current = index
            print("Kênh \(index)")
        }
        slots = [UInt8](repeating: 0, count: 512)
        slots[index - 1] = 255
        output.send(slots)
    }
case "listen":
    let via = options.string("via") ?? "sacn"
    let universe = options.int("universe", 1)
    do {
        let receiver =
            via == "artnet"
            ? try UDPReceiver(port: ArtNetPacket.port)
            : try UDPReceiver(port: SACNPacket.port, multicastGroups: [SACNPacket.multicastAddress(universe: universe)])
        let deadline = Date().addingTimeInterval(options.double("seconds", 10))
        var counts: [String: Int] = [:]
        while Date() < deadline {
            guard let packet = receiver.receive(timeout: 0.2) else { continue }
            counts[packet.from, default: 0] += 1
        }
        print(
            counts.isEmpty
                ? "Không có nguồn nào gửi vào."
                : counts.map { "\($0.key): \($0.value) gói" }.sorted().joined(separator: "\n"))
    } catch let error as DMXIOError {
        fail(error.errorDescription ?? "lỗi")
    }
case "jitter":
    let output = Output(options)
    let slots = [UInt8](repeating: 0, count: 512)
    let lateness = every25ms(for: max(options.double("seconds", 60), 1)) { _ in output.send(slots) }.sorted()
    guard !lateness.isEmpty else { fail("không đo được") }
    func percentile(_ p: Double) -> Double {
        lateness[min(lateness.count - 1, Int(Double(lateness.count) * p))] * 1_000
    }
    print(
        String(
            format: "Độ lệch nhịp (ms): p50 %.2f, p99 %.2f, lớn nhất %.2f, %d khung", percentile(0.5), percentile(0.99),
            (lateness.last ?? 0) * 1_000, lateness.count))
case "fade":
    runFade(options)
default:
    print(usage)
}
