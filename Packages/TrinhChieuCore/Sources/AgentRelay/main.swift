// trinhchieu-mcp: cầu stdio ↔ ổ cắm Unix của Kết nối Claude (TY.1 mục 4.12).
//
// Claude Desktop hay Claude Code chạy tệp này như một máy chủ MCP stdio. Cầu chỉ chép dòng giữa stdin/stdout và
// ổ cắm `agent.sock` của Hệ thống; mọi việc MCP nằm trong ứng dụng (`AgentSession`). Cầu không gọi mạng.
// Trước khi nối: ổ cắm phải là ổ cắm thật (không phải liên kết mềm) của đúng người dùng; tệp mã chỉ chủ đọc được.
// Chưa nối được: yêu cầu nhận lỗi -32000, cầu thử nối lại ở yêu cầu kế. Nối lại thì tự phát lại bắt tay của khách
// (`AgentRelayClient`, `AgentRelayState`). Không bao giờ ghi mã ra stderr.

import AgentLink
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Thư mục `agent/`: biến `TRINHCHIEU_AGENT_DIR` (để test) hoặc thư mục dữ liệu của ứng dụng.
func agentDirectory() -> String {
    if let override = ProcessInfo.processInfo.environment["TRINHCHIEU_AGENT_DIR"], !override.isEmpty {
        return override
    }
    let home = FileManager.default.homeDirectoryForCurrentUser
    return AgentPaths.supportDirectory(home: home).appendingPathComponent(AgentPaths.directory).path
}

func stderrLine(_ text: String) {
    FileHandle.standardError.write(Data(("trinhchieu-mcp: " + text + "\n").utf8))
}

/// Khoá ghi stdout: luồng đọc ổ cắm và vòng đọc stdin cùng ghi, mỗi lần một dòng trọn.
let stdoutLock = NSLock()

func emitLine(_ line: String) {
    let bytes = Array((line + "\n").utf8)
    stdoutLock.withLock {
        var offset = 0
        while offset < bytes.count {
            let written = bytes[offset...].withUnsafeBytes { write(STDOUT_FILENO, $0.baseAddress, $0.count) }
            if written < 0 {
                if errno == EINTR { continue }
                return
            }
            offset += written
        }
    }
}

signal(SIGPIPE, SIG_IGN)
let relay = AgentRelayClient(directory: agentDirectory(), emit: emitLine, log: stderrLine)
var framer = AgentLineFramer()
var input = [UInt8](repeating: 0, count: 64 << 10)
readLoop: while true {
    let count = input.withUnsafeMutableBytes { read(STDIN_FILENO, $0.baseAddress, $0.count) }
    if count < 0, errno == EINTR { continue }
    guard count > 0 else { break }
    for output in framer.feed(input[0..<count]) {
        switch output {
        case .line(let line):
            if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                relay.forward(line)
            }
        case .overflow:
            stderrLine("dòng vào quá 1 MiB, dừng")
            break readLoop
        }
    }
}
relay.stop()
exit(0)
