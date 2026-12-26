import CoreModel
import Foundation

/// Câu chứng minh của máy chủ (TM.19 mục 4.1, C1): máy chủ ký bằng mã thiết bị đã cấp lúc ghép, nên chỉ máy chủ thật
/// (hay máy dự phòng có danh sách kèm mã) trả lời đúng được. Máy con chỉ gửi mã thiết bị tới địa chỉ đã chứng minh xong.
///
/// Tệp nguy hiểm: tên trường và chuỗi được ký là hợp đồng giữa hai máy; đổi thì máy bản cũ và mới không còn hiểu nhau.
public enum NodeProof {
    /// Đường hỏi chứng minh.
    public static let path = "/node/prove"
    /// Dòng đầu của chuỗi được ký.
    public static let label = "trinhchieu-node-prove-v1"
    /// Số byte ngẫu nhiên của `nonce` và độ dài base64url không đệm của nó.
    public static let nonceBytes = 32
    public static let nonceLength = 43
    /// Trần thân câu hỏi.
    public static let maxBodyBytes = 1_024
    /// Trần độ dài `addr` đọc được.
    public static let maxAddressLength = 64

    /// Trạng thái máy con theo máy chủ.
    public enum Status: String, Sendable, Hashable, Codable {
        case paired
        case revoked
    }

    /// Chuỗi được ký: tám dòng nối bằng `\n`, không có `\n` cuối.
    public static func message(
        status: Status, nodeID: NodeID, nonce: String, masterID: UUID, term: Int, epoch: UUID, addr: String
    ) -> String {
        [
            label, status.rawValue, nodeID.rawValue.uuidString.lowercased(), nonce, masterID.uuidString.lowercased(),
            String(term), epoch.uuidString.lowercased(), addr,
        ].joined(separator: "\n")
    }

    /// `proof`: base64url không đệm của HMAC-SHA256, khoá là byte UTF-8 của mã thiết bị.
    public static func sign(token: String, message: String) -> String {
        NodeRegistry.base64URL(HMACSHA256.mac(key: Array(token.utf8), message: Array(message.utf8)))
    }

    /// Kiểm một câu trả lời bằng mã thiết bị của máy con, so trong thời gian cố định.
    public static func verify(_ reply: NodeProveReply, nodeID: NodeID, nonce: String, token: String) -> Bool {
        let expected = sign(
            token: token,
            message: message(
                status: reply.status, nodeID: nodeID, nonce: nonce, masterID: reply.masterID, term: reply.term,
                epoch: reply.epoch, addr: reply.addr))
        return NodeConstantTime.equal(expected, reply.proof)
    }

    /// Địa chỉ tìm qua Bonjour phải bằng `addr` máy chủ ký (mục 4.2); địa chỉ gõ tay không so.
    public static func addressMatches(_ addr: String, endpoint: NodeMasterEndpoint) -> Bool {
        guard endpoint.source == .bonjour else {
            return true
        }
        guard let called = normalizedAddress(endpoint.host), let signed = normalizedAddress(addr) else {
            return false
        }
        return called == signed
    }

    /// Câu trả lời `200` của `prove` hợp lệ trọn vẹn: chữ ký đúng mã, đúng `nonce`, đúng `masterID` (khi đã biết), địa
    /// chỉ đạt luật 4.2. Máy chính mở lại dùng hàm này để dò (TM.19 mục 4.5); `NodeClient` kiểm cùng các điều kiện.
    public static func accepted(
        _ body: String, nodeID: NodeID, nonce: String, token: String, masterID: UUID?, endpoint: NodeMasterEndpoint
    ) -> NodeProveReply? {
        guard let reply = NodeProveReply.decode(body), verify(reply, nodeID: nodeID, nonce: nonce, token: token),
            masterID.map({ $0 == reply.masterID }) ?? true, addressMatches(reply.addr, endpoint: endpoint)
        else {
            return nil
        }
        return reply
    }

    /// `nonce` mới từ bộ sinh ngẫu nhiên của hệ thống (máy chính dò lúc mở; `NodeClient` dùng bộ sinh được truyền vào).
    public static func randomNonce() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<nonceBytes).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return NodeRegistry.base64URL(bytes)
    }

    /// `nonce` đúng 43 ký tự base64url.
    public static func isWellFormedNonce(_ nonce: String) -> Bool {
        NodeRegistry.isWellFormedToken(nonce)
    }

    /// Địa chỉ dạng chuẩn để ký và so: IPv4 `a.b.c.d`; IPv6 tám nhóm hex chữ thường không rút gọn, bỏ vùng mạng
    /// (`%en0`); `::ffff:a.b.c.d` ghi thành IPv4. Không phải địa chỉ số (tên máy, rác) thì `nil`.
    public static func normalizedAddress(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("["), text.hasSuffix("]") { text = String(text.dropFirst().dropLast()) }
        guard !text.isEmpty, text.count <= 64 else { return nil }
        if let zone = text.firstIndex(of: "%") { text = String(text[..<zone]) }
        if let v4 = ipv4(text) { return v4 }
        guard let groups = ipv6Groups(text.lowercased()) else { return nil }
        // `::ffff:a.b.c.d`: IPv4 viết kiểu IPv6.
        if groups[0..<5].allSatisfy({ $0 == 0 }), groups[5] == 0xffff {
            return "\(groups[6] >> 8).\(groups[6] & 0xff).\(groups[7] >> 8).\(groups[7] & 0xff)"
        }
        return groups.map { String(format: "%04x", $0) }.joined(separator: ":")
    }

    private static func ipv4(_ text: String) -> String? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        var values: [Int] = []
        for part in parts {
            guard (1...3).contains(part.count), part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(part),
                (0...255).contains(value)
            else {
                return nil
            }
            values.append(value)
        }
        return values.map(String.init).joined(separator: ".")
    }

    private static func ipv6Groups(_ text: String) -> [Int]? {
        guard text.contains(":") else { return nil }
        var body = text
        var tail: [Int] = []
        // Đuôi IPv4 (`::ffff:1.2.3.4`).
        if let last = body.split(separator: ":", omittingEmptySubsequences: false).last, last.contains(".") {
            guard let v4 = ipv4(String(last)) else { return nil }
            let octets = v4.split(separator: ".").compactMap { Int($0) }
            tail = [octets[0] << 8 | octets[1], octets[2] << 8 | octets[3]]
            body = String(body.dropLast(last.count))
            if body.hasSuffix(":"), !body.hasSuffix("::") { body = String(body.dropLast()) }
        }
        let halves = body.components(separatedBy: "::")
        guard halves.count <= 2 else { return nil }
        func parse(_ part: String) -> [Int]? {
            guard !part.isEmpty else { return [] }
            var result: [Int] = []
            for group in part.split(separator: ":", omittingEmptySubsequences: false) {
                guard (1...4).contains(group.count), group.allSatisfy({ $0.isHexDigit }),
                    let value = Int(group, radix: 16)
                else {
                    return nil
                }
                result.append(value)
            }
            return result
        }
        guard let head = parse(halves[0]) else { return nil }
        let rest = halves.count == 2 ? parse(halves[1]) : []
        guard let rest else { return nil }
        let known = head.count + rest.count + tail.count
        if halves.count == 2 {
            guard known < 8 else { return nil }
            return head + [Int](repeating: 0, count: 8 - known) + rest + tail
        }
        guard known == 8 else { return nil }
        return head + tail
    }
}

/// Thân `POST /node/prove`.
public struct NodeProveRequest: Sendable, Hashable, Codable {
    public var nodeID: NodeID
    public var nonce: String

    public init(nodeID: NodeID, nonce: String) {
        self.nodeID = nodeID
        self.nonce = nonce
    }
}

/// Thân `200` của `POST /node/prove`. `term` luôn có (0 khi chưa có nhiệm kỳ).
public struct NodeProveReply: Sendable, Hashable, Codable {
    public var addr: String
    public var epoch: UUID
    public var masterID: UUID
    public var proof: String
    public var status: NodeProof.Status
    public var term: Int

    public init(addr: String, epoch: UUID, masterID: UUID, proof: String, status: NodeProof.Status, term: Int) {
        self.addr = addr
        self.epoch = epoch
        self.masterID = masterID
        self.proof = proof
        self.status = status
        self.term = term
    }

    /// Thân khoan dung: thiếu khoá, `addr` quá dài, `term` ngoài dải, `proof` dài lạ thì `nil` (coi là không hợp lệ).
    public static func decode(_ text: String) -> NodeProveReply? {
        guard let reply = NodeCoding.decode(NodeProveReply.self, from: text), StandbyTerm.isValid(reply.term),
            reply.addr.count <= NodeProof.maxAddressLength, reply.proof.count == NodeRegistry.tokenLength
        else {
            return nil
        }
        return reply
    }
}
