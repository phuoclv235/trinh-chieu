import CoreModel
import Foundation
import LocalWeb

/// Yêu cầu `GET /node/media/<MediaID>` bảng đường đã đọc: mã media và các tiêu đề thô liên quan.
public struct NodeMediaRequest: Sendable, Hashable {
    public var id: MediaID
    /// Tiêu đề `Range` thô.
    public var range: String?
    /// Tiêu đề `If-Range` thô.
    public var ifRange: String?
    /// Tiêu đề `If-None-Match` thô.
    public var ifNoneMatch: String?

    public init(id: MediaID, range: String? = nil, ifRange: String? = nil, ifNoneMatch: String? = nil) {
        self.id = id
        self.range = range
        self.ifRange = ifRange
        self.ifNoneMatch = ifNoneMatch
    }
}

/// Cách trả một yêu cầu tệp media: tầng ứng dụng (TM.5) chỉ việc ghi `status`, `headers` rồi đọc `length` byte từ
/// `offset` của tệp ở nền (khi `length` lớn hơn 0), hoặc ghi `body` (thân lỗi JSON).
public struct NodeMediaReply: Sendable, Hashable {
    public var status: Int
    public var headers: [String: String]
    /// Vị trí đầu đoạn cần đọc trong tệp.
    public var offset: Int
    /// Số byte cần đọc từ tệp; 0 là không có thân tệp (304, 404, 416, tệp rỗng).
    public var length: Int
    /// Thân không phải tệp (lỗi JSON); rỗng khi thân là đoạn tệp.
    public var body: Data

    public init(status: Int, headers: [String: String], offset: Int = 0, length: Int = 0, body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.offset = offset
        self.length = length
        self.body = body
    }
}

/// Quyết định trả lời cho `GET /node/media/<MediaID>`, thuần (giai đoạn 2b, TM.3). Hợp đồng:
/// `docs/giao-thuc-may-con.md` mục "Media".
///
/// - Mã không có trong Danh sách cần có của máy con: `404 {"error":"not-in-manifest"}` (máy con không được tải tệp
///   ngoài danh sách).
/// - `If-None-Match` khớp `etag` (hoặc `*`): `304`.
/// - `If-Range` có mà không khớp `etag`: cả tệp `200`.
/// - `Range` một dải hợp lệ: `206` kèm `Content-Range`; ngoài tệp: `416` kèm `Content-Range: bytes */tổng`; không có
///   hay không hiểu: `200`.
/// Mọi trả lời tệp mang `ETag` (trong ngoặc kép), `Accept-Ranges: bytes`, `Content-Length`.
public enum NodeMediaResponse {
    public static func plan(
        item: MediaManifestItem?,
        rangeHeader: String?,
        ifRange: String?,
        ifNoneMatch: String?
    ) -> NodeMediaReply {
        guard let item else {
            let body = Data((NodeCoding.encodeLine(NodeErrorBody(error: "not-in-manifest")) ?? "{}").utf8)
            var headers = NodeRouter.securityHeaders
            headers["Content-Type"] = "application/json; charset=utf-8"
            headers["Content-Length"] = String(body.count)
            return NodeMediaReply(status: 404, headers: headers, body: body)
        }
        return plan(
            byteCount: item.byteCount, etag: item.etag, rangeHeader: rangeHeader, ifRange: ifRange,
            ifNoneMatch: ifNoneMatch)
    }

    /// Cùng luật cho một tệp bất kỳ đã biết số byte và `etag` (TM.11: tệp thư viện của máy dự phòng).
    static func plan(
        byteCount: Int, etag: String, rangeHeader: String?, ifRange: String?, ifNoneMatch: String?
    ) -> NodeMediaReply {
        let total = max(byteCount, 0)
        var headers = NodeRouter.securityHeaders
        headers["ETag"] = quoted(etag)
        headers["Accept-Ranges"] = "bytes"
        if let ifNoneMatch, matches(list: ifNoneMatch, etag: etag) {
            headers["Content-Length"] = "0"
            return NodeMediaReply(status: 304, headers: headers)
        }
        headers["Content-Type"] = "application/octet-stream"
        var range = HTTPRange.parse(header: rangeHeader, totalBytes: total)
        if let ifRange, unquoted(ifRange) != etag || etag.isEmpty {
            range = .whole
        }
        switch range {
        case .whole:
            headers["Content-Length"] = String(total)
            return NodeMediaReply(status: 200, headers: headers, offset: 0, length: total)
        case .partial(let offset, let length):
            headers["Content-Length"] = String(length)
            headers["Content-Range"] = HTTPRange.contentRange(offset: offset, length: length, totalBytes: total)
            return NodeMediaReply(status: 206, headers: headers, offset: offset, length: length)
        case .unsatisfiable:
            headers["Content-Length"] = "0"
            headers["Content-Range"] = HTTPRange.unsatisfiedContentRange(totalBytes: total)
            return NodeMediaReply(status: 416, headers: headers)
        }
    }

    /// Tiện cho tầng ứng dụng: tra mục trong danh sách rồi quyết định.
    public static func plan(_ request: NodeMediaRequest, manifest: MediaManifest?) -> NodeMediaReply {
        plan(
            item: manifest?.item(request.id), rangeHeader: request.range, ifRange: request.ifRange,
            ifNoneMatch: request.ifNoneMatch)
    }

    /// `ETag` trên dây: trong ngoặc kép.
    public static func quoted(_ etag: String) -> String {
        "\"" + etag + "\""
    }

    /// Bỏ `W/` và ngoặc kép.
    static func unquoted(_ raw: String) -> String {
        var text = Substring(raw.trimmingCharacters(in: .whitespaces))
        if text.hasPrefix("W/") {
            text = text.dropFirst(2)
        }
        if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") {
            text = text.dropFirst().dropLast()
        }
        return String(text)
    }

    /// `If-None-Match`: `*` hoặc danh sách cách nhau dấu phẩy (so yếu, theo chuẩn). Tối đa 32 phần tử.
    static func matches(list: String, etag: String) -> Bool {
        guard !etag.isEmpty else {
            return false
        }
        for part in list.split(separator: ",", omittingEmptySubsequences: true).prefix(32) {
            let value = unquoted(String(part))
            if value == "*" || value == etag {
                return true
            }
        }
        return false
    }
}
