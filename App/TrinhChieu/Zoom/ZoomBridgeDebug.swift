import CoreModel
import Foundation

/// Thử tay Cầu nối Zoom trước khi có giao diện (TZ.8): mở Hệ thống với
/// `-zoomBridgeJoin "<số phòng>:<mật khẩu>"` thì Cầu nối chính vào phòng và ghi trạng thái ra nhật ký hệ thống
/// (danh mục `ZoomBridgeDebug`). Hình: người được tiêu điểm (không có thì người đầu tiên bật camera) vào Nguồn vào
/// `zoom-speaker` ở 720p, màn chia sẻ đầu tiên vào `zoom-share`. Không có tham số thì không làm gì.
@MainActor enum ZoomBridgeDebug {
    private static var client: ZoomBridgeClient?

    static func startIfRequested(feeds: ZoomFeedHub, arguments: UserDefaults = .standard) {
        guard client == nil, let value = arguments.string(forKey: "zoomBridgeJoin") else { return }
        let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
        guard let number = parts.first, !number.isEmpty else { return }
        // Mã JWT có sẵn (công cụ thử ký bằng khoá trong Keychain) thì dùng luôn, khỏi để macOS hỏi quyền đọc khoá.
        let presetJWT = ProcessInfo.processInfo.environment["ZOOM_BRIDGE_JWT"]
        let bridge = ZoomBridgeClient(feedHub: feeds, makeConnection: ZoomBridgeClient.serviceConnection) {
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
            while !Task.isCancelled {
                let line =
                    "trạng thái \(bridge.status) · \(bridge.roster.participants.count) người dự · tiêu điểm \(bridge.spotlight)"
                pickStreams(bridge, feeds: feeds)
                if line != last {
                    NSLog("ZoomBridgeDebug: %@", line)
                    last = line
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private static func pickStreams(_ bridge: ZoomBridgeClient, feeds: ZoomFeedHub) {
        guard bridge.status == .receiving else { return }
        let others = bridge.roster.participants.filter { !$0.isSelf }
        let speaker = others.first { bridge.spotlight.contains($0.id) } ?? others.first { $0.hasVideo }
        var wanted: [ZoomStreamTarget: ZoomResolution] = [:]
        if let speaker { wanted[.participant(speaker.id)] = .p720 }
        if let share = bridge.roster.shares.first { wanted[.share(share.id)] = .p1080 }
        guard wanted != bridge.subscriptions else { return }
        bridge.subscribe(wanted)
        feeds.assign(.zoomFeed(.speaker), to: speaker.map { ZoomStreamKey(bridge: .main, target: .participant($0.id)) })
        feeds.assign(
            .zoomFeed(.share),
            to: bridge.roster.shares.first.map { ZoomStreamKey(bridge: .main, target: .share($0.id)) })
        NSLog("ZoomBridgeDebug: nhận %@", String(describing: wanted))
    }
}
