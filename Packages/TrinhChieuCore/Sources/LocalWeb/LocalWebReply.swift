import Foundation

/// Trả lời của một trang gắn vào máy chủ web nội bộ ngoài remote (TP.7 PR 2: trang phụ đề trên điện thoại). Tầng mạng
/// ghi `full` một lần rồi đóng; `stream` ghi phần đầu rồi từng khúc tới khi luồng dừng hay máy kia đi, rồi gọi `onClose`
/// đúng một lần để trang trả chỗ người xem.
public enum LocalWebReply: Sendable {
    case full(status: Int, headers: [String: String], body: Data)
    case stream(headers: [String: String], chunks: AsyncStream<Data>, onClose: @Sendable () async -> Void)

    public var status: Int {
        switch self {
        case .full(let status, _, _): status
        case .stream: 200
        }
    }
}
