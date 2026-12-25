import Foundation
import NodeSync
import os

/// Dò lúc máy chính mở lại (TM.11 mục 5.4 điều 3): trong 2 giây, máy nào khác đang làm máy chủ cùng `masterID`. Hai đường
/// song song: Bonjour, và địa chỉ đã biết của máy dự phòng. TM.19 mục 4.5 (C1): không đọc `term` trong TXT Bonjour, không
/// gửi mã tới địa chỉ chưa chứng minh. Mỗi địa chỉ phải trả `POST /node/prove` ký bằng mã của mục "máy chính" (mã
/// ``StandbyMasterToken``) mới được tính; rồi mới hỏi `GET /node/term` lấy giờ nhận quyền. Máy dự phòng bản cũ (`404
/// not-found` cho `prove`) ở địa chỉ đã lưu thì hỏi `GET /node/term` như trước. Máy quảng bá cùng `masterID` mà không
/// chứng minh được chỉ ghi nhật ký, không chặn máy này làm máy chủ. Không ném lỗi; mạng hỏng thì trả rỗng.
enum StandbyProbe {
    struct Hit: Sendable {
        var term: Int
        var since: Date?
        var name: String?
        var host: String
        var port: Int
        /// Máy đó trả lời có xác minh (hay là máy dự phòng bản cũ ở địa chỉ đã lưu).
        var isReachable = false

        var found: MasterStartup.Found { MasterStartup.Found(term: term, since: since) }
    }

    /// Cổng của máy chủ web chung: 8717, bận thì cổng kế.
    static let ports = [8717, 8718]
    private static let logger = Logger(.node, "StandbyProbe")

    /// `nodeID`: mã máy con của chính máy này (mục "máy chính" trong danh sách đã gửi máy dự phòng).
    static func run(masterID: UUID, address: String?, token: String?, nodeID: NodeID?) async -> [Hit] {
        guard let token, let nodeID else { return [] }
        let hits = OSAllocatedUnfairLock(initialState: [Hit]())
        let http = NodeHTTP()
        let (endpoints, continuation) = AsyncStream.makeStream(
            of: NodeMasterEndpoint.self, bufferingPolicy: .bufferingNewest(32))
        let browser = NodeMasterBrowser(onFound: { continuation.yield($0) }, onLost: {})
        browser.start()
        if let address, !address.isEmpty {
            for port in ports {
                // Địa chỉ máy dự phòng đã lưu trong cài đặt tính là địa chỉ gõ tay (luật `addr` 4.2).
                var endpoint = NodeMasterEndpoint(masterID: masterID, host: address, port: port)
                endpoint.source = .manual
                continuation.yield(endpoint)
            }
        }
        let worker = Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                for await endpoint in endpoints where endpoint.masterID == masterID {
                    group.addTask {
                        guard
                            let hit = await check(
                                endpoint, masterID: masterID, nodeID: nodeID, token: token, http: http)
                        else { return }
                        hits.withLock { $0.append(hit) }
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

    private static func check(
        _ endpoint: NodeMasterEndpoint, masterID: UUID, nodeID: NodeID, token: String, http: NodeHTTP
    ) async -> Hit? {
        let nonce = NodeProof.randomNonce()
        guard let body = NodeCoding.encodeLine(NodeProveRequest(nodeID: nodeID, nonce: nonce)) else { return nil }
        let prove = NodeRequest(
            id: NodeRequestID(0), endpoint: endpoint, method: "POST", path: NodeProof.path,
            headers: ["Content-Type": "application/json"], body: body)
        guard let reply = await http.send(prove, timeout: MasterStartup.probeTime) else { return nil }
        if reply.status == 200 {
            guard
                let proof = NodeProof.accepted(
                    reply.body, nodeID: nodeID, nonce: nonce, token: token, masterID: masterID, endpoint: endpoint),
                proof.status == .paired
            else {
                logger.warning(
                    "Máy ở \(endpoint.host, privacy: .public) tự nhận là máy chủ nhưng không xác minh được; bỏ qua")
                return nil
            }
            // Đã chứng minh: mới được gửi mã để hỏi giờ nhận quyền.
            let since = await term(endpoint, token: token, http: http)?.since
            return Hit(
                term: proof.term, since: since, name: endpoint.name, host: endpoint.host, port: endpoint.port,
                isReachable: true)
        }
        let code = NodeCoding.decode(NodeErrorBody.self, from: reply.body)?.error
        guard reply.status == 404, code == "not-found", endpoint.source == .manual else {
            if reply.status == 404 {
                logger.warning(
                    "Máy ở \(endpoint.host, privacy: .public) tự nhận là máy chủ nhưng không xác minh được; bỏ qua")
            }
            return nil
        }
        // Máy dự phòng bản cũ ở địa chỉ đã lưu: hỏi như trước TM.19.
        guard let old = await term(endpoint, token: token, http: http), old.masterID == masterID else { return nil }
        return Hit(
            term: old.term, since: old.since, name: endpoint.name, host: endpoint.host, port: endpoint.port,
            isReachable: true)
    }

    private static func term(_ endpoint: NodeMasterEndpoint, token: String, http: NodeHTTP) async -> NodeTermReply? {
        let request = NodeRequest(
            id: NodeRequestID(0), endpoint: endpoint, method: "GET", path: "/node/term",
            headers: ["Authorization": "Bearer " + token])
        guard let reply = await http.send(request, timeout: MasterStartup.probeTime), reply.status == 200 else {
            return nil
        }
        return NodeCoding.decode(NodeTermReply.self, from: reply.body)
    }
}
