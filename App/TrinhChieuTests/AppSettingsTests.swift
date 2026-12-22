import AgentLink
import ControlWeb
import CoreModel
import Foundation
import Lighting
import NodeSync
import RenderEngine
import Testing

@testable import TrinhChieu

@Suite("Cài đặt ứng dụng")
struct AppSettingsTests {
    @Test("Gán vai: mỗi vai một màn, mỗi màn một vai; màn đang giữ vai tự chuyển sang Không dùng")
    func assignKeepsRolesExclusive() {
        var settings = AppSettings()
        settings.assign(.program, toDisplay: "A", name: "LED")
        settings.assign(.stage, toDisplay: "B", name: "Bục giảng")
        #expect(settings.role(forDisplay: "A") == .program)
        #expect(settings.role(forDisplay: "B") == .stage)

        settings.assign(.program, toDisplay: "B", name: "Bục giảng")
        #expect(settings.role(forDisplay: "A") == nil)
        #expect(settings.role(forDisplay: "B") == .program)
        #expect(settings.outputAssignments.count == 1)

        settings.assign(nil, toDisplay: "B", name: "Bục giảng")
        #expect(settings.outputAssignments.isEmpty)
    }

    @Test("Mã hoá rồi giải mã giữ nguyên mọi trường")
    func roundTrip() throws {
        var settings = AppSettings(
            libraryPath: "/Volumes/NAS/TrinhChieu", audioOutputDeviceID: "BuiltInSpeakerDevice",
            defaultTranslation: "tt1925", advanceToNextItem: false, welcomeDismissed: true)
        settings.assign(.program, toDisplay: "37D8832A-2D66-02CA-B9F7-8F30A301B230", name: "LED")
        settings.outputLooks["program"] = OutputLook.BuiltIn.textCaptions.id
        settings.outputCanvases["program"] = PixelSize(width: 3840, height: 1152)
        settings.hiddenStripLooks = [OutputLook.BuiltIn.textCaptions.id]
        settings.blindZones["program"] = BlindZoneSettings(screenHeight: 3.2, hiddenHeight: 0.6)
        settings.lighting = LightingSettings(isEnabled: true, cable: .fixed("EN000001"), confirmedCables: ["EN000001"])
        settings.clipAudioPair = ChannelPair(first: 2)
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data) == settings)
    }

    @Test("Cài đặt thiếu trường (bản cũ) lấy giá trị mặc định, không mất phần đã có")
    func decodesOlderSettings() throws {
        // Bản cũ còn trường "appearance" (đã bỏ, chỉ còn giao diện tối): vẫn đọc được, trường đó bị bỏ qua.
        let json = #"{"libraryPath":"/tmp/thu-vien","outputAssignments":[],"appearance":"light"}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.libraryPath == "/tmp/thu-vien")
        #expect(settings.advanceToNextItem)
        #expect(!settings.welcomeDismissed)
        #expect(settings.outputLooks.isEmpty)
        #expect(settings.outputCanvases.isEmpty)
        #expect(settings.hiddenStripLooks.isEmpty)
        #expect(settings.blindZones.isEmpty)
        // TL.5: mảng Đèn mặc định tắt khi cài đặt cũ chưa có trường `lighting`.
        #expect(settings.lighting == LightingSettings())
        #expect(!settings.lighting.isEnabled)
        // TK.1: cài đặt cũ chưa có cặp kênh tiếng clip thì ra 1–2 như trước.
        #expect(settings.clipAudioPair == nil)
    }

    @Test("TY.1: Kết nối Claude mặc định tắt, Lên Màn LED tắt; trường hỏng chỉ phần đó về mặc định; vòng kín")
    func agentLinkDefaultsOff() throws {
        let old = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"libraryPath":"/tmp/a","agentLink":7}"#.utf8))
        #expect(old.libraryPath == "/tmp/a")
        #expect(!old.agentLink.enabled)
        #expect(!old.agentLink.groups.contains(.live))
        var settings = AppSettings()
        settings.agentLink = AgentLinkSettings(enabled: true, groups: [.read, .live], trustedClients: ["claude-ai"])
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(AppSettings.self, from: data).agentLink == settings.agentLink)
    }

    @Test("TL.5: trường lighting hỏng chỉ mảng Đèn về mặc định (tắt), các trường khác giữ nguyên")
    func malformedLightingKeepsOthers() throws {
        let json = #"{"libraryPath":"/tmp/thu-vien","lighting":"bật"}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.libraryPath == "/tmp/thu-vien")
        #expect(!settings.lighting.isEnabled)
    }

    @Test("TM.6: thiếu chế độ là Máy chủ đầy đủ, không hỏi lại; máy mới cài thì hỏi; giá trị lạ là đầy đủ")
    func appModeMigration() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"libraryPath":"/tmp/a"}"#.utf8))
        #expect(old.appMode == .full)
        #expect(old.appModeChosen)
        #expect(old.nodeMode == NodeModeSettings())
        #expect(!AppSettings().appModeChosen)
        let odd = #"{"appMode":"may-moi","appModeChosen":true,"nodeMode":{"lastAssignment":{"D1":"lạ"},"nodeID":"x"}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(odd.utf8))
        #expect(settings.appMode == .full)
        #expect(settings.nodeMode.lastAssignment.isEmpty)
        #expect(settings.nodeMode.nodeID == nil)
        var saved = AppSettings()
        saved.appMode = .node
        saved.appModeChosen = true
        saved.nodeMode = NodeModeSettings(nodeID: UUID(), lastAssignment: ["D1": .program], lastMasterName: "Máy chủ")
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
    }

    @Test("Giữ ⌥ lúc mở ứng dụng thì hiện lại màn chọn chế độ; không giữ thì theo chế độ đã lưu")
    func optionAtLaunchRechoosesMode() {
        #expect(AppLaunch.initialMode(chosen: true, saved: .node, optionHeld: false) == .node)
        #expect(AppLaunch.initialMode(chosen: true, saved: .node, optionHeld: true) == nil)
        #expect(AppLaunch.initialMode(chosen: true, saved: .full, optionHeld: true) == nil)
        #expect(AppLaunch.initialMode(chosen: false, saved: .full, optionHeld: false) == nil)
    }

    @Test("TM.5: Máy con mặc định tắt; trường hỏng chỉ phần đó về mặc định; mã máy chủ đọc lại được")
    func nodeHostDefaultsOff() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"libraryPath":"/tmp/a"}"#.utf8))
        #expect(old.nodeHost == NodeHostSettings())
        #expect(!old.nodeHost.enabled)
        let broken = #"{"libraryPath":"/tmp/a","nodeHost":{"enabled":"bật","copyWholeLibrary":true}}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(broken.utf8))
        #expect(settings.libraryPath == "/tmp/a")
        #expect(!settings.nodeHost.enabled)
        #expect(settings.nodeHost.copyWholeLibrary)
        var saved = AppSettings()
        let id = UUID()
        saved.nodeHost = NodeHostSettings(enabled: true, masterID: id)
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(again.nodeHost.masterID == id)
        #expect(again.nodeHost.enabled)
    }

    @Test("TM.7: Tiếng trên máy con mặc định tắt, Khi máy chủ thoát mặc định Giữ hình; cài đặt cũ đọc được")
    func nodeHostOptions() throws {
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"nodeHost":{"enabled":true}}"#.utf8))
        #expect(old.nodeHost.enabled)
        #expect(old.nodeHost.audioSource == .off)
        #expect(!old.nodeHost.programAudioOn)
        #expect(!old.nodeHost.blackOnExit)
        var saved = AppSettings()
        saved.nodeHost = NodeHostSettings(enabled: true, audioSource: .local, blackOnExit: true)
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(again.nodeHost.audioSource == .local)
        #expect(again.nodeHost.blackOnExit)
        let broken = #"{"nodeHost":{"nodeAudio":"có","blackOnExit":1}}"#
        let lenient = try JSONDecoder().decode(AppSettings.self, from: Data(broken.utf8))
        #expect(lenient.nodeHost.audioSource == .off)
    }

    @Test("TM.15: cài đặt cũ có nodeAudio đọc thành tự phát; trường mới vòng kín, đọc khoan dung")
    func nodeProgramAudio() throws {
        let old = try JSONDecoder().decode(NodeHostSettings.self, from: Data(#"{"nodeAudio":true}"#.utf8))
        #expect(old.audioSource == .local)
        #expect(old.programAudioPair == nil)
        let both = #"{"nodeAudio":true,"audioSource":"program"}"#
        #expect(try JSONDecoder().decode(NodeHostSettings.self, from: Data(both.utf8)).audioSource == .program)
        var saved = NodeHostSettings(enabled: true, audioSource: .program, programAudioOn: true)
        saved.audioSourceByNode = [NodeID(UUID()): .local, NodeID(UUID()): .off]
        saved.programAudioDeviceUID = "WING-USB"
        saved.programAudioPair = ChannelPair(first: 24)
        let again = try JSONDecoder().decode(NodeHostSettings.self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
        let broken = """
            {"enabled":true,"audioSource":"x","programAudioOn":3,"programAudioPair":"y","audioSourceByNode":1}
            """
        let lenient = try JSONDecoder().decode(NodeHostSettings.self, from: Data(broken.utf8))
        #expect(lenient == NodeHostSettings(enabled: true))
    }

    @Test("TM.11: vai máy dự phòng mặc định trống; vòng kín; trường hỏng hay số giây lạ thì về mặc định")
    func standbyHost() throws {
        let old = try JSONDecoder().decode(NodeHostSettings.self, from: Data(#"{"enabled":true}"#.utf8))
        #expect(old.standby == StandbyHostSettings())
        #expect(old.standby.node == nil && old.standby.autoTakeover == nil)
        var saved = NodeHostSettings(enabled: true)
        saved.standby.node = NodeID(UUID())
        saved.standby.name = "Máy dự phòng"
        saved.standby.address = "192.0.2.20"
        saved.standby.autoTakeover = 10
        saved.standby.deviceSteps = [.init(device: UUID(), command: .pjlink(.powerOn))]
        saved.standby.lastRehearsal = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let again = try JSONDecoder().decode(NodeHostSettings.self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
        let broken = #"{"enabled":true,"standby":{"node":3,"autoTakeover":7,"deviceSteps":"x","name":1}}"#
        let lenient = try JSONDecoder().decode(NodeHostSettings.self, from: Data(broken.utf8))
        #expect(lenient == NodeHostSettings(enabled: true))
    }

    @Test("TM.16: độ trễ phát theo máy con mặc định trống; vòng kín; trường hỏng thì về mặc định")
    func nodePlayout() throws {
        let old = try JSONDecoder().decode(NodeHostSettings.self, from: Data(#"{"enabled":true}"#.utf8))
        #expect(old.playoutByNode.isEmpty)
        var saved = NodeHostSettings(enabled: true)
        saved.playoutByNode = [
            NodeID(UUID()): NodePlayoutSetting(mode: .manual, delayMs: 700), NodeID(UUID()): NodePlayoutSetting(),
        ]
        let again = try JSONDecoder().decode(NodeHostSettings.self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
        let broken = #"{"enabled":true,"playoutByNode":"x"}"#
        let lenient = try JSONDecoder().decode(NodeHostSettings.self, from: Data(broken.utf8))
        #expect(lenient == NodeHostSettings(enabled: true))
    }

    @Test(
        "TM.18: Trang chờ theo máy con mặc định trống (máy con dùng ảnh cấp sẵn); vòng kín; trường hỏng thì về mặc định"
    )
    func nodeHolding() throws {
        let old = try JSONDecoder().decode(NodeHostSettings.self, from: Data(#"{"enabled":true}"#.utf8))
        #expect(old.holdingByNode.isEmpty)
        var saved = NodeHostSettings(enabled: true)
        saved.holdingByNode = [
            NodeID(UUID()): NodeHoldingPage(afterSeconds: 60), NodeID(UUID()): NodeHoldingPage.none,
        ]
        let again = try JSONDecoder().decode(NodeHostSettings.self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
        let broken = #"{"enabled":true,"holdingByNode":"x"}"#
        let lenient = try JSONDecoder().decode(NodeHostSettings.self, from: Data(broken.utf8))
        #expect(lenient == NodeHostSettings(enabled: true))
    }

    @Test("TM.17: Hình gửi đi theo máy con mặc định trống (Tự động); vòng kín; trường hỏng thì về mặc định")
    func nodePictureRate() throws {
        let old = try JSONDecoder().decode(NodeHostSettings.self, from: Data(#"{"enabled":true}"#.utf8))
        #expect(old.pictureRateByNode.isEmpty)
        var saved = NodeHostSettings(enabled: true)
        saved.pictureRateByNode = [NodeID(UUID()): .max4, NodeID(UUID()): .automatic]
        let again = try JSONDecoder().decode(NodeHostSettings.self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
        let broken = #"{"enabled":true,"pictureRateByNode":"x"}"#
        let lenient = try JSONDecoder().decode(NodeHostSettings.self, from: Data(broken.utf8))
        #expect(lenient == NodeHostSettings(enabled: true))
    }

    @Test("TM.14: nối từ xa qua VPN mặc định tắt; vòng kín; dải hỏng bị bỏ, trường hỏng là tắt")
    func nodeHostRemoteAccess() throws {
        func decode(_ json: String) throws -> NodeHostSettings {
            try JSONDecoder().decode(NodeHostSettings.self, from: Data(json.utf8))
        }
        #expect(NodeHostSettings().remoteAccess == .off)
        #expect(try decode(#"{"enabled":true}"#).remoteAccess == .off)
        #expect(try decode(#"{"enabled":true,"remoteAccess":7}"#).remoteAccess == .off)
        #expect(try decode(#"{"enabled":true,"remoteAccess":7}"#).enabled)
        guard case .success(let ranges) = RemoteAccess.parse("100.64.0.0/24, 10.8.0.0/24") else {
            Issue.record("Dải ví dụ phải đọc được")
            return
        }
        var saved = NodeHostSettings(enabled: true)
        saved.remoteAccess = RemoteAccess(enabled: true, ranges: ranges)
        let again = try JSONDecoder().decode(NodeHostSettings.self, from: JSONEncoder().encode(saved))
        #expect(again == saved)
        #expect(again.remoteAccess.ranges.count == 2)
    }

    @Test("Máy con: địa chỉ máy chủ nhập tay lưu trong cài đặt; cài đặt cũ thiếu trường thì theo khoá UserDefaults cũ")
    func nodeModeMasterAddress() throws {
        var saved = AppSettings()
        saved.nodeMode = NodeModeSettings(masterAddress: "192.0.2.10:8717", standbyFolder: "/Volumes/Phu/Ban sao")
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(again.nodeMode.masterAddress == "192.0.2.10:8717")
        saved.nodeMode.masterAddress = ""
        let cleared = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(cleared.nodeMode.masterAddress.isEmpty)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"nodeMode":{"nodeID":7}}"#.utf8))
        #expect(old.nodeMode.masterAddress == NodeModeSettings.legacyMasterAddress)
    }

    @Test("TM.15: thiết bị phát của máy con lưu trong cài đặt; cài đặt cũ thiếu trường là loa mặc định")
    func nodeModeAudioDevice() throws {
        var saved = AppSettings()
        saved.nodeMode.programAudioDeviceUID = "LOA-PHONG-PHU"
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(again.nodeMode.programAudioDeviceUID == "LOA-PHONG-PHU")
        let old = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"nodeMode":{"programAudioDeviceUID":7,"shareCameras":true}}"#.utf8))
        #expect(old.nodeMode.programAudioDeviceUID == nil)
        #expect(old.nodeMode.shareCameras)
    }

    @Test("TM.14m: đổi tiếng cho máy con mới ghép không đụng lựa chọn đang dùng của máy đã ghép")
    func nodeAudioDefaultFreezes() {
        let first = NodeID(UUID())
        let second = NodeID(UUID())
        var settings = NodeHostSettings(audioSource: .local)
        settings.audioSourceByNode[second] = .program
        settings.audioSourceByNode = settings.audioSources(frozenFor: [first, second])
        settings.audioSource = .off
        #expect(settings.audioSource(for: first) == .local)
        #expect(settings.audioSource(for: second) == .program)
        #expect(settings.audioSource(for: NodeID(UUID())) == .off)
    }

    @Test("TM.9: Zoom và camera trên máy con lưu trong cài đặt; cài đặt cũ thiếu trường thì theo khoá UserDefaults cũ")
    func nodeHostRelayInputs() throws {
        var saved = AppSettings()
        saved.nodeHost = NodeHostSettings(enabled: true, relayInputs: false)
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(!again.nodeHost.relayInputs)
        saved.nodeHost.relayInputs = true
        let on = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(on.nodeHost.relayInputs)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"nodeHost":{"enabled":true}}"#.utf8))
        #expect(old.nodeHost.relayInputs == NodeHostSettings.legacyRelayInputs)
    }

    @Test("TM.7b: Đổi đồng khung mặc định tắt, lưu trong cài đặt; cài đặt cũ thiếu trường hay hỏng là tắt")
    func nodeHostFrameSync() throws {
        #expect(!NodeHostSettings().frameSync)
        var saved = AppSettings()
        saved.nodeHost = NodeHostSettings(enabled: true, frameSync: true)
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(saved))
        #expect(again.nodeHost.frameSync)
        #expect(again.nodeHost.enabled)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"nodeHost":{"enabled":true}}"#.utf8))
        #expect(!old.nodeHost.frameSync)
        let broken = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"nodeHost":{"enabled":true,"frameSync":"có"}}"#.utf8))
        #expect(!broken.nodeHost.frameSync)
        #expect(broken.nodeHost.enabled)
    }

    @Test("Phần khuất (TB.4): mặc định đầu ra chính 0,5 m trên màn 3 m, cửa sổ phát không khuất; số lạ không khuất")
    func blindZoneDefaults() throws {
        #expect(BlindZoneSettings.defaults(for: .program).viewingArea == .hallLED)
        #expect(BlindZoneSettings.defaults(for: .broadcast).viewingArea == .full)
        #expect(BlindZoneSettings(screenHeight: 0, hiddenHeight: 0.5).viewingArea == .full)
        #expect(BlindZoneSettings(screenHeight: .nan, hiddenHeight: 0.5).viewingArea == .full)
        #expect(BlindZoneSettings(screenHeight: 3, hiddenHeight: 9).viewingArea.bottomInset == 0.5)
        let json = #"{"screenHeight":"ba mét"}"#
        let zone = try JSONDecoder().decode(BlindZoneSettings.self, from: Data(json.utf8))
        #expect(zone == BlindZoneSettings(screenHeight: 3, hiddenHeight: 0))
    }

    @Test("Một trường sai kiểu chỉ trường đó về mặc định, không mất các trường khác")
    func malformedFieldKeepsOthers() throws {
        let json =
            #"{"libraryPath":"/tmp/thu-vien","advanceToNextItem":"có","appearance":"xanh","#
            + #""outputAssignments":[{"displayUUID":"A","role":"program","displayName":"LED"}]}"#
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.libraryPath == "/tmp/thu-vien")
        #expect(settings.advanceToNextItem)
        #expect(settings.role(forDisplay: "A") == .program)
    }

    @Test("SettingsStore ghi vào khoá app.settings.v1 và đọc lại được")
    @MainActor func storePersists() throws {
        let suite = "app.trinhchieu.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)
        store.value.assign(.stage, toDisplay: "B", name: "Bục giảng")
        #expect(defaults.data(forKey: "app.settings.v1") != nil)
        let reopened = SettingsStore(defaults: defaults)
        #expect(reopened.value.role(forDisplay: "B") == .stage)
    }

    @Test("Mã bản dịch lấy từ tên tệp: bỏ dấu, chữ thường, gạch nối")
    func translationCode() {
        #expect(AppEnvironment.translationCode(from: "Bản Truyền Thống 1925") == "ban-truyen-thong-1925")
        #expect(AppEnvironment.translationCode(from: "Đức Chúa Trời") == "duc-chua-troi")
        #expect(AppEnvironment.translationCode(from: "***") == "ban-dich")
    }
}
