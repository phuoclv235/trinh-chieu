import Foundation
import Network
import NodeSync
import os

/// Tìm máy chủ bằng Bonjour (TM.6): `NWBrowser` kiểu `_trinhchieu-node._tcp` kèm bản ghi TXT (`masterID`, `name`,
/// `proto`, đọc bằng `NodeBonjour.parse`), rồi mở thử một kết nối TCP tới dịch vụ để lấy địa chỉ và cổng thật (ưu tiên
/// IPv4) cho `URLSession`. Mọi việc chạy trên hàng đợi riêng; chỉ ``NodeMasterEndpoint`` (giá trị `Sendable`) ra ngoài.
/// Trình duyệt hỏng (mạng đổi, quyền mạng nội bộ bị tắt) thì tự mở lại sau 5 giây; không bao giờ ném lỗi.
final class NodeMasterBrowser: @unchecked Sendable {
    /// Hỏi địa chỉ một dịch vụ tối đa chừng này giây.
    static let resolveTimeout: TimeInterval = 5
    static let restartDelay: TimeInterval = 5
    /// Hỏi địa chỉ không ra (máy chủ chưa nghe, mạng đang đổi) thì hỏi lại sau chừng này giây, khi dịch vụ còn thấy (C5).
    static let resolveRetryDelay: TimeInterval = 5

    private let queue = DispatchQueue(label: "app.trinhchieu.node.browse", qos: .utility)
    private let logger = Logger(.node, "NodeMasterBrowser")
    private let onFound: @Sendable (NodeMasterEndpoint) -> Void
    private let onLost: @Sendable () -> Void
    // Mọi biến dưới đây chỉ đụng trên `queue`.
    private var browser: NWBrowser?
    private var results: [String: NWBrowser.Result] = [:]
    private var resolving: [String: NWConnection] = [:]
    /// Lượt hỏi địa chỉ hiện tại của từng dịch vụ (bỏ kết quả của lượt cũ).
    private var tokens: [String: UInt64] = [:]
    private var nextToken: UInt64 = 0
    private var stopped = false

    init(onFound: @escaping @Sendable (NodeMasterEndpoint) -> Void, onLost: @escaping @Sendable () -> Void) {
        self.onFound = onFound
        self.onLost = onLost
    }

    /// Bắt đầu tìm; đang tìm thì hỏi lại địa chỉ mọi máy chủ đang thấy (`NodeClient` vừa cần máy chủ).
    func start() {
        queue.async { [self] in
            stopped = false
            if browser == nil {
                makeBrowser()
            } else {
                for (key, result) in results {
                    resolve(key: key, result: result)
                }
            }
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            browser?.cancel()
            browser = nil
            for connection in resolving.values {
                connection.cancel()
            }
            resolving = [:]
            tokens = [:]
            results = [:]
        }
    }

    // MARK: - Trên hàng đợi

    private func makeBrowser() {
        let parameters = NWParameters()
        parameters.includePeerToPeer = false
        let browser = NWBrowser(
            for: .bonjourWithTXTRecord(type: NodeBonjour.serviceType, domain: nil), using: parameters)
        // Trình duyệt chạy trên `queue`: hai hàm gọi lại đã ở đúng hàng đợi, không chuyển giá trị Network đi đâu.
        browser.stateUpdateHandler = { [weak self] state in
            self?.browserState(state)
        }
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.resultsChanged(results)
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    private func browserState(_ state: NWBrowser.State) {
        switch state {
        case .failed(let error):
            logger.warning("Tìm máy chủ lỗi: \(String(describing: error), privacy: .public); thử lại sau 5 giây")
            browser?.cancel()
            browser = nil
            queue.asyncAfter(deadline: .now() + Self.restartDelay) { [weak self] in
                guard let self, !self.stopped, self.browser == nil else { return }
                self.makeBrowser()
            }
        default:
            break
        }
    }

    private func resultsChanged(_ fresh: Set<NWBrowser.Result>) {
        var next: [String: NWBrowser.Result] = [:]
        for result in fresh {
            next[Self.key(result.endpoint)] = result
        }
        // C5: dịch vụ cũ mà bản ghi đổi (địa chỉ, giao diện mạng, TXT) cũng hỏi lại địa chỉ, không chỉ dịch vụ mới.
        let added = next.filter { results[$0.key] != $0.value }
        let removed = results.keys.filter { next[$0] == nil }
        results = next
        for key in removed {
            resolving.removeValue(forKey: key)?.cancel()
            tokens[key] = nil
        }
        for (key, result) in added {
            resolve(key: key, result: result)
        }
        if next.isEmpty, !removed.isEmpty {
            onLost()
        }
    }

    private static func key(_ endpoint: NWEndpoint) -> String {
        if case .service(let name, let type, let domain, _) = endpoint {
            return "\(name).\(type).\(domain)"
        }
        return String(describing: endpoint)
    }

    private func resolve(key: String, result: NWBrowser.Result) {
        var txt: [String: String] = [:]
        if case .bonjour(let record) = result.metadata {
            txt = record.dictionary
        }
        let info = NodeBonjour.parse(txt)
        var serviceName: String?
        if case .service(let name, _, _, _) = result.endpoint {
            serviceName = name
        }
        let name = info.name ?? serviceName
        resolving.removeValue(forKey: key)?.cancel()
        let parameters = NWParameters.tcp
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ip.version = .v4
        }
        let connection = NWConnection(to: result.endpoint, using: parameters)
        nextToken &+= 1
        let token = nextToken
        resolving[key] = connection
        tokens[key] = token
        let masterID = info.masterID
        let term = info.term
        // Kết nối chạy trên `queue`: hàm gọi lại đã ở đúng hàng đợi.
        connection.stateUpdateHandler = { [weak self] state in
            self?.connectionState(state, key: key, token: token, masterID: masterID, name: name, term: term)
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + Self.resolveTimeout) { [weak self] in
            guard let self, self.tokens[key] == token, let connection = self.resolving[key] else { return }
            connection.cancel()
            self.resolving[key] = nil
            self.tokens[key] = nil
            self.retryResolve(key: key)
        }
    }

    /// Hỏi lại địa chỉ một dịch vụ còn thấy sau ``resolveRetryDelay`` (C5): một lần hỏi hỏng không để máy con đứng mãi ở
    /// "đang tìm máy chủ".
    private func retryResolve(key: String) {
        queue.asyncAfter(deadline: .now() + Self.resolveRetryDelay) { [weak self] in
            guard let self, !self.stopped, self.resolving[key] == nil, let result = self.results[key] else { return }
            self.resolve(key: key, result: result)
        }
    }

    private func connectionState(
        _ state: NWConnection.State, key: String, token: UInt64, masterID: UUID?, name: String?, term: Int?
    ) {
        guard tokens[key] == token, let connection = resolving[key] else { return }
        switch state {
        case .ready:
            let endpoint = connection.currentPath?.remoteEndpoint
            connection.cancel()
            resolving[key] = nil
            tokens[key] = nil
            guard let endpoint, case .hostPort(let host, let port) = endpoint, let text = Self.text(host) else {
                return
            }
            onFound(
                NodeMasterEndpoint(
                    masterID: masterID, name: name, host: text, port: Int(port.rawValue), term: term))
        case .failed:
            connection.cancel()
            resolving[key] = nil
            tokens[key] = nil
            retryResolve(key: key)
        case .cancelled:
            resolving[key] = nil
            tokens[key] = nil
        default:
            break
        }
    }

    /// Địa chỉ dạng chữ: IPv4 "a.b.c.d"; IPv6 nhóm hex kèm vùng mạng (`%en0`) khi có.
    static func text(_ host: NWEndpoint.Host) -> String? {
        switch host {
        case .ipv4(let address):
            let bytes = [UInt8](address.rawValue)
            guard bytes.count == 4 else { return nil }
            return bytes.map(String.init).joined(separator: ".")
        case .ipv6(let address):
            let bytes = [UInt8](address.rawValue)
            guard bytes.count == 16 else { return nil }
            let groups = stride(from: 0, to: 16, by: 2).map { index in
                String(UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1]), radix: 16)
            }
            let zone = address.interface.map { "%" + $0.name } ?? ""
            return groups.joined(separator: ":") + zone
        case .name(let name, _):
            return name.isEmpty ? nil : name
        @unknown default:
            return nil
        }
    }
}
