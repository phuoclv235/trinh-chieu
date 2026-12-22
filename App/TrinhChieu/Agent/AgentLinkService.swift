import AgentLibrary
import AgentLink
import CoreModel
import Foundation
import Observation
import os

/// Kết nối Claude (TY.1 PR 2): mở ổ cắm Unix `agent/agent.sock` cho cầu `trinhchieu-mcp`, chạy công cụ trên thư viện
/// và trình chiếu. Không mở cổng mạng nào.
///
/// PR 2 chưa có giao diện: chỉ bật khi mở ứng dụng với `-agentLink YES` (để thử), nhóm quyền theo mặc định (Đọc,
/// Soạn, Xem trước; Lên Màn LED tắt), khách được cho phép luôn và ghi nhật ký. PR 3 thay bằng `AppSettings.agentLink`,
/// thẻ "Claude muốn kết nối" và Cài đặt › Claude theo mẫu đã duyệt.
///
/// Độ bền: mọi lỗi của ổ cắm hay một kết nối chỉ ghi nhật ký `agent.*`; công cụ đi cùng đường với phím bấm nên Khoá,
/// Tập dượt áp y như bấm tay.
@MainActor
@Observable
final class AgentLinkService {
    /// Khoá mở thử ở PR 2 (`-agentLink YES`).
    static let launchFlag = "agentLink"

    private(set) var isRunning = false
    private(set) var activity = AgentActivityLog()
    private(set) var problem: String?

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
        AgentLinkSettings(enabled: UserDefaults.standard.bool(forKey: Self.launchFlag))
    }

    /// Gọi khi ứng dụng mở xong thư viện. Không bật thì không làm gì.
    func start(_ environment: AppEnvironment) {
        self.environment = environment
        guard settings.enabled, server == nil else { return }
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
            problem = "Không mở được Kết nối Claude (\(String(describing: error)))."
            logger.error("Không mở được ổ cắm: \(String(describing: error), privacy: .public)")
        }
    }

    func stop() {
        server?.stop()
        server = nil
        isRunning = false
    }

    private func record(_ entry: AgentActivityEntry) {
        activity.append(entry)
        logger.info(
            "\(entry.client, privacy: .public) \(entry.tool, privacy: .public): \(entry.result.rawValue, privacy: .public)"
        )
    }

    // MARK: - Phục vụ AgentToolHost (luồng chính)

    func gate() -> AgentGate {
        AgentGate(settings: settings, locked: environment?.show?.state.isLocked == true)
    }

    func approval(for client: AgentClientInfo) -> AgentApproval {
        // PR 2: khoá thử `-agentLink YES` do người trực tự bật nên cho phép luôn; PR 3 có thẻ hỏi.
        logger.notice("Khách nối: \(client.name, privacy: .public)")
        return .allowed
    }

    func run(_ call: AgentCall, client: AgentClientInfo) async -> AgentToolOutcome {
        guard let environment else { return .ignored("unavailable", AgentLinkText.unavailable) }
        if AgentLibraryTools.handles(call) {
            guard let tools = libraryTools(environment) else {
                return .ignored("unavailable", "Thư viện chưa mở.")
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
                environment.editPlan("Claude") { $0 = plan }
            } else {
                library?.save(plan)
            }
        }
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
