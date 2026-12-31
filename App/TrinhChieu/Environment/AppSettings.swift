import AgentLink
import ControlLink
import ControlWeb
import CoreGraphics
import CoreModel
import Foundation
import LibraryStore
import Lighting
import NodeSync
import Observation
import RenderEngine

/// Vai một màn được gán, nhận diện màn bằng UUID của `CGDisplayCreateUUIDFromDisplayID`: cắm lại hay đổi thứ tự cắm
/// thì vẫn đúng màn.
struct OutputAssignment: Codable, Equatable, Hashable, Sendable {
    var displayUUID: String
    var role: OutputRole
    /// Tên màn lúc gán, để báo "Màn ... đã bị rút ra" khi màn vắng mặt.
    var displayName: String
    /// Kéo góc và mặt nạ của màn này (N8.2). Thuộc về màn ở địa điểm này nên lưu theo máy, theo UUID màn; cài đặt cũ
    /// không có khoá này: không kéo góc.
    var warp: OutputWarp? = nil
}

/// Toàn bộ cài đặt của ứng dụng, lưu một khoá `app.settings.v1` trong `UserDefaults`.
///
/// Đọc khoan dung: trường thiếu (cài đặt từ bản cũ) lấy giá trị mặc định, nên thêm trường mới không làm mất cài đặt cũ.
struct AppSettings: Codable, Equatable, Sendable {
    /// Thư mục thư viện. `nil` là mặc định `~/Documents/TrinhChieu`.
    var libraryPath: String?
    var outputAssignments: [OutputAssignment]
    /// `uniqueID` của thiết bị Core Audio cho âm thanh media; `nil` theo hệ thống.
    var audioOutputDeviceID: String?
    /// Cặp kênh cho tiếng clip, video và lớp Âm thanh trên thiết bị nhiều kênh (TK.1); `nil` là kênh 1–2 như trước.
    var clipAudioPair: ChannelPair?
    /// Mã bản dịch Kinh Thánh mặc định.
    var defaultTranslation: String?
    /// Mã bản dịch thứ hai khi chiếu Kinh Thánh song ngữ (ví dụ `kjv`), hiện dưới bản đang chiếu; `nil` là một bản.
    var bilingualTranslation: String?
    /// Mẫu chữ đã lưu (kiểu chữ có tên), áp cho ô chữ bằng một lần bấm. Lưu trên máy này.
    var textTemplates: [TextTemplate]
    /// Mẫu chữ khi chiếu (mẫu `design/theme-edit.html` trạng thái `live*`): một Mẫu chữ áp cho ô lời chính của mọi
    /// trang đang chiếu. `nil` là "Theo từng bài". Giữ tới khi bạn đổi lại.
    var liveTextChoice: LiveTextChoice?
    /// Hiệu ứng chữ ghi đè cả buổi (TE.1, mẫu `design/text-motion.html`): "Theo mẫu", "Tắt" hay một kiểu cho mọi
    /// trang. Lưu trên máy này, giữ tới khi bạn đổi lại.
    var liveTextMotion: TextMotionChoice
    /// "Bấm nhanh thì bỏ hiệu ứng" (Cài đặt › Trực tiếp, TE.1): giây giữa hai lần đổi trang; 0 là không bao giờ bỏ.
    var textMotionBurst: Double
    /// "Hiệu ứng trên hình gửi Zoom" (Cài đặt › Trực tiếp, TE.1): `true` giống LED, `false` chỉ Mờ chéo.
    var broadcastTextMotion: Bool
    /// "Gửi cả nguồn vào lên Zoom" (Phuoc 2026-12-23): nguồn ở lớp Zoom của LED cũng lên hình gửi Zoom, trừ hình Zoom
    /// và cửa sổ phần mềm họp. Mặc định tắt.
    var broadcastSendInputs: Bool
    /// Hết trang thì sang mục kế (`ShowSettings.advanceToNextItem`).
    var advanceToNextItem: Bool
    /// Bạn đã đóng màn chào.
    var welcomeDismissed: Bool
    /// Mục mở từ Bảng lệnh gần đây, mới nhất trước (tối đa 5).
    var paletteRecents: [PaletteItem]
    /// Số lần chạy mỗi lệnh từ Bảng lệnh, theo `PaletteCommandID.rawValue`.
    var paletteCommandUsage: [String: Int]
    /// Cảnh đầu ra đã chọn cho từng đầu ra, theo `OutputTarget.rawValue` (TB.1). Thiếu khoá là "Toàn màn".
    var outputLooks: [String: UUID]
    /// Khung vẽ bạn nhập cho từng đầu ra, theo `OutputTarget.rawValue`. Thiếu khoá là theo màn đang gắn.
    var outputCanvases: [String: PixelSize]
    /// Cửa sổ phát cho Zoom và phần mềm họp (TZ.1).
    var broadcastWindow: BroadcastWindowSettings
    /// Nguồn Zoom: vùng cắt, cửa sổ đã chọn (TZ.3).
    var zoomSource: ZoomSourceSettings
    /// Nguồn bắt hình của máy này (TZ.4): cửa sổ, ứng dụng, màn hình. Không đi theo thư viện.
    var inputSources: InputSourceList
    /// Cảnh bạn bỏ tick ở dải Cảnh của chế độ Trực tiếp. Lưu cảnh ẩn (không lưu cảnh hiện) để cảnh mới tạo tự hiện.
    var hiddenStripLooks: Set<UUID>
    /// Cảnh dựng sẵn bạn đã xoá (Phuoc 2026-12-29 "Cho phép xóa các cảnh dựng sẵn"): không hiện ở danh sách chọn Cảnh
    /// nào nữa, khôi phục được ở menu "Chọn cảnh". Lõi vẫn dựng được cảnh này, để trang, mục đã gắn không hỏng khi chiếu.
    var removedBuiltInLooks: Set<UUID>
    /// Chiều cao màn và phần khuất phía dưới của từng đầu ra, theo `OutputTarget.rawValue` (TB.4). Thiếu khoá là mặc
    /// định của đầu ra (``BlindZoneSettings/defaults(for:)``).
    var blindZones: [String: BlindZoneSettings]
    /// Nút LIVE (T1.25, đặc tả gọi `outputs.mainAttached`): Đầu ra chính đang gắn lên màn LED. Tắt là bạn chủ ý gỡ:
    /// cửa sổ đầu ra chính đóng, các lớp và bản xem trước vẫn chạy; cắm lại màn không tự gắn. Không vào `ShowState`.
    var mainOutputAttached: Bool
    /// Khi Live tắt: giữ một cửa sổ đen không viền trên màn LED thay vì nhả màn cho macOS. Mặc định tắt (Phuoc
    /// 2026-12-23: "Bấm off Live thì trả lại màn hình extend trống để show cửa sổ khác"). Khoá mới thay khoá cũ
    /// `blackWhenLiveOff` (mặc định bật): máy đã lưu khoá cũ cũng về nhả màn một lần, khoá cũ bỏ qua.
    var holdBlackWhenLiveOff: Bool
    /// Phím tắt bạn đã đổi so với mặc định (giai đoạn 5, K2); `nil` là bảng mặc định. Theo máy vì bàn phím gắn với
    /// máy. Hỏng thì trường này về `nil`, Hệ thống dùng phím mặc định.
    var keyBindings: KeyBindingSet?
    /// Điều khiển từ xa bằng trang web (giai đoạn 5, X5): bật tắt và quyền mặc định. Thiết bị đã ghép ở Keychain.
    var remoteWeb: RemoteWebSettings
    /// Cảnh Màn LED khi bật Zoom (Phuoc 2026-12-16 chọn A). `nil`: bật Zoom không đổi Cảnh.
    var zoomLookID: UUID?
    /// Màn chắn (TR.3): giữ hình trên màn đầu ra và tự mở lại khi Hệ thống dừng đột ngột. Mặc định bật; tắt là đường
    /// lùi nếu Màn chắn trục trặc giữa buổi nhóm.
    var curtainEnabled: Bool
    /// Làm mờ, tối Nền và Trang chiếu dưới khung Zoom khi Zoom đang trên Màn LED (Phuoc 2026-12-16). Mặc định bật.
    var zoomBackdrop: Bool
    /// Trang phụ đề trên điện thoại (TP.7 PR 2): bật tắt và số người xem tối đa.
    var captionPage: CaptionPageSettings
    /// Mảng Đèn (TL.5): công tắc "Dùng điều khiển đèn" (mặc định tắt), dây USB-DMX, cách thoát. Theo máy: máy soạn bài
    /// mở cùng thư viện không tự gửi đèn.
    var lighting: LightingSettings
    /// Ghi hình (TG.1): ghi đầu ra nào, thư mục, chất lượng, tiếng. Thư mục là đường dẫn của máy này.
    var recording: RecordingSettings
    /// Máy chủ của Máy con (TM.5): bật tắt (mặc định tắt), chép cả thư viện, mã máy chủ. Máy con đã ghép ở Keychain.
    /// Theo máy, không ra `.tccfg`.
    var nodeHost: NodeHostSettings
    /// Chế độ của máy này (TM.6): Dùng đầy đủ (mặc định) hay Chế độ máy con. Thiếu trường (cài đặt từ bản cũ) là đầy đủ.
    /// Đổi chế độ có hiệu lực ở lần mở kế tiếp (Hệ thống tự thoát và mở lại).
    var appMode: AppMode
    /// Đã chọn chế độ ở màn chào "Máy này dùng để làm gì?". Máy mới cài là `false` (hiện màn chào); cài đặt từ bản cũ
    /// thiếu trường này là `true` (máy đang dùng đầy đủ, không hỏi lại).
    var appModeChosen: Bool
    /// Chế độ máy con (TM.6): mã máy con, vai lần cuối của từng màn. Mã thiết bị ở Keychain, không ở đây.
    var nodeMode: NodeModeSettings
    /// Nhận lệnh OSC (N11.4, Cài đặt › Thiết bị): mặc định tắt, cổng 9300, máy được phép.
    var oscInbound: OSCInboundSettings
    /// Thiết bị ngoài nhận lệnh (N11.5, Cài đặt › Thiết bị): lưu theo máy, đi theo `.tccfg`; mật khẩu PJLink ở Keychain.
    var externalDevices: [ExternalDevice]
    /// Kiểu đếm ngược trên LED và kiểu của từng khe Đồng hồ (TB.5): lưu theo máy, đi theo `.tccfg`.
    var countdown: CountdownStyleLibrary
    /// Kiểu Dải Zoom dưới LED (TB.6): Trôi/Tĩnh, tốc độ, cỡ khung, tràn xuống phần khuất. Lưu theo máy, đi theo `.tccfg`.
    var zoomRibbon: ZoomRibbonStyle
    /// Vị trí trực tiếp của khối Zoom và phụ đề trên Màn LED, theo từng Cảnh (TB.8). Lưu theo máy, đi theo `.tccfg`.
    var livePlacements: LivePlacements
    /// Cần gạt MIDI gán cho một mức (TL.13 mục 5): cần tổng Đèn, fader executor grandMA2. Tối đa 16, một CC một việc.
    var midiFaders: [MIDIFaderBinding]
    /// Đèn trên nút bàn MIDI theo Cảnh đèn (TL.13 mục 6), mặc định tắt.
    var midiPadFeedback: MIDIPadFeedbackSettings
    /// Chia sẻ hình qua Syphon (TX.1): công tắc (mặc định tắt) và tối đa 2 Hình chia sẻ. Theo máy, không ra `.tccfg`.
    var sharedOutputs: SharedOutputSettings
    /// Kết nối Claude (TY.1, Cài đặt › Claude): công tắc (mặc định tắt), nhóm quyền, khách "Luôn cho phép". Theo máy,
    /// không ra `.tccfg`: máy khác phải tự bật.
    var agentLink: AgentLinkSettings

    /// Bảng phím đang có hiệu lực: mặc định cộng phần bạn đã đổi.
    var effectiveKeyBindings: [ControlBinding] {
        keyBindings?.effective() ?? KeyBindingDefaults.table
    }

    init(
        libraryPath: String? = nil, outputAssignments: [OutputAssignment] = [], audioOutputDeviceID: String? = nil,
        defaultTranslation: String? = nil, advanceToNextItem: Bool = true, welcomeDismissed: Bool = false,
        paletteRecents: [PaletteItem] = [], paletteCommandUsage: [String: Int] = [:],
        outputLooks: [String: UUID] = [:], outputCanvases: [String: PixelSize] = [:],
        broadcastWindow: BroadcastWindowSettings = BroadcastWindowSettings(),
        zoomSource: ZoomSourceSettings = ZoomSourceSettings()
    ) {
        self.libraryPath = libraryPath
        self.outputAssignments = outputAssignments
        self.audioOutputDeviceID = audioOutputDeviceID
        self.defaultTranslation = defaultTranslation
        self.advanceToNextItem = advanceToNextItem
        self.welcomeDismissed = welcomeDismissed
        self.paletteRecents = paletteRecents
        self.paletteCommandUsage = paletteCommandUsage
        self.outputLooks = outputLooks
        self.outputCanvases = outputCanvases
        self.broadcastWindow = broadcastWindow
        self.zoomSource = zoomSource
        self.inputSources = InputSourceList()
        self.bilingualTranslation = nil
        self.textTemplates = []
        self.liveTextChoice = nil
        self.liveTextMotion = .theme
        self.textMotionBurst = TextMotionBurst.defaultThreshold
        self.broadcastTextMotion = true
        self.broadcastSendInputs = false
        self.hiddenStripLooks = []
        self.removedBuiltInLooks = []
        self.blindZones = [:]
        self.mainOutputAttached = true
        self.holdBlackWhenLiveOff = false
        self.keyBindings = nil
        self.remoteWeb = RemoteWebSettings()
        self.zoomLookID = nil
        self.curtainEnabled = true
        self.zoomBackdrop = true
        self.captionPage = CaptionPageSettings()
        self.lighting = LightingSettings()
        self.recording = RecordingSettings()
        self.nodeHost = NodeHostSettings()
        self.appMode = .full
        self.appModeChosen = false
        self.nodeMode = NodeModeSettings()
        self.oscInbound = OSCInboundSettings()
        self.externalDevices = []
        self.countdown = CountdownStyleLibrary()
        self.zoomRibbon = ZoomRibbonStyle()
        self.livePlacements = LivePlacements()
        self.midiFaders = []
        self.midiPadFeedback = MIDIPadFeedbackSettings()
        self.sharedOutputs = SharedOutputSettings()
        self.agentLink = .off
        self.clipAudioPair = nil
    }

    /// Mỗi trường đọc riêng: một trường hỏng hoặc sai kiểu chỉ trường đó về mặc định, các trường khác giữ nguyên.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        func field<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        libraryPath = field(.libraryPath, defaults.libraryPath)
        outputAssignments = field(.outputAssignments, defaults.outputAssignments)
        audioOutputDeviceID = field(.audioOutputDeviceID, defaults.audioOutputDeviceID)
        defaultTranslation = field(.defaultTranslation, defaults.defaultTranslation)
        advanceToNextItem = field(.advanceToNextItem, defaults.advanceToNextItem)
        welcomeDismissed = field(.welcomeDismissed, defaults.welcomeDismissed)
        paletteRecents = Array(field(.paletteRecents, defaults.paletteRecents).prefix(PaletteHistory.recentLimit))
        paletteCommandUsage = field(.paletteCommandUsage, defaults.paletteCommandUsage)
        outputLooks = field(.outputLooks, defaults.outputLooks)
        outputCanvases = field(.outputCanvases, defaults.outputCanvases)
        broadcastWindow = field(.broadcastWindow, defaults.broadcastWindow)
        zoomSource = field(.zoomSource, defaults.zoomSource)
        inputSources = field(.inputSources, defaults.inputSources)
        bilingualTranslation = field(.bilingualTranslation, defaults.bilingualTranslation)
        textTemplates = field(.textTemplates, defaults.textTemplates)
        liveTextChoice = field(.liveTextChoice, defaults.liveTextChoice)
        liveTextMotion = field(.liveTextMotion, defaults.liveTextMotion)
        textMotionBurst = field(.textMotionBurst, defaults.textMotionBurst)
        broadcastTextMotion = field(.broadcastTextMotion, defaults.broadcastTextMotion)
        broadcastSendInputs = field(.broadcastSendInputs, defaults.broadcastSendInputs)
        hiddenStripLooks = field(.hiddenStripLooks, defaults.hiddenStripLooks)
        removedBuiltInLooks = field(.removedBuiltInLooks, defaults.removedBuiltInLooks)
        blindZones = field(.blindZones, defaults.blindZones)
        mainOutputAttached = field(.mainOutputAttached, defaults.mainOutputAttached)
        holdBlackWhenLiveOff = field(.holdBlackWhenLiveOff, defaults.holdBlackWhenLiveOff)
        keyBindings = field(.keyBindings, defaults.keyBindings)
        remoteWeb = field(.remoteWeb, defaults.remoteWeb)
        zoomLookID = field(.zoomLookID, defaults.zoomLookID)
        curtainEnabled = field(.curtainEnabled, defaults.curtainEnabled)
        zoomBackdrop = field(.zoomBackdrop, defaults.zoomBackdrop)
        captionPage = field(.captionPage, defaults.captionPage)
        lighting = field(.lighting, defaults.lighting)
        recording = field(.recording, defaults.recording)
        nodeHost = field(.nodeHost, defaults.nodeHost)
        // Thiếu hay hỏng là Máy chủ (Dùng đầy đủ): bản cũ chưa có chế độ máy con.
        appMode = field(.appMode, AppMode.full)
        appModeChosen = field(.appModeChosen, true)
        nodeMode = field(.nodeMode, defaults.nodeMode)
        oscInbound = field(.oscInbound, defaults.oscInbound)
        countdown = field(.countdown, defaults.countdown)
        zoomRibbon = field(.zoomRibbon, defaults.zoomRibbon)
        livePlacements = field(.livePlacements, defaults.livePlacements)
        sharedOutputs = field(.sharedOutputs, defaults.sharedOutputs)
        agentLink = field(.agentLink, defaults.agentLink)
        clipAudioPair = field(.clipAudioPair, defaults.clipAudioPair)
        midiPadFeedback = field(.midiPadFeedback, defaults.midiPadFeedback)
        // Khoan dung từng cần: một mục hỏng chỉ mất mục đó.
        midiFaders = MIDIFaderBinding.normalized(
            ((try? container.decodeIfPresent(LossyList<MIDIFaderBinding>.self, forKey: .midiFaders)) ?? nil)?.items
                ?? [])
        // Khoan dung từng mục: một thiết bị hỏng hay loại lạ chỉ mất mục đó.
        externalDevices =
            ((try? container.decodeIfPresent(LossyDeviceList.self, forKey: .externalDevices)) ?? nil)?.devices ?? []
    }

    /// Thư mục thư viện mặc định.
    static var defaultLibraryURL: URL {
        let documents =
            FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents")
        return documents.appendingPathComponent("TrinhChieu", isDirectory: true)
    }

    var libraryURL: URL {
        libraryPath.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Self.defaultLibraryURL
    }

    /// Vai đang gán cho một màn.
    func role(forDisplay uuid: String) -> OutputRole? {
        outputAssignments.first { $0.displayUUID == uuid }?.role
    }

    /// Gán `role` cho màn `uuid` (`nil` là "Không dùng"). Mỗi vai chỉ một màn, mỗi màn chỉ một vai: màn đang giữ vai
    /// đó tự chuyển sang "Không dùng".
    mutating func assign(_ role: OutputRole?, toDisplay uuid: String, name: String) {
        // Kéo góc đi theo màn, không theo vai: đổi vai của màn vẫn giữ.
        let warp = outputAssignments.first { $0.displayUUID == uuid }?.warp
        outputAssignments.removeAll { $0.displayUUID == uuid || (role != nil && $0.role == role) }
        if let role {
            outputAssignments.append(OutputAssignment(displayUUID: uuid, role: role, displayName: name, warp: warp))
            outputAssignments.sort { $0.role.sortOrder < $1.role.sortOrder }
        }
    }
}

extension OutputRole {
    /// Đầu ra chính trước, màn hình nhắc sau.
    var sortOrder: Int {
        switch self {
        case .program: return 0
        case .stage: return 1
        case .broadcast: return 2
        }
    }
}

/// Cài đặt > Từ xa (giai đoạn 5, X5). Mặc định tắt: remote chỉ chạy khi bạn bật. Đọc khoan dung.
struct RemoteWebSettings: Codable, Equatable, Sendable {
    /// "Cho điện thoại điều khiển".
    var enabled = false
    /// Quyền chọn sẵn trong hộp Ghép cho thiết bị mới.
    var defaultRole: RemoteRole = .advance

    init(enabled: Bool = false, defaultRole: RemoteRole = .advance) {
        self.enabled = enabled
        self.defaultRole = defaultRole
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = ((try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? false
        defaultRole = ((try? container.decodeIfPresent(RemoteRole.self, forKey: .defaultRole)) ?? nil) ?? .advance
    }
}

/// Trang phụ đề trên điện thoại (TP.7 PR 2). Đọc khoan dung: trường thiếu hay hỏng về mặc định; số người xem kẹp
/// trong `CaptionBroadcastHub.Limits.viewerRange`.
struct CaptionPageSettings: Codable, Equatable, Sendable {
    /// "Phụ đề lên điện thoại".
    var enabled = false
    var maxViewers = 300

    init(enabled: Bool = false, maxViewers: Int = 300) {
        self.enabled = enabled
        self.maxViewers = Self.clamp(maxViewers)
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = ((try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? false
        maxViewers = Self.clamp(((try? container.decodeIfPresent(Int.self, forKey: .maxViewers)) ?? nil) ?? 300)
    }

    static func clamp(_ value: Int) -> Int {
        min(max(value, 50), 1_000)
    }
}

/// Vai Máy dự phòng, phía máy chính (TM.11 mục 9). Đọc khoan dung.
struct StandbyHostSettings: Codable, Equatable, Sendable {
    /// Một "Lệnh thiết bị khi nhận quyền": gửi tới thiết bị ngoài (N11) ngay khi máy dự phòng nhận điều khiển, theo thứ tự
    /// mảng.
    typealias DeviceStep = StandbyDeviceStep

    /// Máy con nào là máy dự phòng; tối đa một, `nil` là chưa có.
    var node: NodeID?
    /// Tên và địa chỉ (không kèm cổng) lần cuối thấy, để dò và hỏi lúc mở ứng dụng, khi chưa nối ai.
    var name: String?
    var address: String?
    /// "Tự nhận sau" 5, 10, 30 giây; `nil` là Tắt (mặc định).
    var autoTakeover: Int?
    var deviceSteps: [DeviceStep] = []
    /// Lần cuối chuyển quyền có chủ ý thành công.
    var lastRehearsal: Date?

    init() {}

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        node = (try? container.decodeIfPresent(NodeID.self, forKey: .node)) ?? nil
        name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? nil
        address = (try? container.decodeIfPresent(String.self, forKey: .address)) ?? nil
        let seconds = (try? container.decodeIfPresent(Int.self, forKey: .autoTakeover)) ?? nil
        autoTakeover = StandbyNotice(autoTakeover: seconds).autoTakeover
        deviceSteps = ((try? container.decodeIfPresent([DeviceStep].self, forKey: .deviceSteps)) ?? nil) ?? []
        lastRehearsal = (try? container.decodeIfPresent(Date.self, forKey: .lastRehearsal)) ?? nil
    }
}

/// Cài đặt › Máy con (TM.5). Mặc định tắt: không mở đường `/node/`, không quảng bá Bonjour. Đọc khoan dung.
struct NodeHostSettings: Codable, Equatable, Sendable {
    /// "Cho máy con nhận cảnh".
    var enabled = false
    /// "Chép cả thư viện media" thay vì chỉ media của chương trình, Bảng bấm nhanh và cảnh đang lên màn.
    var copyWholeLibrary = false
    /// Mã máy chủ (máy con nhận ra đúng máy chủ đã ghép); tạo lần đầu bật, giữ mãi.
    var masterID: UUID?
    /// "Tiếng trên máy con" (TM.7, ba lựa chọn từ TM.15): mặc định tắt để tiếng không vọng giữa các phòng. Cài đặt cũ có
    /// `nodeAudio` bật thì đọc thành ``NodeAudioSource/local``.
    var audioSource = NodeAudioSource.off
    /// Lựa chọn riêng của từng máy con (TM.15); không có thì theo ``audioSource``, lựa chọn
    /// của máy con mới ghép (mẫu TM.14m).
    var audioSourceByNode: [NodeID: NodeAudioSource] = [:]
    /// "Gửi tiếng chương trình" (TM.15): mặc định tắt; tắt thì máy chủ không thu, không nén, không gửi gì.
    var programAudioOn = false
    /// Thiết bị thu tiếng chương trình (UID); `nil` là theo "Tiếng gửi lên Zoom".
    var programAudioDeviceUID: String?
    /// Cặp kênh thu tiếng chương trình; `nil` là theo "Tiếng gửi lên Zoom".
    var programAudioPair: ChannelPair?
    /// "Khi máy chủ thoát" (TM.7): `true` là Về đen; mặc định Giữ hình.
    var blackOnExit = false
    /// "Zoom và camera trên máy con" (TM.9): chuyển tiếp Nguồn vào sang máy con; mặc định bật. Cài đặt cũ chưa có
    /// trường này thì đọc khoá `UserDefaults` ``legacyRelayInputsKey`` (trước khi có công tắc trên giao diện).
    var relayInputs = true
    /// "Đổi đồng khung" (TM.7b): khi có máy con đang nối, mọi màn (cả màn của máy chủ) đổi trang cùng một khung hình,
    /// trang lên chậm hơn khoảng 0,1 giây. Mặc định tắt; cài đặt cũ thiếu trường là tắt.
    var frameSync = false
    /// "Độ trễ phát" của từng máy con đường xa (TM.16): tự chỉnh hay chỉnh tay, và mức mili giây. Không có thì tự chỉnh.
    /// Máy con mạng nội bộ không dùng.
    var playoutByNode: [NodeID: NodePlayoutSetting] = [:]
    /// "Trang chờ" của từng máy con đường xa (TM.18, mẫu TM.18m); không có thì mặc định ``NodeHoldingPage/builtIn``: ảnh cấp
    /// sẵn, sau 30 giây. Máy con mạng nội bộ không dùng.
    var holdingByNode: [NodeID: NodeHoldingPage] = [:]
    /// "Hình gửi đi" của từng máy con đường xa (TM.17, mẫu TM.18m): trần tốc độ; không có thì Tự động. Máy con mạng nội
    /// bộ không dùng.
    var pictureRateByNode: [NodeID: NodeFarRateSetting] = [:]
    /// "Cho nối từ xa qua VPN" (TM.14): công tắc và dải địa chỉ VPN được nối tới đường máy con; mặc định tắt, dải hỏng thì
    /// bỏ dải đó. Ô nhập để trống là tắt (mẫu TM.14m). Nơi dùng đọc ``effectiveRemoteAccess``.
    var remoteAccess = RemoteAccess.off
    /// Máy dự phòng (TM.11): mặc định không có.
    var standby = StandbyHostSettings()

    /// Khoá `UserDefaults` để thử khi chưa có giao diện: các dải CIDR cách nhau dấu phẩy. Có khoá thì một mình nó quyết
    /// định; rỗng hay có dải sai là **tắt**.
    static let remoteRangesKey = "TCNodeRemoteRanges"

    /// Giá trị của ``remoteRangesKey``; giá trị không phải chữ đọc là rỗng (tắt).
    static var remoteRangesTestField: String? {
        UserDefaults.standard.object(forKey: remoteRangesKey).map { $0 as? String ?? "" }
    }

    /// Khoá `UserDefaults` để thử khi chưa có giao diện: độ trễ phát (mili giây, 0 đến 3000) cho mọi máy con đường xa,
    /// thắng ``playoutByNode``. Vắng hay không phải số: theo cài đặt từng máy con.
    static let playoutTestKey = "TCNodePlayoutMs"

    static var playoutTestDelayMs: Int? {
        NodePlayoutPlanner.testDelay(UserDefaults.standard.object(forKey: playoutTestKey))
    }

    /// Khoá `UserDefaults` để thử TM.17: trần tốc độ hình gửi tới mọi máy con đường xa (Mb/s, ví dụ 2.5), thắng
    /// ``pictureRateByNode``. Vắng hay không phải số dương: theo cài đặt từng máy con.
    static let farMaxMbpsKey = "TCNodeFarMaxMbps"

    static var farRateTestCeiling: Double? {
        NodeFarRateSetting.testCeiling(UserDefaults.standard.object(forKey: farMaxMbpsKey))
    }

    /// Khoá `UserDefaults` dự phòng cho Trang chờ của mọi phòng phụ (TM.18), thắng ``holdingByNode``: mã media hay tên tệp
    /// gốc trong thư viện. Không tìm thấy là ảnh cấp sẵn; vắng cả hai khoá thì theo cài đặt từng máy con.
    static let holdingMediaKey = "TCNodeStandbyMedia"
    /// Số giây mất liên lạc trước khi hiện Trang chờ (10 đến 120, vắng là 30, 0 là không bao giờ).
    static let holdingSecondsKey = "TCNodeStandbyAfter"

    static var holdingTestMedia: String? {
        UserDefaults.standard.string(forKey: holdingMediaKey)
    }

    static var holdingTestSeconds: Int? {
        guard UserDefaults.standard.object(forKey: holdingSecondsKey) != nil else { return nil }
        return UserDefaults.standard.integer(forKey: holdingSecondsKey)
    }

    /// Khoá `UserDefaults` để **tắt** mục "Phòng phụ" trong Kiểm tra trước buổi nhóm và cảnh báo mất liên lạc có số giây
    /// (TM.18) khi chúng gây phiền giữa buổi nhóm: đặt `false`. Vắng là bật.
    static let farRoomChecksKey = "TCNodeFarRoomChecks"

    static var farRoomChecks: Bool { UserDefaults.standard.object(forKey: farRoomChecksKey) as? Bool ?? true }

    /// Khoá `UserDefaults` dự phòng cho nút "Thử phòng phụ": đặt `true` thì máy chủ thử một lượt 30 giây rồi tự xoá khoá.
    static let farRoomProbeKey = "TCNodeFarRoomProbe"

    /// Có yêu cầu thử thì nhận và xoá khoá.
    static func takeFarRoomProbeRequest() -> Bool {
        guard UserDefaults.standard.bool(forKey: farRoomProbeKey) else { return false }
        UserDefaults.standard.removeObject(forKey: farRoomProbeKey)
        return true
    }

    /// Lựa chọn tiếng đang áp cho một máy con.
    func audioSource(for nodeID: NodeID) -> NodeAudioSource {
        audioSourceByNode[nodeID] ?? audioSource
    }

    /// ``audioSourceByNode`` sau khi ghi lựa chọn đang dùng của các máy đã ghép, để đổi lựa chọn cho máy mới không đụng
    /// tới chúng.
    func audioSources(frozenFor nodes: [NodeID]) -> [NodeID: NodeAudioSource] {
        nodes.reduce(into: audioSourceByNode) { result, id in
            result[id] = result[id] ?? audioSource
        }
    }

    var effectiveRemoteAccess: RemoteAccess {
        RemoteAccess.effective(saved: remoteAccess, testField: Self.remoteRangesTestField)
    }

    /// Khoá `UserDefaults` cũ tắt chuyển tiếp Nguồn vào (TM.9 trước mẫu `settings-inputs`); chỉ còn đọc làm giá trị đầu.
    static let legacyRelayInputsKey = "TCNodeRelayInputs"

    static var legacyRelayInputs: Bool {
        UserDefaults.standard.object(forKey: legacyRelayInputsKey) as? Bool ?? true
    }

    init(
        enabled: Bool = false, copyWholeLibrary: Bool = false, masterID: UUID? = nil,
        audioSource: NodeAudioSource = .off, blackOnExit: Bool = false, relayInputs: Bool? = nil,
        frameSync: Bool = false, programAudioOn: Bool = false
    ) {
        self.enabled = enabled
        self.copyWholeLibrary = copyWholeLibrary
        self.masterID = masterID
        self.audioSource = audioSource
        self.blackOnExit = blackOnExit
        self.relayInputs = relayInputs ?? Self.legacyRelayInputs
        self.frameSync = frameSync
        self.programAudioOn = programAudioOn
    }

    /// Khoá của bản trước TM.15, chỉ đọc.
    private enum LegacyKeys: String, CodingKey {
        case nodeAudio
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = ((try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? false
        copyWholeLibrary = ((try? container.decodeIfPresent(Bool.self, forKey: .copyWholeLibrary)) ?? nil) ?? false
        masterID = (try? container.decodeIfPresent(UUID.self, forKey: .masterID)) ?? nil
        let legacy = try decoder.container(keyedBy: LegacyKeys.self)
        let legacyAudio = ((try? legacy.decodeIfPresent(Bool.self, forKey: .nodeAudio)) ?? nil) ?? false
        audioSource =
            ((try? container.decodeIfPresent(NodeAudioSource.self, forKey: .audioSource)) ?? nil)
            ?? (legacyAudio ? .local : .off)
        audioSourceByNode =
            ((try? container.decodeIfPresent([NodeID: NodeAudioSource].self, forKey: .audioSourceByNode)) ?? nil)
            ?? [:]
        playoutByNode =
            ((try? container.decodeIfPresent([NodeID: NodePlayoutSetting].self, forKey: .playoutByNode)) ?? nil)
            ?? [:]
        holdingByNode =
            ((try? container.decodeIfPresent([NodeID: NodeHoldingPage].self, forKey: .holdingByNode)) ?? nil)
            ?? [:]
        pictureRateByNode =
            ((try? container.decodeIfPresent([NodeID: NodeFarRateSetting].self, forKey: .pictureRateByNode)) ?? nil)
            ?? [:]
        programAudioOn = ((try? container.decodeIfPresent(Bool.self, forKey: .programAudioOn)) ?? nil) ?? false
        programAudioDeviceUID =
            (try? container.decodeIfPresent(String.self, forKey: .programAudioDeviceUID)) ?? nil
        programAudioPair = (try? container.decodeIfPresent(ChannelPair.self, forKey: .programAudioPair)) ?? nil
        blackOnExit = ((try? container.decodeIfPresent(Bool.self, forKey: .blackOnExit)) ?? nil) ?? false
        relayInputs =
            ((try? container.decodeIfPresent(Bool.self, forKey: .relayInputs)) ?? nil) ?? Self.legacyRelayInputs
        frameSync = ((try? container.decodeIfPresent(Bool.self, forKey: .frameSync)) ?? nil) ?? false
        remoteAccess = ((try? container.decodeIfPresent(RemoteAccess.self, forKey: .remoteAccess)) ?? nil) ?? .off
        standby =
            ((try? container.decodeIfPresent(StandbyHostSettings.self, forKey: .standby)) ?? nil)
            ?? StandbyHostSettings()
    }
}

/// Chế độ của máy này (TM.6, `docs/thuat-ngu.md`: "Chế độ máy con" là `AppMode.node`).
enum AppMode: String, Codable, Sendable {
    /// Dùng đầy đủ: thư viện, soạn bài, điều khiển buổi nhóm (và có thể làm Máy chủ cho máy con).
    case full
    /// Chế độ máy con: chỉ chiếu lại hình từ máy chủ ra màn cắm vào máy này.
    case node

    /// Giá trị lạ (bản mới hơn) đọc là đầy đủ.
    init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AppMode(rawValue: raw) ?? .full
    }
}

/// Cài đặt của Chế độ máy con (TM.6). Đọc khoan dung: trường thiếu hay hỏng về mặc định.
struct NodeModeSettings: Codable, Equatable, Sendable {
    /// Mã máy con (`NodeID`), tạo lần đầu vào Chế độ máy con, giữ mãi: máy chủ nhận ra máy này qua các lần mở.
    var nodeID: UUID?
    /// Vai lần cuối của từng màn (UUID màn → Đầu ra đích), để lần mở sau (kể cả Màn chắn mở lại sau sập) gắn đầu ra
    /// ngay, không chờ nối lại máy chủ.
    var lastAssignment: [String: OutputTarget]
    /// Tên máy chủ đã ghép lần cuối (hiện khi chưa nối lại).
    var lastMasterName: String?
    /// Địa chỉ máy chủ nhập tay (`địa chỉ:cổng`, mẫu `node-pairing-manual`), dùng khi mạng chặn tự tìm; rỗng là chỉ tự
    /// tìm. Cài đặt cũ chưa có trường thì lấy khoá `UserDefaults` ``legacyMasterAddressKey`` làm giá trị đầu.
    var masterAddress: String
    /// "Cho máy chủ dùng camera của máy này" (TM.12, mẫu `node-window-camera-off`): mặc định tắt (quyền riêng tư); bật
    /// thì macOS mới hỏi quyền Camera và máy chủ mới thấy camera của máy này.
    var shareCameras: Bool
    /// Lần nối gần nhất là đường xa (TM.18): mở lại máy thì giữ máy thức ngay, không chờ nối được.
    var wasFar = false
    /// "Phát ra" (TM.15, mẫu `node-window-audio`): UID thiết bị phát tiếng chương trình; `nil` là loa mặc định của máy.
    /// Khoá `UserDefaults` cũ `NodeProgramAudioOutput.deviceKey` chỉ còn dùng khi trường này trống.
    var programAudioDeviceUID: String?
    /// Thư mục thư viện bản sao khi máy này là máy dự phòng (TM.11); `nil` là thư mục mặc định trong Application Support.
    var standbyFolder: String?

    /// Khoá `UserDefaults` cũ của địa chỉ nhập tay (trước khi có ô nhập); chỉ còn đọc làm giá trị đầu.
    static let legacyMasterAddressKey = "TCNodeMasterAddress"

    static var legacyMasterAddress: String {
        UserDefaults.standard.string(forKey: legacyMasterAddressKey) ?? ""
    }

    init(
        nodeID: UUID? = nil, lastAssignment: [String: OutputTarget] = [:], lastMasterName: String? = nil,
        masterAddress: String? = nil, shareCameras: Bool = false, standbyFolder: String? = nil
    ) {
        self.nodeID = nodeID
        self.lastAssignment = lastAssignment
        self.lastMasterName = lastMasterName
        self.masterAddress = masterAddress ?? Self.legacyMasterAddress
        self.shareCameras = shareCameras
        self.standbyFolder = standbyFolder
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        nodeID = (try? container.decodeIfPresent(UUID.self, forKey: .nodeID)) ?? nil
        lastAssignment =
            ((try? container.decodeIfPresent([String: OutputTarget].self, forKey: .lastAssignment)) ?? nil) ?? [:]
        lastMasterName = (try? container.decodeIfPresent(String.self, forKey: .lastMasterName)) ?? nil
        masterAddress =
            ((try? container.decodeIfPresent(String.self, forKey: .masterAddress)) ?? nil) ?? Self.legacyMasterAddress
        shareCameras = ((try? container.decodeIfPresent(Bool.self, forKey: .shareCameras)) ?? nil) ?? false
        wasFar = ((try? container.decodeIfPresent(Bool.self, forKey: .wasFar)) ?? nil) ?? false
        programAudioDeviceUID =
            (try? container.decodeIfPresent(String.self, forKey: .programAudioDeviceUID)) ?? nil
        let folder = (try? container.decodeIfPresent(String.self, forKey: .standbyFolder)) ?? nil
        standbyFolder = folder.flatMap { $0.hasPrefix("/") ? $0 : nil }
    }
}

/// Phần khuất phía dưới của một đầu ra, nhập theo mét (TB.4): màn LED hội trường cao 3 m, 0,5 m dưới cùng dễ bị
/// đầu người, bục che. Đọc khoan dung: trường thiếu hay hỏng về mặc định; số lạ thì ``viewingArea`` kẹp lại.
struct BlindZoneSettings: Codable, Equatable, Sendable {
    /// Chiều cao thật của màn, mét.
    var screenHeight: Double
    /// Phần khuất phía dưới, mét.
    var hiddenHeight: Double

    init(screenHeight: Double = 3, hiddenHeight: Double = 0) {
        self.screenHeight = screenHeight
        self.hiddenHeight = hiddenHeight
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        screenHeight = ((try? container.decodeIfPresent(Double.self, forKey: .screenHeight)) ?? nil) ?? 3
        hiddenHeight = ((try? container.decodeIfPresent(Double.self, forKey: .hiddenHeight)) ?? nil) ?? 0
    }

    /// Mặc định: đầu ra chính là màn LED hội trường (3 m, khuất 0,5 m); nơi khác không khuất.
    static func defaults(for target: OutputTarget) -> BlindZoneSettings {
        BlindZoneSettings(screenHeight: 3, hiddenHeight: target == .program ? 0.5 : 0)
    }

    /// Tỉ lệ phần khuất trên chiều cao màn, kẹp trong 0...0,5; chiều cao không hợp lệ thì không khuất.
    var viewingArea: ViewingArea {
        guard screenHeight.isFinite, screenHeight > 0, hiddenHeight.isFinite, hiddenHeight > 0 else { return .full }
        return ViewingArea(bottomInset: hiddenHeight / screenHeight)
    }
}

/// Cài đặt cửa sổ phát (TZ.1). Đọc khoan dung: trường thiếu về mặc định.
struct BroadcastWindowSettings: Codable, Equatable, Sendable {
    /// Hai cỡ hình cho phép (chiều cao, điểm ảnh): 1080 là 1920×1080, 720 là 1280×720.
    static let allowedHeights = [1080, 720]

    var enabled = false
    /// Chiều cao hình (1080 hoặc 720); giá trị khác coi như 1080.
    var pixelHeight = 1080
    /// Khung cửa sổ lần cuối (toạ độ màn hình); `nil` là chưa mở lần nào.
    var frame: CGRect?

    init(enabled: Bool = false, pixelHeight: Int = 1080, frame: CGRect? = nil) {
        self.enabled = enabled
        self.pixelHeight = pixelHeight
        self.frame = frame
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        enabled = ((try? container.decodeIfPresent(Bool.self, forKey: .enabled)) ?? nil) ?? false
        pixelHeight = ((try? container.decodeIfPresent(Int.self, forKey: .pixelHeight)) ?? nil) ?? 1080
        frame = (try? container.decodeIfPresent(CGRect.self, forKey: .frame)) ?? nil
    }

    /// Cỡ hình 16:9 của drawable.
    var pixelSize: PixelSize {
        let height = Self.allowedHeights.contains(pixelHeight) ? pixelHeight : 1080
        return PixelSize(width: Double(height * 16 / 9), height: Double(height))
    }
}

/// Giữ ``AppSettings`` và ghi xuống `UserDefaults` mỗi lần đổi.
@MainActor @Observable final class SettingsStore {
    static let key = "app.settings.v1"

    @ObservationIgnored private let defaults: UserDefaults

    var value: AppSettings {
        didSet {
            guard value != oldValue else { return }
            save()
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        value = Self.load(from: defaults)
    }

    static func load(from defaults: UserDefaults) -> AppSettings {
        guard let data = defaults.data(forKey: key),
            let settings = try? JSONDecoder().decode(AppSettings.self, from: data)
        else {
            return AppSettings()
        }
        return settings
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// Mẫu chữ: một kiểu chữ đầy đủ có tên (phông, cỡ, độ đậm, màu, căn lề, giãn dòng, viền chữ, bóng, hộp nền).
struct TextTemplate: Codable, Equatable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var style: CoreModel.TextStyle
}

/// Lựa chọn Mẫu chữ khi chiếu: mẫu nào, áp cho lời bài hát và/hoặc Kinh Thánh.
struct LiveTextChoice: Codable, Equatable, Sendable {
    var templateID: UUID
    var lyrics: Bool = true
    var scripture: Bool = false
}

/// Đọc danh sách thiết bị ngoài khoan dung (N11.5): mục hỏng hay loại lạ bị bỏ riêng, trùng mã giữ mục đầu.
/// Danh sách đọc khoan dung: mục hỏng hay loại lạ bị bỏ, các mục khác giữ.
struct LossyList<Element: Decodable>: Decodable {
    var items: [Element]

    private struct Skip: Decodable {
        init(from decoder: any Decoder) throws {}
    }

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var list: [Element] = []
        while !container.isAtEnd {
            if let item = try? container.decode(Element.self) {
                list.append(item)
            } else if (try? container.decode(Skip.self)) == nil {
                break
            }
        }
        items = list
    }
}

struct LossyDeviceList: Decodable {
    var devices: [ExternalDevice]

    private struct Skip: Decodable {
        init(from decoder: any Decoder) throws {}
    }

    init(from decoder: any Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var list: [ExternalDevice] = []
        var seen = Set<UUID>()
        while !container.isAtEnd {
            if let device = try? container.decode(ExternalDevice.self) {
                if seen.insert(device.id).inserted { list.append(device) }
            } else if (try? container.decode(Skip.self)) == nil {
                break
            }
        }
        devices = Array(list.prefix(ExternalDevice.maxDevices))
    }
}
