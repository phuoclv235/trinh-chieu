import Foundation
import NodeSync
import os

/// Dò lúc máy chính mở lại (TM.11 mục 5.4 điều 3): trong 2 giây, máy nào khác đang làm máy chủ cùng `masterID`. Hai đường
/// song song: Bonjour (TXT có `term`), và `GET /node/term` tới địa chỉ đã biết của máy dự phòng. Không ném lỗi; mạng hỏng
/// thì trả rỗng.
enum StandbyProbe {
    struct Hit: Sendable {
        var term: Int
        var since: Date?
        var name: String?
        var host: String
        var port: Int
        /// Máy đó trả lời `GET /node/term`; `false` là chỉ còn thấy tên nó trong Bonjour.
        var isReachable = false

        var found: MasterStartup.Found { MasterStartup.Found(term: term, since: since) }
    }

    /// Cổng của máy chủ web chung: 8717, bận thì cổng kế.
    static let ports = [8717, 8718]

    static func run(masterID: UUID, address: String?, token: String?) async -> [Hit] {
        let hits = OSAllocatedUnfairLock(initialState: [Hit]())
        let http = NodeHTTP()
        let (endpoints, continuation) = AsyncStream.makeStream(
            of: NodeMasterEndpoint.self, bufferingPolicy: .bufferingNewest(32))
        let browser = NodeMasterBrowser(onFound: { continuation.yield($0) }, onLost: {})
        browser.start()
        if let address, !address.isEmpty {
            for port in ports {
                continuation.yield(NodeMasterEndpoint(masterID: masterID, host: address, port: port))
            }
        }
        let worker = Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                for await endpoint in endpoints where endpoint.masterID == masterID {
                    if let term = endpoint.term, term > 0 {
                        let hit = Hit(
                            term: term, since: nil, name: endpoint.name, host: endpoint.host, port: endpoint.port)
                        hits.withLock { $0.append(hit) }
                    }
                    guard let token else { continue }
                    group.addTask {
                        guard let reply = await ask(endpoint, token: token, http: http), reply.masterID == masterID
                        else { return }
                        // Có giờ nhận quyền nên đứng trước bản chỉ thấy qua Bonjour.
                        let hit = Hit(
                            term: reply.term, since: reply.since, name: endpoint.name, host: endpoint.host,
                            port: endpoint.port, isReachable: true)
                        hits.withLock { $0.insert(hit, at: 0) }
                    }
                }
            }
        }
        try? await Task.sleep(for: .seconds(MasterStartup.probeTime))
        browser.stop()
        continuation.finish()
        worker.cancel()
        http.invalidate()
        return hits.withLock { $0 }
    }

    private static func ask(_ endpoint: NodeMasterEndpoint, token: String, http: NodeHTTP) async -> NodeTermReply? {
        let request = NodeRequest(
            id: NodeRequestID(0), endpoint: endpoint, method: "GET", path: "/node/term",
            headers: ["Authorization": "Bearer " + token])
        guard let reply = await http.send(request, timeout: MasterStartup.probeTime), reply.status == 200 else {
            return nil
        }
        return NodeCoding.decode(NodeTermReply.self, from: reply.body)
    }
}
