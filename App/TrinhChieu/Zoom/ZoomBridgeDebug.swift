import Foundation

/// Thử tay Cầu nối Zoom trước khi có giao diện (TZ.8): mở Hệ thống với
/// `-zoomBridgeJoin "<số phòng>:<mật khẩu>"` thì Cầu nối chính vào phòng và ghi trạng thái ra nhật ký hệ thống
/// (danh mục `ZoomBridgeDebug`). Không có tham số thì không làm gì.
@MainActor enum ZoomBridgeDebug {
    private static var client: ZoomBridgeClient?

    static func startIfRequested(arguments: UserDefaults = .standard) {
        guard client == nil, let value = arguments.string(forKey: "zoomBridgeJoin") else { return }
        let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
        guard let number = parts.first, !number.isEmpty else { return }
        // Mã JWT có sẵn (công cụ thử ký bằng khoá trong Keychain) thì dùng luôn, khỏi để macOS hỏi quyền đọc khoá.
        let presetJWT = ProcessInfo.processInfo.environment["ZOOM_BRIDGE_JWT"]
        let bridge = ZoomBridgeClient(makeConnection: ZoomBridgeClient.serviceConnection) {
            if let presetJWT, !presetJWT.isEmpty { return presetJWT }
            guard let id = KeychainSecrets.read(ZoomJWT.clientIDKey),
                let secret = KeychainSecrets.read(ZoomJWT.clientSecretKey)
            else { return nil }
            return ZoomJWT.make(clientID: id, clientSecret: secret)
        }
        client = bridge
        bridge.join(meeting: number, passcode: parts.count > 1 ? parts[1] : "")
        Task { @MainActor in
            var last = ""
            while true {
                let line =
                    "trạng thái \(bridge.status) · \(bridge.roster.participants.count) người dự · tiêu điểm \(bridge.spotlight)"
                if line != last {
                    NSLog("ZoomBridgeDebug: %@", line)
                    last = line
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }
}
