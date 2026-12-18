import ControlLink
import CoreModel
import Foundation
import Network
import Testing

@testable import TrinhChieu

/// N11.3: nút MIDI và OSC vào. OSC thử vòng lặp nội bộ (gửi vào cổng của chính mình).
@Suite("Nút MIDI và OSC vào")
@MainActor
struct ControlLinkTests {
    @Test("Nguồn gốc: MIDI là nút cứng như phím; OSC, remote web thì không")
    func originKinds() {
        #expect(ControlOrigin.keyboard.isLocalHardware)
        #expect(ControlOrigin.midi(device: "nanoKONTROL").isLocalHardware)
        #expect(!ControlOrigin.osc(host: "192.168.1.20").isLocalHardware)
        #expect(!ControlOrigin.remote(deviceID: "GIA").isLocalHardware)
    }

    @Test("OSC chưa mở thư viện: hành động trả unavailable, việc không an toàn bị từ chối")
    func oscOutcomes() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let environment = AppEnvironment(settings: SettingsStore(defaults: defaults))
        #expect(environment.perform(.next, origin: .osc(host: "127.0.0.1")) == .ignored("unavailable"))
        #expect(environment.perform(.next, origin: .midi(device: "Bàn")) == .ignored("unavailable"))
    }

    @Test("Vòng lặp nội bộ: gói OSC gửi vào cổng của mình tới được hàm nhận; gói rác bị bỏ")
    func loopback() async throws {
        let port = UInt16.random(in: 40_000...49_000)
        let received = Received()
        let server = OSCServer(settings: OSCInboundSettings(enabled: true, port: port)) { message, host in
            received.add(message.address, host)
        }
        server.start()
        defer { server.stop() }
        try await Task.sleep(for: .milliseconds(300))

        let connection = NWConnection(
            host: "127.0.0.1", port: try #require(NWEndpoint.Port(rawValue: port)), using: .udp)
        connection.start(queue: .global())
        defer { connection.cancel() }
        connection.send(content: Data("rac".utf8), completion: .contentProcessed { _ in })
        let packet = try #require(OSCCodec.encode(OSCMessage("/trinhchieu/next")))
        for _ in 0..<20 where received.addresses.isEmpty {
            connection.send(content: packet, completion: .contentProcessed { _ in })
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(received.addresses.contains("/trinhchieu/next"))
        #expect(!received.addresses.contains("rac"))
    }
}

@MainActor
private final class Received {
    private(set) var addresses: [String] = []
    private(set) var hosts: [String] = []

    func add(_ address: String, _ host: String) {
        addresses.append(address)
        hosts.append(host)
    }

    @Test("N11.4: ô cổng, ô máy được phép, chữ bàn MIDI, lời báo cổng bận")
    func settingsText() {
        #expect(ControlLinkText.port("9300") == 9300)
        #expect(ControlLinkText.port(" 70000") == nil)
        #expect(ControlLinkText.port("80") == nil)
        #expect(ControlLinkText.port("abc") == nil)
        #expect(ControlLinkText.hosts("192.168.1.40, 192.168.1.41,,192.168.1.40") == ["192.168.1.40", "192.168.1.41"])
        #expect(ControlLinkText.hosts("  ").isEmpty)
        let bindings = [
            ControlBinding(.midi(MIDITrigger(.note, number: 36, channel: 0, device: "Wing")), .next),
            ControlBinding(.midi(MIDITrigger(.controlChange, number: 20, device: "wing")), .previous),
        ]
        #expect(ControlLinkText.midiDetail("Wing", bindings: bindings) == "2 nút đã gán")
        #expect(ControlLinkText.midiDetail("nanoPAD", bindings: bindings) == "Chưa gán nút")
        #expect(ControlLinkText.oscFailure("cổng bận", port: 9300).contains("9300"))
    }

    @Test("N11.4: bàn vắng còn nút gán hiện trong danh sách; nút không ghi bàn không bao giờ vắng")
    func midiDevicesList() {
        let link = ControlLinkService()
        let wing = MIDITrigger(.note, number: 36, channel: 0, device: "Wing")
        let rows = link.midiDevices(bindings: [ControlBinding(.midi(wing), .next)])
        #expect(rows.map(\.name) == ["Wing"])
        #expect(rows.first?.connected == false)
        #expect(link.isAway(wing))
        #expect(!link.isAway(MIDITrigger(.note, number: 36)))
    }
}
