import Foundation

/// Dòng trạng thái và tiêu đề của một trả lời HTTP/1.1 (giai đoạn 5, X3), dùng chung cho tầng mạng của mọi trang.
public enum HTTPHead {
    /// Phần đầu để ghi ra trước thân. `contentLength` `nil` là luồng (SSE): giữ kết nối, không có `Content-Length`;
    /// có độ dài thì đóng kết nối sau thân (mỗi kết nối một yêu cầu, đơn giản và có trần).
    public static func data(status: Int, headers: [String: String], contentLength: Int?) -> Data {
        var all: [String: String] = [:]
        for (key, value) in headers where isSafe(key) && isSafe(value) {
            all[key] = value
        }
        if let contentLength {
            all["Content-Length"] = String(max(0, contentLength))
        } else {
            all.removeValue(forKey: "Content-Length")
        }
        all["Connection"] = contentLength == nil ? "keep-alive" : "close"
        var lines = ["HTTP/1.1 \(status) \(reason(status))"]
        for key in all.keys.sorted() {
            lines.append("\(key): \(all[key] ?? "")")
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// Cả trả lời một lần: phần đầu rồi thân.
    public static func full(status: Int, headers: [String: String], body: Data) -> Data {
        data(status: status, headers: headers, contentLength: body.count) + body
    }

    public static func reason(_ status: Int) -> String {
        switch status {
        case 200: "OK"
        case 204: "No Content"
        case 301: "Moved Permanently"
        case 304: "Not Modified"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 408: "Request Timeout"
        case 413: "Content Too Large"
        case 421: "Misdirected Request"
        case 429: "Too Many Requests"
        case 431: "Request Header Fields Too Large"
        case 500: "Internal Server Error"
        case 503: "Service Unavailable"
        case 505: "HTTP Version Not Supported"
        default: "Status"
        }
    }

    /// Tiêu đề không được mang ký tự xuống dòng (chống chèn tiêu đề); có thì bỏ cả dòng.
    static func isSafe(_ text: String) -> Bool {
        // Xét từng mã Unicode: "\r\n" trong Swift là một ký tự (`Character`), so ký tự sẽ lọt.
        !text.unicodeScalars.contains { $0 == "\r" || $0 == "\n" || $0 == "\0" }
    }
}
