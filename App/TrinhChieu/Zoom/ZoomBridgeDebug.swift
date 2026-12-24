import CoreImage
import CoreModel
import Foundation
import IOSurface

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
            guard let id = await KeychainSecrets.value(ZoomJWT.clientIDKey),
                let secret = await KeychainSecrets.value(ZoomJWT.clientSecretKey)
            else { return nil }
            return ZoomJWT.make(clientID: id, clientSecret: secret)
        }
        client = bridge
        bridge.join(meeting: number, passcode: parts.count > 1 ? parts[1] : "")
        Task { @MainActor in
            var last = ""
            while !Task.isCancelled {
                let frames = [ZoomFeed.speaker, .share].map { feed -> String in
                    guard let frame = feeds.latestFrame(for: .zoomFeed(feed)) else {
                        return UIText.s("%@: chưa có hình", "\(feed)")
                    }
                    return "\(feed): \(frame.texture.width)x\(frame.texture.height)"
                }
                let line =
                    UIText.s(
                        "trạng thái %@ · %@ người dự · ", "\(bridge.status)", "\(bridge.roster.participants.count)")
                    + UIText.s("tiêu điểm %@ · ", "\(bridge.spotlight)") + frames.joined(separator: ", ")
                pickStreams(bridge, feeds: feeds)
                snapshotIfAsked(feeds)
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

    private static var snapshotted: Set<String> = []

    /// `ZOOM_BRIDGE_SNAPSHOT=<thư mục>`: lưu một ảnh PNG mỗi Nguồn vào khi có hình, để kiểm màu và cỡ.
    private static func snapshotIfAsked(_ feeds: ZoomFeedHub) {
        guard let folder = ProcessInfo.processInfo.environment["ZOOM_BRIDGE_SNAPSHOT"] else { return }
        for feed in [ZoomFeed.speaker, .share] where !snapshotted.contains("\(feed)") {
            guard let surface = feeds.latestFrame(for: .zoomFeed(feed))?.retain as? IOSurface else { continue }
            let image = CIImage(ioSurface: surface)
            let url = URL(fileURLWithPath: folder).appendingPathComponent("zoom-\(feed).png")
            guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { continue }
            try? CIContext().writePNGRepresentation(of: image, to: url, format: .BGRA8, colorSpace: space)
            snapshotted.insert("\(feed)")
        }
    }
}
