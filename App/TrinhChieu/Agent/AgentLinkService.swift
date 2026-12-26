import AgentLibrary
import AgentLink
import CoreModel
import Foundation
import Observation
import os

/// Kết nối Claude (TY.1): mở ổ cắm Unix `agent/agent.sock` cho cầu `trinhchieu-mcp`, chạy công cụ trên thư viện và
/// trình chiếu. Không mở cổng mạng nào.
///
/// Bật tắt và nhóm quyền theo `AppSettings.agentLink` (Cài đặt › Claude, mẫu `design/settings-claude.html` phương án A,
/// Phuoc duyệt 2026-12-23). Lần đầu một khách nối, màn điều khiển hiện thẻ "… muốn kết nối" (``AgentApprovalCard``):
/// chưa bấm thì mọi lệnh nhận lời "Đang chờ bạn bấm Cho phép".
///
/// Độ bền: mọi lỗi của ổ cắm hay một kết nối chỉ ghi nhật ký `agent.*`; công cụ đi cùng đường với phím bấm nên Khoá,
/// Tập dượt áp y như bấm tay.
@MainActor
@Observable
final class AgentLinkService {
    /// Một khách đã nối trong lần chạy này (tên do khách tự khai).
    struct Guest: Identifiable, Hashable {
        var name: String
        var version: String?
        var lastSeen: Date
        var id: String { name }
    }

    private(set) var isRunning = false
    private(set) var activity = AgentActivityLog()
    private(set) var problem: String?
    /// Khách đang chờ bạn bấm Cho phép hay Từ chối (thẻ ở màn điều khiển). Mỗi lần một khách.
    private(set) var pendingClient: AgentClientInfo?
    /// Khách mới xin kết nối khi thẻ đang hỏi khách khác: hiện lần lượt ngay sau khi bạn trả lời thẻ trước.
    @ObservationIgnored private var waitingClients: [AgentClientInfo] = []
    /// Khách đã thấy trong lần chạy này, theo tên.
    private(set) var guests: [String: Guest] = [:]
    /// Cho phép, từ chối chỉ trong lần chạy này (không bấm "Luôn cho phép").
    private(set) var allowedThisRun: Set<String> = []
    private(set) var deniedThisRun: Set<String> = []

    @ObservationIgnored private let logger = Logger(.agent, "AgentLink")
    @ObservationIgnored private weak var environment: AppEnvironment?
    @ObservationIgnored private var server: AgentSocketServer?
    @ObservationIgnored private var tools: AgentLibraryTools?
    @ObservationIgnored private var toolsLibraryID: ObjectIdentifier?

    /// Thư mục `agent/` trong `Application Support/TrinhChieu`.
    nonisolated static var directory: URL {
        AgentPaths.supportDirectory(home: FileManager.default.homeDirectoryForCurrentUser)
            .appendingPathComponent(AgentPaths.directory, isDirectory: true)
    }

    /// Đường tới cầu trong gói ứng dụng (`Contents/Helpers/trinhchieu-mcp`).
    nonisolated static var relayPath: String {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/trinhchieu-mcp").path
    }

    var settings: AgentLinkSettings {
        environment?.settings.value.agentLink ?? .off
    }

    /// Số kết nối đang mở (đã qua lời chào). Đọc trực tiếp từ máy nghe, không theo dõi được: giao diện tự đọc lại.
    var connectionCount: Int { server?.connectionCount ?? 0 }

    /// Gọi khi ứng dụng mở xong thư viện.
    func start(_ environment: AppEnvironment) {
        self.environment = environment
        apply()
    }

    /// Mở hay đóng ổ cắm cho khớp công tắc. Gọi sau mỗi lần đổi `AppSettings.agentLink`.
    func apply() {
        guard environment != nil else { return }
        if settings.enabled {
            if server == nil { open() }
        } else if server != nil {
            stop()
            logger.notice("Kết nối Claude đã tắt")
        }
    }

    /// Đổi cài đặt rồi áp ngay.
    func update(_ change: (inout AgentLinkSettings) -> Void) {
        guard let environment else { return }
        var value = environment.settings.value.agentLink
        change(&value)
        guard value != environment.settings.value.agentLink else { return }
        environment.settings.value.agentLink = value
        apply()
    }

    /// "Đổi mã": đóng rồi mở lại ổ cắm với mã mới; khách đang nối phải nối lại.
    func regenerateToken() {
        guard server != nil else { return }
        stop()
        open()
        logger.notice("Đã đổi mã Kết nối Claude")
    }

    func stop() {
        server?.stop()
        server = nil
        isRunning = false
        pendingClient = nil
        waitingClients = []
    }

    private func open() {
        let host = AppAgentToolHost(service: self)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let logger = self.logger
        let server = AgentSocketServer(
            directory: Self.directory.path,
            makeSession: {
                AgentSession(
                    host: host, serverVersion: version,
                    onActivity: { entry in Task { @MainActor [weak self] in self?.record(entry) } })
            },
            onEvent: { line in logger.notice("\(line, privacy: .public)") })
        do {
            try server.start()
            self.server = server
            isRunning = true
            problem = nil
            logger.notice("Kết nối Claude đang bật (chỉ máy này, không cổng mạng)")
        } catch {
            isRunning = false
            problem = String(
                localized:
                    "Không mở được Kết nối Claude. Bạn tắt rồi bật lại công tắc; vẫn lỗi thì khởi động lại Hệ thống.")
            logger.error("Không mở được ổ cắm: \(String(describing: error), privacy: .public)")
        }
    }

    private func record(_ entry: AgentActivityEntry) {
        activity.append(entry)
        logger.info(
            "\(entry.client, privacy: .public) \(entry.tool, privacy: .public): \(entry.result.rawValue, privacy: .public)"
        )
    }

    // MARK: - Cho phép khách

    /// Trả lời thẻ "… muốn kết nối". `always` thì ghi vào cài đặt (lần sau không hỏi).
    func respond(allow: Bool, always: Bool) {
        guard let client = pendingClient else { return }
        pendingClient = nil
        if allow {
            deniedThisRun.remove(client.name)
            if always {
                update { settings in
                    if !settings.trustedClients.contains(client.name) {
                        settings.trustedClients.append(client.name)
                    }
                }
            } else {
                allowedThisRun.insert(client.name)
            }
            logger.notice("Cho phép khách \(client.name, privacy: .public)\(always ? " (luôn)" : "", privacy: .public)")
        } else {
            deniedThisRun.insert(client.name)
            logger.notice("Từ chối khách \(client.name, privacy: .public)")
        }
        showNextWaiting()
    }

    /// Đưa khách kế tiếp trong hàng lên thẻ, bỏ qua khách đã có lời (cùng tên với khách vừa trả lời).
    private func showNextWaiting() {
        while !waitingClients.isEmpty {
            let next = waitingClients.removeFirst()
            if isDecided(next.name) { continue }
            pendingClient = next
            logger.notice("Khách mới xin kết nối: \(next.name, privacy: .public)")
            return
        }
    }

    private func isDecided(_ name: String) -> Bool {
        settings.trustedClients.contains(name) || allowedThisRun.contains(name) || deniedThisRun.contains(name)
    }

    /// "Gỡ" ở danh sách khách: bỏ "Luôn cho phép" và lời đã trả trong lần chạy này; lần nối sau hỏi lại.
    func forget(_ name: String) {
        update { $0.trustedClients.removeAll { $0 == name } }
        allowedThisRun.remove(name)
        deniedThisRun.remove(name)
        waitingClients.removeAll { $0.name == name }
        guests[name] = nil
    }

    /// Cách Hệ thống đang đối xử với một khách, cho dòng mô tả ở danh sách khách.
    func standing(of name: String) -> String {
        if settings.trustedClients.contains(name) { return "luôn cho phép" }
        if allowedThisRun.contains(name) { return "cho phép tới khi thoát Hệ thống" }
        if deniedThisRun.contains(name) { return "đã từ chối" }
        return String(localized: "chờ bạn cho phép")
    }

    /// Mọi khách nên hiện: đã thấy trong lần chạy này, cộng khách "Luôn cho phép" từ trước.
    var knownGuests: [Guest] {
        var list = guests
        for name in settings.trustedClients where list[name] == nil {
            list[name] = Guest(name: name, version: nil, lastSeen: .distantPast)
        }
        return list.values.sorted { ($0.lastSeen, $0.name) > ($1.lastSeen, $1.name) }
    }

    // MARK: - Cài vào Claude

    /// Tệp cấu hình của Claude Desktop trên máy này.
    nonisolated static var claudeDesktopConfig: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }

    /// Lệnh cho Claude Code, theo đúng chỗ ứng dụng đang nằm.
    nonisolated static var claudeCodeCommand: String {
        AgentClientConfig.claudeCodeCommand(relayPath: relayPath)
    }

    /// Thêm mục `trinhchieu` vào cấu hình Claude Desktop, giữ bản `.bak` của tệp cũ. Chạy ở luồng nền; trả câu báo cho
    /// bạn (thành công hay lỗi), không ném lỗi.
    nonisolated static func installClaudeDesktop() async -> (ok: Bool, message: String) {
        let url = claudeDesktopConfig
        let relay = relayPath
        return await Task.detached(priority: .userInitiated) { () -> (ok: Bool, message: String) in
            let files = FileManager.default
            let existing = files.fileExists(atPath: url.path) ? (try? Data(contentsOf: url)) : nil
            if files.fileExists(atPath: url.path), existing == nil {
                return (
                    false,
                    String(
                        localized:
                            "Không đọc được tệp cấu hình của Claude Desktop. Bạn mở Claude Desktop › Settings › Developer để sửa tay."
                    )
                )
            }
            let merged: Data
            do {
                merged = try AgentClientConfig.mergeClaudeDesktop(existing: existing, relayPath: relay)
            } catch {
                return (
                    false,
                    String(
                        localized:
                            "Tệp cấu hình của Claude Desktop không đúng dạng JSON nên Hệ thống không ghi đè. Bạn mở tệp sửa tay rồi thử lại."
                    )
                )
            }
            do {
                try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                if let existing {
                    try existing.write(to: url.appendingPathExtension("bak"), options: .atomic)
                }
                try merged.write(to: url, options: .atomic)
            } catch {
                return (
                    false,
                    UIText.s("Không ghi được tệp cấu hình của Claude Desktop (%@).", "\(error.localizedDescription)")
                )
            }
            return (
                true,
                UIText.s(
                    "Đã thêm \"%@\" vào Claude Desktop. Bạn thoát hẳn Claude Desktop rồi mở lại.",
                    "\(AgentPaths.serverKey)")
            )
        }.value
    }

    // MARK: - Phục vụ AgentToolHost (luồng chính)

    func gate() -> AgentGate {
        AgentGate(settings: settings, locked: environment?.show?.state.isLocked == true)
    }

    func approval(for client: AgentClientInfo) -> AgentApproval {
        guests[client.name] = Guest(name: client.name, version: client.version, lastSeen: Date())
        if settings.trustedClients.contains(client.name) || allowedThisRun.contains(client.name) { return .allowed }
        if deniedThisRun.contains(client.name) { return .denied }
        if pendingClient == nil {
            pendingClient = client
            logger.notice("Khách mới xin kết nối: \(client.name, privacy: .public)")
        } else if pendingClient?.name != client.name, !waitingClients.contains(where: { $0.name == client.name }) {
            waitingClients.append(client)
            logger.notice("Khách mới chờ thẻ: \(client.name, privacy: .public)")
        }
        return .pending
    }

    func run(_ call: AgentCall, client: AgentClientInfo) async -> AgentToolOutcome {
        guard let environment else { return .ignored("unavailable", AgentLinkText.unavailable) }
        if AgentLibraryTools.handles(call) {
            guard let tools = libraryTools(environment) else {
                return .ignored("unavailable", String(localized: "Thư viện chưa mở."))
            }
            return await tools.run(call)
        }
        return AgentShowTools.run(call, environment: environment)
    }

    /// Công cụ thư viện cho thư viện đang mở; đổi thư viện thì dựng lại.
    private func libraryTools(_ environment: AppEnvironment) -> AgentLibraryTools? {
        guard let library = environment.library else { return nil }
        let id = ObjectIdentifier(library)
        if let tools, toolsLibraryID == id { return tools }
        let made = AgentLibraryTools(
            library: library, bible: environment.bible,
            defaultTranslation: { [weak environment] in
                environment?.settings.value.defaultTranslation ?? AgentShowTools.fallbackTranslation
            })
        made.savePlan = { [weak environment, weak library] plan in
            guard let environment else {
                library?.save(plan)
                return
            }
            // Chương trình đang mở đi qua trình sửa của nó: cột Chương trình thấy ngay và ⌘Z hoàn tác được.
            if environment.activePlan?.id == plan.id {
                environment.editPlan(String(localized: "Thay đổi của Claude")) { $0 = plan }
            } else {
                library?.save(plan)
            }
        }
        // Thay đổi ngoài chương trình đang mở (chương trình mới, bài mới, chương trình khác): ghi để ⌘Z gỡ được (K7).
        made.onChange = { [weak environment] change in environment?.noteAgentChange(change) }
        tools = made
        toolsLibraryID = id
        return made
    }
}

/// Cầu từ luồng của phiên sang luồng chính. `AgentLinkService` thuộc luồng chính nên gửi qua lại an toàn.
struct AppAgentToolHost: AgentToolHost {
    let service: AgentLinkService

    func gate() async -> AgentGate { await service.gate() }

    func approval(for client: AgentClientInfo) async -> AgentApproval { await service.approval(for: client) }

    func run(_ call: AgentCall, client: AgentClientInfo) async -> AgentToolOutcome {
        await service.run(call, client: client)
    }
}
