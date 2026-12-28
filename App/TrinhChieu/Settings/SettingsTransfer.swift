import AppKit
import CoreModel
import Lighting
import SettingsTransfer
import SwiftUI
import SystemConfiguration
import UniformTypeIdentifiers

/// Menu Tệp: "Xuất cấu hình…", "Nhập cấu hình…" (TC.1).
struct SettingsTransferCommands: Commands {
    let environment: AppEnvironment
    let interpretation: InterpretationController

    var body: some Commands {
        CommandGroup(after: .importExport) {
            Divider()
            Button("Xuất cấu hình…") {
                SettingsTransferController(environment: environment, interpretation: interpretation).export()
            }
            Button("Nhập cấu hình…") {
                SettingsTransferController(environment: environment, interpretation: interpretation).import()
            }
        }
    }
}

/// "Lệnh thiết bị khi nhận quyền" kèm các thiết bị mà lệnh dùng tới (TM.11).
struct StandbyDeviceSteps: Codable, Equatable, Sendable {
    var steps: [StandbyHostSettings.DeviceStep]
    var devices: [ExternalDevice]

    /// Mục này trong gói nhận từ máy chính; `nil` khi không có hay đọc không được.
    static func find(in bundle: SettingsBundle) -> StandbyDeviceSteps? {
        for entry in bundle.entries where entry.id == SettingsTransferController.standbyStepsID {
            if case .json(let data) = entry.value {
                return try? JSONDecoder().decode(StandbyDeviceSteps.self, from: data)
            }
        }
        return nil
    }
}

/// Xuất, nhập cấu hình của máy (khoá API, bối cảnh buổi nhóm, thiết lập phiên dịch, Zoom, mẫu chữ) ra một tệp
/// `.tccfg` mã hoá bằng mật khẩu, để chuyển sang máy mới hay sao lưu.
///
/// Mọi hộp thoại gắn vào cửa sổ (không chặn luồng chính, đầu ra vẫn chạy). Dẫn khoá, mã hoá, đọc ghi tệp chạy nền.
/// Lỗi chỉ hiện thành hộp thoại, không bao giờ đụng phần trình chiếu.
@MainActor final class SettingsTransferController {
    private let environment: AppEnvironment
    private let interpretation: InterpretationController

    init(environment: AppEnvironment, interpretation: InterpretationController) {
        self.environment = environment
        self.interpretation = interpretation
    }

    static var fileType: UTType {
        UTType(filenameExtension: SettingsArchive.fileExtension, conformingTo: .data) ?? .data
    }

    // MARK: - Xuất

    func export() {
        Task { await runExport() }
    }

    private func runExport() async {
        let entries = await currentEntries()
        guard let password = await askNewPassword() else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Xuất cấu hình")
        panel.allowedContentTypes = [Self.fileType]
        panel.nameFieldStringValue = "Cấu hình TrinhChieu \(Self.dayStamp()).\(SettingsArchive.fileExtension)"
        guard let url = await Self.run(panel) else { return }
        let bundle = makeBundle(entries)
        let result = await Task.detached(priority: .userInitiated) {
            Result { try Self.write(bundle, password: password, to: url) }
        }.value
        switch result {
        case .success:
            let keys = entries.filter(\.isSecret).count
            await inform(
                String(localized: "Đã xuất cấu hình"),
                UIText.s(
                    "%@ mục, trong đó %@ khoá API, ra tệp “%@”. Ai có cả tệp và ", "\(entries.count)", "\(keys)",
                    "\(url.lastPathComponent)")
                    + String(
                        localized: """
                            mật khẩu sẽ đọc được khoá API: bạn giữ hai thứ này ở hai nơi khác nhau. Quên mật khẩu thì \
                            không mở lại được tệp.
                            """)
                    + Self.passcodeNote)
        case .failure(let error):
            await inform(String(localized: "Không xuất được cấu hình"), Self.message(error))
        }
    }

    nonisolated private static func write(_ bundle: SettingsBundle, password: String, to url: URL) throws {
        let data = try SettingsArchive.seal(bundle, password: password, crypto: SystemSettingsCrypto())
        try data.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    // MARK: - Nhập

    func `import`() {
        Task { await runImport() }
    }

    /// Nhập ở máy dự phòng (TM.11): chỉ khoá API và khoá Zoom của tệp, phần còn lại máy chính tự gửi. Gọi `done` khi
    /// xong hay bị huỷ.
    func importKeys(done: @escaping @MainActor () -> Void) {
        Task {
            await runImport(only: .apiKeys)
            done()
        }
    }

    /// Áp gói cài đặt của máy chính khi nhận điều khiển, không hỏi. Khoá API, thiết bị ngoài và màn của máy này giữ
    /// nguyên. Trả tên các mục không ghi được.
    func applyStandby(_ bundle: SettingsBundle) -> [String] {
        let entries = StandbySettings.filtered(bundle).entries.filter { $0.id != Self.standbyStepsID }
        return apply(entries.filter { ID.fixed.contains($0.id) })
    }

    private func runImport(only group: SettingsTransfer.SettingsGroup? = nil) async {
        let panel = NSOpenPanel()
        panel.title = String(localized: "Nhập cấu hình")
        panel.allowedContentTypes = [Self.fileType]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard let url = await Self.run(panel) else { return }
        let read = await Task.detached(priority: .userInitiated) { Result { try Self.read(url) } }.value
        guard case .success(let data) = read else {
            if case .failure(let error) = read {
                await inform(String(localized: "Không mở được tệp cấu hình"), Self.message(error))
            }
            return
        }
        var note: String?
        var droppedPasscodes = 0
        var opened: (bundle: SettingsBundle, password: String)?
        while opened == nil {
            guard let password = await askPassword(note: note) else { return }
            let result = await Task.detached(priority: .userInitiated) {
                Result { try SettingsArchive.open(data, password: password, crypto: SystemSettingsCrypto()) }
            }.value
            switch result {
            case .success(let bundle):
                // Tệp cũ có mật mã phòng Zoom: đọc được, bỏ phần đó (E7), không tính là mục của bản mới hơn.
                let (withoutPasscodes, passcodes) = Self.droppingRoomPasscodes(bundle)
                var kept = withoutPasscodes
                droppedPasscodes = passcodes
                if let group { kept.entries = kept.entries.filter { $0.group == group } }
                opened = (kept, password)
            case .failure(let error as SettingsTransferError) where error == .wrongPassword:
                note = error.message
            case .failure(let error):
                await inform(String(localized: "Không mở được tệp cấu hình"), Self.message(error))
                return
            }
        }
        guard let opened else { return }
        let current = await currentEntries()
        let preview = ImportPreview(bundle: opened.bundle, current: current, known: knownIDs(opened.bundle))
        guard preview.groups.contains(where: preview.hasEffect(in:)) else {
            await inform(
                String(localized: "Không có gì để nhập"), String(localized: "Cấu hình trong tệp giống hệt máy này."))
            return
        }
        guard let groups = await askGroups(preview), !groups.isEmpty else { return }
        let entries = preview.entriesToApply(groups: groups)
        let backup = makeBundle(current)
        let password = opened.password
        let saved = await Task.detached(priority: .userInitiated) {
            Result { try Self.writeBackup(backup, password: password) }
        }.value
        guard case .success(let backupURL) = saved else {
            if case .failure(let error) = saved {
                await inform(
                    String(localized: "Chưa nhập gì"),
                    String(
                        localized: "Không sao lưu được cấu hình hiện tại nên Hệ thống dừng lại, chưa ghi đè mục nào. ")
                        + Self.message(error))
            }
            return
        }
        let failed = apply(entries)
        let written = entries.count - failed.count
        var text =
            UIText.s(
                """
                Đã ghi %@ mục. Cấu hình cũ được sao lưu (cùng mật khẩu vừa nhập) ở “%@”; mở tệp đó bằng \
                Nhập cấu hình để trả lại như cũ.
                """, "\(written)", "\(backupURL.lastPathComponent)")
        if !failed.isEmpty {
            text += " Không ghi được: \(failed.joined(separator: ", "))."
        }
        if preview.unknownCount > 0 {
            text += UIText.s(" Bỏ qua %@ mục của bản Hệ thống mới hơn.", "\(preview.unknownCount)")
        }
        if droppedPasscodes > 0 {
            text += Self.passcodeNote
        }
        let reveal = await inform(
            String(localized: "Đã nhập cấu hình"), text, secondButton: String(localized: "Hiện bản sao lưu"))
        if reveal { NSWorkspace.shared.activateFileViewerSelecting([backupURL]) }
    }

    nonisolated private static func read(_ url: URL) throws -> Data {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        guard size <= SettingsArchive.maximumFileBytes else { throw SettingsTransferError.tooLarge }
        let data = try Data(contentsOf: url)
        try SettingsArchive.check(data)
        return data
    }

    /// Sao lưu cấu hình hiện tại trước khi ghi đè: `Application Support/TrinhChieu/Sao lưu cấu hình`.
    nonisolated private static func writeBackup(_ bundle: SettingsBundle, password: String) throws -> URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        // giữ tiếng Việt: tên thư mục trên đĩa
        let directory = support.appendingPathComponent("TrinhChieu/Sao lưu cấu hình", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = directory.appendingPathComponent(
            "Trước khi nhập \(formatter.string(from: Date())).\(SettingsArchive.fileExtension)")
        try write(bundle, password: password, to: url)
        return url
    }

    // MARK: - Các mục

    @MainActor private enum ID {
        static let secretPrefix = "secret."
        static let defaultsPrefix = "defaults."
        static let eventContexts = "defaults.\(InterpretationController.eventContextsKey)"
        static let legacyEventContext = "defaults.\(InterpretationController.legacyEventContextKey)"
        static let restDuringSongs = "defaults.\(InterpretationController.restDuringSongsKey)"
        static let overlay = "defaults.\(InterpretationController.overlayKey)"
        static let paragraph = "defaults.\(InterpretationController.paragraphKey)"
        static let stageTextScale = "defaults.\(AppEnvironment.stageTextScaleKey)"
        static let lastCountdown = "defaults.\(AppEnvironment.lastCountdownKey)"
        static let stageDisplay = "defaults.\(AppEnvironment.stageDisplayKey)"
        static let zoomSource = "app.zoomSource"
        static let broadcastWindow = "app.broadcastWindow"
        static let textTemplates = "app.textTemplates"
        static let defaultTranslation = "app.defaultTranslation"
        static let bilingualTranslation = "app.bilingualTranslation"
        static let advanceToNextItem = "app.advanceToNextItem"
        static let keyBindings = "app.keyBindings"
        static let lighting = "app.lighting"
        static let countdownStyles = "app.countdownStyles"
        static let zoomRibbonStyle = "app.zoomRibbonStyle"
        static let livePlacements = "app.livePlacements"

        static let fixed: Set<String> = [
            eventContexts, legacyEventContext, restDuringSongs, overlay, paragraph, stageTextScale, lastCountdown,
            stageDisplay, zoomSource, broadcastWindow, textTemplates, defaultTranslation, bilingualTranslation,
            advanceToNextItem, keyBindings, lighting, countdownStyles, zoomRibbonStyle, livePlacements,
        ]
    }

    private static let knownKeyTitles = [
        "gemini": String(localized: "Khoá Gemini (nhận dạng giọng nói)"),
        "anthropic": String(localized: "Khoá Anthropic (dịch bằng Claude)"),
        ZoomJWT.clientIDKey: String(localized: "Client ID của Zoom"),
        ZoomJWT.clientSecretKey: String(localized: "Client Secret của Zoom"),
        ZoomBridgeKitInstaller.tokenName: String(localized: "Mã tải gói Cầu nối Zoom"),
    ]

    /// Câu báo kèm hộp Xuất, Nhập: mật mã phòng Zoom không đi theo tệp (Phuoc chọn 26/12, E7).
    static var passcodeNote: String {
        String(
            localized:
                " Mật mã phòng Zoom không nằm trong tệp cấu hình: ở máy mới, bạn nhập lại mật mã trong Zoom › Phòng đã lưu."
        )
    }

    /// Mục mật mã một phòng Zoom đã lưu (``ZoomRoom/passcodeKey``): không xuất, bỏ khi nhập tệp cũ.
    static func isRoomPasscodeEntry(_ id: String) -> Bool {
        id.hasPrefix(ID.secretPrefix + ZoomRoom.passcodeKeyPrefix)
    }

    /// Gói đã bỏ mọi mục mật mã phòng Zoom, kèm số mục đã bỏ (nhập tệp cũ, E7).
    static func droppingRoomPasscodes(_ bundle: SettingsBundle) -> (SettingsBundle, dropped: Int) {
        var kept = bundle
        kept.entries.removeAll { isRoomPasscodeEntry($0.id) }
        return (kept, bundle.entries.count - kept.entries.count)
    }

    /// Tên khoá Keychain được đưa vào tệp cấu hình: bỏ mã làm mới đăng nhập Zoom (gắn với máy) và mật mã phòng Zoom
    /// (E7), xếp theo tên.
    static func exportedKeyNames(stored: [String]) -> [String] {
        Set(stored).union(knownKeyTitles.keys).subtracting([ZoomAccount.refreshKey])
            .filter { !$0.hasPrefix(ZoomRoom.passcodeKeyPrefix) }.sorted()
    }

    /// Mục khoá API của tệp cấu hình theo tên và giá trị trong Keychain.
    static func secretEntry(name: String, value: String) -> SettingsEntry {
        SettingsEntry(
            id: ID.secretPrefix + name, group: .apiKeys, title: knownKeyTitles[name] ?? UIText.s("Khoá %@", "\(name)"),
            value: .string(value), isSecret: true)
    }

    /// Mọi mã bản này biết ghi: các mục cố định và mọi khoá API có tên hợp lệ (ví dụ khoá Zoom sau này).
    private func knownIDs(_ bundle: SettingsBundle) -> Set<String> {
        let secrets = bundle.entries.map(\.id).filter { id in
            guard id.hasPrefix(ID.secretPrefix) else { return false }
            return Self.isValidKeyName(String(id.dropFirst(ID.secretPrefix.count)))
        }
        return ID.fixed.union(secrets)
    }

    /// Tên khoá trong Keychain: chữ cái Latinh, số, `-`, `_`, tối đa 40 ký tự. Chặn tệp sửa tay ghi tên lạ vào Keychain.
    /// Có chữ hoa vì mã tải gói Cầu nối Zoom tên `zoomKitToken`: trước đây xuất ra mà nhập không nhận, báo nhầm là mục
    /// của bản mới hơn (dò lỗi 25/12, E7).
    private static func isValidKeyName(_ name: String) -> Bool {
        let allowed = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        return !name.isEmpty && name.count <= 40 && name.allSatisfy { allowed.contains($0) }
    }

    /// Cấu hình đang có trên máy. Không gồm phần gắn với máy (màn gán vai, thư mục thư viện, thiết bị âm thanh, vị
    /// trí cửa sổ).
    private func currentEntries() async -> [SettingsEntry] {
        var entries: [SettingsEntry] = []
        // Mã làm mới đăng nhập Zoom (TZ.17) gắn với máy này: Zoom đổi mã sau mỗi lần dùng, hai máy dùng chung sẽ làm hỏng
        // nhau. Không đưa vào tệp cấu hình; máy mới đăng nhập lại một lần.
        // Mật mã phòng Zoom cũng không đưa vào tệp (Phuoc chọn 26/12, E7): máy mới nhập lại trong Phòng đã lưu.
        for name in Self.exportedKeyNames(stored: await KeychainSecrets.storedNames()) {
            guard let value = await KeychainSecrets.value(name) else { continue }
            entries.append(Self.secretEntry(name: name, value: value))
        }
        return entries + sharedEntries()
    }

    /// Gói gửi máy dự phòng (TM.11): không đọc Keychain, không có khoá API; `StandbySettings.encode` lọc lại lần nữa. Kèm
    /// "Lệnh thiết bị khi nhận quyền" (``standbyStepsID``), mục này không ra tệp `.tccfg`.
    func standbyBundle() -> SettingsBundle {
        var entries = sharedEntries()
        let settings = environment.settings.value
        let steps = settings.nodeHost.standby.deviceSteps
        if !steps.isEmpty {
            let used = Set(steps.map(\.device))
            let payload = StandbyDeviceSteps(
                steps: steps, devices: settings.externalDevices.filter { used.contains($0.id) })
            if let data = Self.encode(payload) {
                entries.append(
                    SettingsEntry(
                        id: Self.standbyStepsID, group: .general,
                        title: String(localized: "Lệnh thiết bị khi nhận quyền"),
                        value: .json(data)))
            }
        }
        return makeBundle(entries)
    }

    /// Mục chỉ có trong gói gửi máy dự phòng; nội dung là ``StandbyDeviceSteps``.
    nonisolated static let standbyStepsID = "standby.deviceSteps"

    /// Phần cấu hình không bí mật.
    private func sharedEntries() -> [SettingsEntry] {
        var entries: [SettingsEntry] = []
        let defaults = UserDefaults.standard
        let contexts =
            (defaults.dictionary(forKey: InterpretationController.eventContextsKey) as? [String: String]) ?? [:]
        if !contexts.isEmpty {
            entries.append(
                SettingsEntry(
                    id: ID.eventContexts, group: .interpretation,
                    title: String(localized: "Bối cảnh buổi nhóm theo chương trình"),
                    value: .stringMap(contexts)))
        }
        if let legacy = defaults.string(forKey: InterpretationController.legacyEventContextKey), !legacy.isEmpty {
            entries.append(
                SettingsEntry(
                    id: ID.legacyEventContext, group: .interpretation,
                    title: String(localized: "Bối cảnh buổi nhóm chung (bản cũ)"),
                    value: .string(legacy)))
        }
        entries.append(
            SettingsEntry(
                id: ID.restDuringSongs, group: .interpretation, title: String(localized: "Nghỉ dịch khi chiếu bài hát"),
                value: .bool(interpretation.restsDuringSongs)))
        entries.append(
            SettingsEntry(
                id: ID.overlay, group: .interpretation, title: String(localized: "Hiệu ứng phụ đề trên LED"),
                value: .bool(interpretation.usesOverlay)))
        entries.append(
            SettingsEntry(
                id: ID.paragraph, group: .interpretation, title: String(localized: "Phụ đề dạng đoạn văn"),
                value: .bool(interpretation.paragraphCaptions)))

        let settings = environment.settings.value
        if let data = Self.encode(settings.zoomSource) {
            entries.append(
                SettingsEntry(
                    id: ID.zoomSource, group: .zoom, title: String(localized: "Nguồn Zoom"), value: .json(data)))
        }
        var broadcast = settings.broadcastWindow
        broadcast.frame = nil
        if let data = Self.encode(broadcast) {
            entries.append(
                SettingsEntry(
                    id: ID.broadcastWindow, group: .zoom, title: String(localized: "Cửa sổ phát"), value: .json(data)))
        }
        // Mảng Đèn (TL.5): công tắc, dây, cách thoát; không gồm `handedOff` (gắn với lần tắt trên máy này).
        if let data = Self.encode(settings.lighting.forExport) {
            entries.append(
                SettingsEntry(
                    id: ID.lighting, group: .lighting, title: String(localized: "Điều khiển đèn"), value: .json(data)))
        }

        // Kiểu đếm ngược trên LED (TB.5): mọi kiểu và kiểu của từng khe Đồng hồ.
        if settings.countdown != CountdownStyleLibrary(), let data = Self.encode(settings.countdown) {
            entries.append(
                SettingsEntry(
                    id: ID.countdownStyles, group: .general,
                    title: UIText.s("Kiểu đếm ngược trên LED (%@)", "\(settings.countdown.styles.count)"),
                    value: .json(data)))
        }
        // Kiểu Dải Zoom dưới LED (TB.6).
        if settings.zoomRibbon != ZoomRibbonStyle(), let data = Self.encode(settings.zoomRibbon) {
            entries.append(
                SettingsEntry(
                    id: ID.zoomRibbonStyle, group: .general, title: String(localized: "Kiểu Dải Zoom dưới LED"),
                    value: .json(data)))
        }
        // Vị trí trực tiếp của khối Zoom và phụ đề theo Cảnh (TB.8).
        if !settings.livePlacements.isEmpty, let data = Self.encode(settings.livePlacements) {
            entries.append(
                SettingsEntry(
                    id: ID.livePlacements, group: .general,
                    title: String(localized: "Vị trí khối Zoom và phụ đề trên LED"),
                    value: .json(data)))
        }
        if !settings.textTemplates.isEmpty, let data = Self.encode(settings.textTemplates) {
            entries.append(
                SettingsEntry(
                    id: ID.textTemplates, group: .general,
                    title: UIText.s("Mẫu chữ (%@)", "\(settings.textTemplates.count)"),
                    value: .json(data)))
        }
        if let code = settings.defaultTranslation {
            entries.append(
                SettingsEntry(
                    id: ID.defaultTranslation, group: .general, title: String(localized: "Bản Kinh Thánh mặc định"),
                    value: .string(code)))
        }
        if let code = settings.bilingualTranslation {
            entries.append(
                SettingsEntry(
                    id: ID.bilingualTranslation, group: .general, title: String(localized: "Bản Kinh Thánh song ngữ"),
                    value: .string(code)))
        }
        entries.append(
            SettingsEntry(
                id: ID.advanceToNextItem, group: .general, title: String(localized: "Hết trang thì sang mục kế"),
                value: .bool(settings.advanceToNextItem)))
        // Bảng phím tắt (K3): chỉ phần khác mặc định; chưa đổi gì thì không ghi.
        if let bindings = settings.keyBindings, !bindings.isEmpty, let data = Self.encode(bindings) {
            entries.append(
                SettingsEntry(
                    id: ID.keyBindings, group: .general,
                    title: UIText.s(
                        "Phím tắt (%@ gán thêm, %@ gỡ)", "\(bindings.added.count)", "\(bindings.removed.count)"),
                    value: .json(data)))
        }
        let scale = defaults.double(forKey: AppEnvironment.stageTextScaleKey)
        if scale > 0 {
            entries.append(
                SettingsEntry(
                    id: ID.stageTextScale, group: .general, title: String(localized: "Cỡ chữ màn hình nhắc"),
                    value: .number(scale)))
        }
        if let data = defaults.data(forKey: AppEnvironment.stageDisplayKey) {
            entries.append(
                SettingsEntry(
                    id: ID.stageDisplay, group: .general, title: String(localized: "Tuỳ chỉnh khối màn hình nhắc"),
                    value: .json(data)))
        }
        let countdown = defaults.double(forKey: AppEnvironment.lastCountdownKey)
        if countdown > 0 {
            entries.append(
                SettingsEntry(
                    id: ID.lastCountdown, group: .general, title: String(localized: "Đếm ngược lần cuối (giây)"),
                    value: .number(countdown)))
        }
        return entries
    }

    /// Ghi các mục đã chọn. Trả tên các mục không ghi được (giá trị sai kiểu, Keychain từ chối); các mục khác vẫn ghi.
    private func apply(_ entries: [SettingsEntry]) -> [String] {
        var failed: [String] = []
        var keysChanged = false
        var contextsChanged = false
        var lightingChanged = false
        let defaults = UserDefaults.standard
        for entry in entries {
            var ok = true
            switch (entry.id, entry.value) {
            case (let id, .string(let value)) where id.hasPrefix(ID.secretPrefix):
                let name = String(id.dropFirst(ID.secretPrefix.count))
                ok = Self.isValidKeyName(name) && !value.isEmpty && KeychainSecrets.write(name, value: value)
                keysChanged = keysChanged || ok
            case (ID.eventContexts, .stringMap(let map)):
                defaults.set(map, forKey: InterpretationController.eventContextsKey)
                contextsChanged = true
            case (ID.legacyEventContext, .string(let text)):
                defaults.set(text, forKey: InterpretationController.legacyEventContextKey)
                contextsChanged = true
            case (ID.restDuringSongs, .bool(let flag)):
                interpretation.restsDuringSongs = flag
            case (ID.overlay, .bool(let flag)):
                interpretation.usesOverlay = flag
            case (ID.paragraph, .bool(let flag)):
                interpretation.paragraphCaptions = flag
            case (ID.zoomSource, .json(let data)):
                ok = Self.decode(ZoomSourceSettings.self, data) { environment.settings.value.zoomSource = $0 }
            case (ID.broadcastWindow, .json(let data)):
                ok = Self.decode(BroadcastWindowSettings.self, data) { incoming in
                    var value = incoming
                    value.frame = environment.settings.value.broadcastWindow.frame
                    environment.settings.value.broadcastWindow = value
                }
            case (ID.textTemplates, .json(let data)):
                ok = Self.decode([TextTemplate].self, data) { incoming in
                    environment.settings.value.textTemplates = Self.merge(
                        environment.settings.value.textTemplates, incoming)
                }
            case (ID.defaultTranslation, .string(let code)):
                environment.settings.value.defaultTranslation = code
            case (ID.bilingualTranslation, .string(let code)):
                environment.settings.value.bilingualTranslation = code
            case (ID.advanceToNextItem, .bool(let flag)):
                environment.settings.value.advanceToNextItem = flag
            case (ID.keyBindings, .json(let data)):
                ok = Self.decode(KeyBindingSet.self, data) { incoming in
                    environment.settings.value.keyBindings = incoming.isEmpty ? nil : incoming
                }
            case (ID.lighting, .json(let data)):
                ok = Self.decode(LightingSettings.self, data) { incoming in
                    var value = incoming
                    value.handedOff = environment.settings.value.lighting.handedOff
                    environment.settings.value.lighting = value
                    lightingChanged = true
                }
            case (ID.countdownStyles, .json(let data)):
                ok = Self.decode(CountdownStyleLibrary.self, data) { environment.settings.value.countdown = $0 }
            case (ID.zoomRibbonStyle, .json(let data)):
                ok = Self.decode(ZoomRibbonStyle.self, data) { environment.settings.value.zoomRibbon = $0 }
            case (ID.livePlacements, .json(let data)):
                ok = Self.decode(LivePlacements.self, data) { environment.settings.value.livePlacements = $0 }
            case (ID.stageTextScale, .number(let value)):
                let range = ShowSettings.stageTextScaleRange
                let clamped = min(max(value, range.lowerBound), range.upperBound)
                defaults.set(clamped, forKey: AppEnvironment.stageTextScaleKey)
            case (ID.stageDisplay, .json(let data)):
                ok = Self.decode(StageDisplayOptions.self, data) { incoming in
                    if let clean = try? JSONEncoder().encode(incoming) {
                        defaults.set(clean, forKey: AppEnvironment.stageDisplayKey)
                    }
                }
            case (ID.lastCountdown, .number(let value)) where value > 0 && value < 24 * 3600:
                defaults.set(value, forKey: AppEnvironment.lastCountdownKey)
            default:
                ok = false
            }
            if !ok { failed.append(entry.title) }
        }
        if keysChanged {
            interpretation.keysDidChange()
            // Ô Zoom nhớ "đã có khoá" từ lúc mở app: đọc lại ngay để khỏi bắt thiết lập khoá vừa nhập.
            let meeting = environment.zoomMeeting
            Task { await meeting.refreshCredentials() }
        }
        if contextsChanged { interpretation.reloadEventContext(environment) }
        // Phiên đèn dựng hoặc huỷ theo công tắc vừa nhập (sau khi bạn đã xác nhận ở bản xem trước nhập).
        if lightingChanged { environment.lighting.settingsDidChange() }
        environment.show?.updateSettings(environment.showSettings)
        environment.settingsImportRevision &+= 1
        return failed
    }

    /// Mẫu chữ gộp theo tên: mẫu cùng tên từ tệp thay mẫu trên máy, mẫu chỉ có trên máy giữ lại.
    private static func merge(_ current: [TextTemplate], _ incoming: [TextTemplate]) -> [TextTemplate] {
        let names = Set(incoming.map(\.name))
        return current.filter { !names.contains($0.name) } + incoming
    }

    private func makeBundle(_ entries: [SettingsEntry]) -> SettingsBundle {
        SettingsBundle(
            // Tên máy trong Cài đặt Chia sẻ; không dùng `Host.current()` vì có thể chờ mạng vài giây.
            createdAt: Date(), sourceDevice: SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac",
            appVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            entries: entries)
    }

    private static func encode<T: Encodable>(_ value: T) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(value)
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ data: Data, apply: (T) -> Void) -> Bool {
        guard let value = try? JSONDecoder().decode(type, from: data) else { return false }
        apply(value)
        return true
    }

    // MARK: - Hộp thoại

    private func askNewPassword() async -> String? {
        var note: String?
        while true {
            let alert = NSAlert()
            alert.messageText = String(localized: "Xuất cấu hình")
            alert.informativeText =
                (note.map { $0 + "\n\n" } ?? "")
                + String(
                    localized: """
                        Tệp gồm khoá API, bối cảnh buổi nhóm, thiết lập phiên dịch, Zoom và Cửa sổ phát, mẫu chữ. \
                        Tệp được \
                        mã hoá bằng mật khẩu bạn đặt dưới đây; máy mới cần đúng mật khẩu này để nhập.
                        """)
            alert.addButton(withTitle: String(localized: "Chọn nơi lưu…"))
            alert.addButton(withTitle: String(localized: "Huỷ"))
            let first = Self.secureField(
                UIText.s("Mật khẩu (ít nhất %@ ký tự)", "\(SettingsArchive.minimumPasswordLength)"))
            let second = Self.secureField(String(localized: "Nhập lại mật khẩu"))
            alert.accessoryView = Self.column([(first, 0), (second, 0)], width: 320)
            alert.window.initialFirstResponder = first
            guard await present(alert) == .alertFirstButtonReturn else { return nil }
            if let error = SettingsArchive.validate(password: first.stringValue, confirmation: second.stringValue) {
                note = error.message
                continue
            }
            return first.stringValue
        }
    }

    private func askPassword(note: String?) async -> String? {
        let alert = NSAlert()
        alert.messageText = String(localized: "Mật khẩu của tệp cấu hình")
        alert.informativeText = note ?? String(localized: "Gõ mật khẩu đã đặt khi xuất tệp này.")
        alert.addButton(withTitle: String(localized: "Mở tệp"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = Self.secureField(String(localized: "Mật khẩu"))
        alert.accessoryView = Self.column([(field, 0)], width: 320)
        alert.window.initialFirstResponder = field
        guard await present(alert) == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    /// Bản xem trước: mỗi nhóm một ô tick kèm từng dòng sẽ đổi. Nhóm không đổi gì thì tắt sẵn.
    private func askGroups(_ preview: ImportPreview) async -> Set<SettingsTransfer.SettingsGroup>? {
        let alert = NSAlert()
        let bundle = preview.bundle
        let when = bundle.createdAt.formatted(date: .abbreviated, time: .shortened)
        alert.messageText = UIText.s("Nhập cấu hình từ “%@”", "\(bundle.sourceDevice)")
        alert.informativeText =
            UIText.s(
                """
                Xuất lúc %@. Tick nhóm muốn ghi; nhóm không tick giữ nguyên trên máy này. Cấu hình hiện tại \
                được sao lưu trước khi ghi.
                """, "\(when)")
            + (environment.isShowingOnProgram ? String(localized: " Đang chiếu: thay đổi có hiệu lực ngay.") : "")
        alert.addButton(withTitle: String(localized: "Ghi đè các mục đã chọn"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        var boxes: [(SettingsTransfer.SettingsGroup, NSButton)] = []
        var rows: [(NSView, CGFloat)] = []
        for group in preview.groups {
            let changes = preview.changes(in: group)
            let count = changes.filter { $0.kind != .unchanged }.count
            let title =
                count > 0
                ? UIText.s("%@: %@ mục sẽ đổi", "\(group.title)", "\(count)")
                : UIText.s("%@: giống trên máy", "\(group.title)")
            let box = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            box.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
            box.state = count > 0 ? .on : .off
            box.isEnabled = count > 0
            boxes.append((group, box))
            rows.append((box, 0))
            for change in changes where change.kind != .unchanged {
                let label = NSTextField(wrappingLabelWithString: change.summary)
                label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
                label.textColor = .secondaryLabelColor
                rows.append((label, 20))
            }
        }
        if preview.unknownCount > 0 {
            let label = NSTextField(
                wrappingLabelWithString: UIText.s("Bỏ qua %@ mục của bản Hệ thống mới hơn.", "\(preview.unknownCount)"))
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            rows.append((label, 0))
        }
        alert.accessoryView = Self.scrolling(Self.column(rows, width: 440), maxHeight: 320)
        guard await present(alert) == .alertFirstButtonReturn else { return nil }
        return Set(boxes.filter { $0.1.state == .on }.map(\.0))
    }

    /// Thông báo một hoặc hai nút; `true` khi bạn bấm nút thứ hai.
    @discardableResult private func inform(_ title: String, _ text: String, secondButton: String? = nil) async -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "Xong")
        if let secondButton { alert.addButton(withTitle: secondButton) }
        return await present(alert) == .alertSecondButtonReturn
    }

    /// Gắn hộp thoại vào cửa sổ đang dùng (không chặn luồng chính); không có cửa sổ thì chạy riêng.
    private func present(_ alert: NSAlert) async -> NSApplication.ModalResponse {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, window.attachedSheet == nil else {
            return alert.runModal()
        }
        return await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
    }

    private static func secureField(_ placeholder: String) -> NSSecureTextField {
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.placeholderString = placeholder
        return field
    }

    private static func run(_ panel: NSSavePanel) async -> URL? {
        await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }

    /// Xếp các ô từ trên xuống, mỗi ô kèm lề trái; ô chữ và ô nhập kéo hết bề rộng.
    private static func column(_ rows: [(NSView, CGFloat)], width: CGFloat) -> NSView {
        let container = TransferColumnView()
        var y: CGFloat = 0
        for (view, indent) in rows {
            let fullWidth = width - indent
            if let label = view as? NSTextField, !(view is NSSecureTextField), !label.isEditable {
                label.preferredMaxLayoutWidth = fullWidth
            }
            let size = view.fittingSize
            let stretches = view is NSTextField
            view.frame = NSRect(
                x: indent, y: y, width: stretches ? fullWidth : min(size.width, fullWidth), height: size.height)
            container.addSubview(view)
            y += size.height + 6
        }
        container.frame = NSRect(x: 0, y: 0, width: width, height: max(0, y - 6))
        return container
    }

    private static func scrolling(_ content: NSView, maxHeight: CGFloat) -> NSView {
        guard content.frame.height > maxHeight else { return content }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: content.frame.width + 16, height: maxHeight))
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = content
        return scroll
    }

    private static func dayStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }

    private static func message(_ error: any Error) -> String {
        if let error = error as? SettingsTransferError { return error.message }
        return UIText.s("Lỗi đọc ghi tệp: %@", "\(error.localizedDescription)")
    }
}

/// Gốc toạ độ ở góc trên: các dòng xếp từ trên xuống, trong khung cuộn cũng bắt đầu ở đầu.
private final class TransferColumnView: NSView {
    override var isFlipped: Bool { true }
}
