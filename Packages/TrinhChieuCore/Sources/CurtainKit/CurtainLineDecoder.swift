import Foundation

/// Tách luồng byte từ ổ cắm thành các tin. Khoan dung: dòng hỏng, quá `maxLineBytes`, JSON đúng mà sai kiểu, tin
/// không hợp lệ, `hello` khác phiên bản đều bị bỏ, không ném, không sập. Lỗi ở bên kia không được kéo sập bên này.
public struct CurtainLineDecoder: Sendable {
    private var buffer: [UInt8] = []
    private var discarding = false
    /// Số dòng đã bỏ (để ghi nhật ký; dòng trống không tính).
    public private(set) var droppedLines = 0

    public init() {}

    public mutating func feed(_ bytes: [UInt8]) -> [CurtainMessage] {
        var messages: [CurtainMessage] = []
        for byte in bytes {
            if byte == 0x0A {
                if discarding {
                    discarding = false
                    droppedLines += 1
                } else if !buffer.isEmpty {
                    if let message = Self.decode(buffer) {
                        messages.append(message)
                    } else {
                        droppedLines += 1
                    }
                }
                buffer.removeAll(keepingCapacity: true)
            } else if !discarding {
                buffer.append(byte)
                if buffer.count > CurtainProtocol.maxLineBytes {
                    // Dòng quá dài: bỏ tới ký tự xuống dòng kế tiếp, không giữ thêm byte nào.
                    discarding = true
                    buffer.removeAll(keepingCapacity: true)
                }
            }
        }
        return messages
    }

    static func decode(_ line: [UInt8]) -> CurtainMessage? {
        let data = Data(line)
        guard let message = try? JSONDecoder().decode(CurtainMessage.self, from: data), message.isValid else {
            return nil
        }
        if case .hello(let version, _, _, _) = message, version != CurtainProtocol.version { return nil }
        return message
    }
}
