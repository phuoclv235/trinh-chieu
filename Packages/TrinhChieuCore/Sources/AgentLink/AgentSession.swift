import Foundation

/// Một kết nối MCP (TY.1 mục 5): đọc từng dòng JSON-RPC, trả các dòng trả lời.
///
/// Không ném lỗi, không đụng mạng hay tệp. Dòng hỏng nhận lỗi JSON-RPC; thông báo không có trả lời. Mọi lệnh đi qua
/// thứ tự kiểm: bật công tắc → bạn cho phép → công cụ có → nhóm bật → hạn mức → đối số → Khoá → chạy.
public actor AgentSession {
    public typealias ActivitySink = @Sendable (AgentActivityEntry) -> Void

    private let host: any AgentToolHost
    private let serverVersion: String
    private let now: @Sendable () -> Date
    private let onActivity: ActivitySink

    private var initialized = false
    private var negotiatedVersion: String?
    private var client = AgentClientInfo(name: "")
    private var limiter = AgentRateLimiter()
    private var addedItems: Set<AgentPlanItemRef> = []

    public init(
        host: any AgentToolHost, serverVersion: String, now: @escaping @Sendable () -> Date = { Date() },
        onActivity: @escaping ActivitySink = { _ in }
    ) {
        self.host = host
        self.serverVersion = serverVersion
        self.now = now
        self.onActivity = onActivity
    }

    /// Khách đã tự khai khi `initialize` (hay trong `_meta` của yêu cầu gần nhất).
    public var clientInfo: AgentClientInfo { client }
    public var protocolVersion: String? { negotiatedVersion }

    /// Xử lý một dòng. Trả rỗng với thông báo, trả lời của khách, dòng trắng.
    public func handle(line: String) async -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard let message = AgentJSON.parse(trimmed) else {
            return [AgentRPC.error(id: .null, code: AgentRPCCode.parseError, message: "JSON hỏng").line()]
        }
        guard case .object(let object) = message else {
            return [
                AgentRPC.error(id: .null, code: AgentRPCCode.invalidRequest, message: "Không nhận mảng hay giá trị lẻ")
                    .line()
            ]
        }
        guard let reply = await handle(object) else { return [] }
        return [reply.line()]
    }

    // MARK: Điều phối

    func handle(_ object: [String: AgentJSON]) async -> AgentJSON? {
        let id = object["id"]
        guard object["jsonrpc"]?.stringValue == "2.0", let method = object["method"]?.stringValue else {
            // Trả lời của khách (có `result` hay `error`, không có `method`): ta chưa gửi yêu cầu nào, bỏ qua.
            if object["method"] == nil, object["result"] != nil || object["error"] != nil {
                return nil
            }
            return AgentRPC.error(id: Self.echo(id), code: AgentRPCCode.invalidRequest, message: "Yêu cầu sai dạng")
        }
        guard let id else {
            // Thông báo: `notifications/initialized`, `notifications/cancelled`… không trả lời.
            return nil
        }
        guard Self.isValidID(id) else {
            return AgentRPC.error(id: .null, code: AgentRPCCode.invalidRequest, message: "id phải là chuỗi hay số")
        }
        let params = object["params"]
        if case .array? = params {
            return AgentRPC.error(id: id, code: AgentRPCCode.invalidParams, message: "params phải là đối tượng")
        }

        // Đời không bắt tay: phiên bản nằm trong `_meta` của từng yêu cầu.
        var stateless = false
        if let meta = params?["_meta"]?.objectValue, let requested = meta[AgentMetaKey.protocolVersion]?.stringValue {
            guard AgentProtocolVersion.stateless.contains(requested) else {
                return AgentRPC.error(
                    id: id, code: AgentRPCCode.unsupportedProtocolVersion, message: "Không phục vụ phiên bản này",
                    data: [
                        "supported": .array(AgentProtocolVersion.supported.map { .string($0) }),
                        "requested": .string(requested),
                    ])
            }
            stateless = true
            if let info = meta[AgentMetaKey.clientInfo] {
                client = AgentClientInfo(json: info)
            }
        }

        switch method {
        case "initialize":
            return initialize(id: id, params: params)
        case "ping":
            return finish(id: id, [:], stateless: stateless)
        case "server/discover":
            return finish(id: id, discoverResult(), stateless: true)
        case "tools/list", "tools/call":
            guard initialized || stateless else {
                return AgentRPC.error(id: id, code: AgentRPCCode.invalidRequest, message: "Cần initialize trước")
            }
            if let refusal = await admission(id: id) {
                return refusal
            }
            if method == "tools/list" {
                let groups = await host.gate().settings.groups
                let tools = AgentToolCatalog.tools(in: groups).map(\.json)
                return finish(id: id, ["tools": .array(tools)], stateless: stateless)
            }
            return await callTool(id: id, params: params, stateless: stateless)
        default:
            return AgentRPC.error(id: id, code: AgentRPCCode.methodNotFound, message: "Không có phương thức \(method)")
        }
    }

    func initialize(id: AgentJSON, params: AgentJSON?) -> AgentJSON {
        guard !initialized else {
            return AgentRPC.error(id: id, code: AgentRPCCode.invalidRequest, message: "Đã initialize")
        }
        let version = AgentProtocolVersion.negotiate(requested: params?["protocolVersion"]?.stringValue)
        initialized = true
        negotiatedVersion = version
        client = AgentClientInfo(json: params?["clientInfo"])
        return AgentRPC.result(
            id: id,
            [
                "protocolVersion": .string(version),
                "capabilities": Self.capabilities,
                "serverInfo": AgentServerInfo.json(version: serverVersion),
                "instructions": .string(AgentLinkText.instructions),
            ])
    }

    func discoverResult() -> AgentJSON {
        [
            "supportedVersions": .array(AgentProtocolVersion.supported.map { .string($0) }),
            "capabilities": Self.capabilities,
            "instructions": .string(AgentLinkText.instructions),
            "_meta": [AgentMetaKey.serverInfo: AgentServerInfo.json(version: serverVersion)],
        ]
    }

    static let capabilities: AgentJSON = ["tools": ["listChanged": false]]

    /// Công tắc tổng và lời cho phép của bạn. `nil` là cho qua.
    func admission(id: AgentJSON) async -> AgentJSON? {
        let gate = await host.gate()
        guard gate.settings.enabled else {
            return AgentRPC.error(id: id, code: AgentRPCCode.serverError, message: AgentLinkText.unavailable)
        }
        switch await host.approval(for: client) {
        case .allowed:
            return nil
        case .pending:
            return AgentRPC.error(id: id, code: AgentRPCCode.serverError, message: AgentLinkText.pendingApproval)
        case .denied:
            return AgentRPC.error(id: id, code: AgentRPCCode.serverError, message: AgentLinkText.denied)
        }
    }

    func callTool(id: AgentJSON, params: AgentJSON?, stateless: Bool) async -> AgentJSON {
        guard let name = params?["name"]?.stringValue else {
            return AgentRPC.error(id: id, code: AgentRPCCode.invalidParams, message: "Thiếu name")
        }
        guard let tool = AgentToolCatalog.tool(named: name) else {
            return AgentRPC.error(
                id: id, code: AgentRPCCode.invalidParams, message: "\(AgentLinkText.unknownTool) (\(name))")
        }
        let gate = await host.gate()
        guard gate.settings.groups.contains(tool.group) else {
            return refuse(
                id: id, tool: tool, stateless: stateless, reason: "permission", AgentLinkText.groupOff(tool.group))
        }
        guard limiter.admit(tool.group, at: now().timeIntervalSinceReferenceDate) else {
            return refuse(id: id, tool: tool, stateless: stateless, reason: "rate-limited", AgentLinkText.rateLimited)
        }
        let call: AgentCall
        do {
            call = try AgentCall.parse(tool: tool, arguments: params?["arguments"])
        } catch {
            return refuse(
                id: id, tool: tool, stateless: stateless, reason: "bad-arguments", AgentLinkText.badArguments(error))
        }
        if gate.locked, tool.group.blockedWhenLocked {
            return refuse(id: id, tool: tool, stateless: stateless, reason: "locked", AgentLinkText.locked)
        }
        if case .removePlanItem(let planID, let itemID) = call,
            !addedItems.contains(AgentPlanItemRef(planID: planID, itemID: itemID))
        {
            return refuse(
                id: id, tool: tool, stateless: stateless, reason: "not-added-here", AgentLinkText.notAddedHere)
        }

        let outcome = await host.run(call, client: client)
        addedItems.formUnion(outcome.addedItems)
        if case .removePlanItem(let planID, let itemID) = call, !outcome.isError {
            addedItems.remove(AgentPlanItemRef(planID: planID, itemID: itemID))
        }
        let result: AgentActivityEntry.Result
        switch outcome.kind {
        case .done: result = .done
        case .ignored: result = .ignored
        case .failed: result = .failed
        }
        record(tool, result, outcome.text)
        return finish(id: id, Self.toolResult(outcome), stateless: stateless)
    }

    func refuse(id: AgentJSON, tool: AgentTool, stateless: Bool, reason: String, _ text: String) -> AgentJSON {
        record(tool, .refused, text)
        return finish(id: id, Self.toolResult(.ignored(reason, text)), stateless: stateless)
    }

    func record(_ tool: AgentTool, _ result: AgentActivityEntry.Result, _ summary: String) {
        onActivity(
            AgentActivityEntry(
                time: now(), client: client.name, tool: tool.name.rawValue, result: result,
                summary: String(summary.prefix(160))))
    }

    func finish(id: AgentJSON, _ result: AgentJSON, stateless: Bool) -> AgentJSON {
        guard stateless, case .object(var object) = result else {
            return AgentRPC.result(id: id, result)
        }
        object["resultType"] = "complete"
        return AgentRPC.result(id: id, .object(object))
    }

    // MARK: Kết quả công cụ

    /// `content` chữ (cắt ở 64 KiB), `structuredContent` (bỏ nếu quá 4 lần trần chữ), `isError`.
    static func toolResult(_ outcome: AgentToolOutcome) -> AgentJSON {
        var text = outcome.text
        var truncated = false
        if text.utf8.count > AgentLimits.maxResultTextBytes {
            text = String(decoding: text.utf8.prefix(AgentLimits.maxResultTextBytes), as: UTF8.self)
            truncated = true
        }
        var structured = outcome.structured
        if structured.line().utf8.count > AgentLimits.maxResultTextBytes * 4 {
            structured = ["truncated": true]
            truncated = true
        }
        if truncated, case .object(var object) = structured {
            object["truncated"] = true
            structured = .object(object)
        }
        var result: [String: AgentJSON] = [
            "content": [["type": "text", "text": .string(text)]],
            "isError": .bool(outcome.isError),
        ]
        if case .object = structured {
            result["structuredContent"] = structured
        }
        return .object(result)
    }

    static func isValidID(_ id: AgentJSON) -> Bool {
        switch id {
        case .string, .integer, .number: true
        default: false
        }
    }

    static func echo(_ id: AgentJSON?) -> AgentJSON {
        guard let id, isValidID(id) else { return .null }
        return id
    }
}
