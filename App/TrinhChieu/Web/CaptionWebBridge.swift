import AppKit
import CaptionWeb
import CoreModel
import Foundation
import LiveCaption
import LocalWeb
import Observation
import os

/// Trang phụ đề trên điện thoại (TP.7 PR 2): người dự quét mã QR, mở trang trong Wi-Fi của Hội Thánh, chọn Tiếng Việt,
/// English hay Lời gốc. Gắn ``CaptionWebRouter`` vào máy chủ dùng chung (``LocalWebHost``), nhận khung phụ đề đầy đủ
/// từ phiên dịch (``feed(_:)``), lời gốc (``source(id:text:)``) và trạng thái phiên dịch.
///
/// Mặc định tắt; bật bằng nút "Điện thoại" ở khối Phiên dịch (lưu `AppSettings.captionPage`). Máy chủ chỉ đọc: điện
/// thoại không đổi được gì của Hệ thống.
///
/// Độ bền: mọi việc với người xem chạy ở actor ``CaptionBroadcastHub``; luồng chính chỉ gửi khung đi rồi trả về. Không
/// mở được cổng chỉ báo cảnh báo nhẹ, đầu ra không đổi. Rớt Wi-Fi: máy chủ tự nghe lại, điện thoại tự nối lại.
@MainActor @Observable final class CaptionWebBridge {
    private(set) var status: LocalWebServer.Status = .stopped
    /// Số người đang xem, đọc lại mỗi 2 giây khi bật.
    private(set) var viewers = 0
    /// Địa chỉ của máy, đọc lại mỗi 2 giây khi bật.
    private(set) var addresses: [String] = []
    /// Thẻ mã QR đang ở Lớp phủ của đầu ra.
    private(set) var cardMediaID: MediaID?

    @ObservationIgnored private var hub: CaptionBroadcastHub?
    @ObservationIgnored private weak var host: LocalWebHost?
    @ObservationIgnored private weak var warnings: WarningCenter?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var keepAlive: Task<Void, Never>?
    @ObservationIgnored private var sourceLines = SourceLineBuffer()
    @ObservationIgnored private var running = false
    @ObservationIgnored private var resting = false
    @ObservationIgnored private var stoppedAt: Date?
    @ObservationIgnored private var lastTitle: String?
    @ObservationIgnored private var lastChurch: String?
    @ObservationIgnored private let logger = Logger(.caption, "CaptionWeb")

    var isEnabled: Bool { hub != nil }

    var port: Int? {
        if case .listening(let port) = status { port } else { nil }
    }

    /// Địa chỉ in vào mã QR và hiện ở khối Phiên dịch; `nil` khi chưa nghe hay chưa có mạng.
    var url: URL? {
        guard let port else { return nil }
        return JoinInfo.url(addresses: addresses, port: port)
    }

    func startIfEnabled(_ environment: AppEnvironment) {
        guard environment.settings.value.captionPage.enabled else { return }
        start(environment)
    }

    /// Nút "Điện thoại": lưu và bật hoặc tắt trang ngay.
    func setEnabled(_ enabled: Bool, environment: AppEnvironment) {
        environment.settings.value.captionPage.enabled = enabled
        if enabled {
            start(environment)
        } else {
            stop(environment)
        }
    }

    func start(_ environment: AppEnvironment) {
        guard hub == nil else { return }
        warnings = environment.warnings
        var limits = CaptionBroadcastHub.Limits()
        limits.maxViewers = CaptionPageSettings.clamp(environment.settings.value.captionPage.maxViewers)
        let hub = CaptionBroadcastHub(limits: limits)
        self.hub = hub
        let router = CaptionWebRouter(hub: hub)
        let host = environment.webHost
        self.host = host
        host.listen("captions") { [weak self] status in self?.update(status) }
        let routes = router.routes
        host.setCaptions { request, _ in await routes(request) }
        keepAlive = Task.detached(priority: .utility) { await hub.runKeepAlive() }
        pushStatus()
        pushTitle(environment)
        loop = Task { [weak self, weak environment] in
            while !Task.isCancelled {
                guard let self else { return }
                self.addresses = LocalAddresses.current()
                let count = await hub.viewerCount
                if count != self.viewers { self.viewers = count }
                // "Đã kết thúc" tới sau một lúc tắt: tính lại định kỳ.
                self.pushStatus()
                if let environment { self.pushTitle(environment) }
                try? await Task.sleep(for: .seconds(2))
            }
        }
        logger.notice("Bật trang phụ đề trên điện thoại")
    }

    func stop(_ environment: AppEnvironment) {
        guard hub != nil else { return }
        hideCard(environment)
        loop?.cancel()
        loop = nil
        keepAlive?.cancel()
        keepAlive = nil
        host?.stopListening("captions")
        host?.setCaptions(nil)
        host = nil
        // D4: máy chủ dùng chung không đóng kết nối khi gỡ trang; đóng luồng của người xem để không treo im lặng.
        if let hub { Task { await hub.closeAll() } }
        hub = nil
        viewers = 0
        lastTitle = nil
        lastChurch = nil
        status = .stopped
        warnings?.captionPageProblem = nil
        logger.notice("Tắt trang phụ đề trên điện thoại")
    }

    // MARK: - Vào từ phiên dịch

    /// Khung đầy đủ của phiên (mỗi dòng có id). Trả về ngay; việc với người xem chạy ở actor.
    func feed(_ frame: CaptionFrame) {
        guard let hub else { return }
        Task { await hub.update(frame: frame) }
    }

    /// Một câu lời gốc đã chốt, cho người chọn "Lời gốc".
    func source(id: UUID, text: String) {
        guard let hub else { return }
        sourceLines.append(id: id, text: text, at: Date())
        let lines = sourceLines.lines
        Task { await hub.update(original: lines) }
    }

    /// Phiên dịch đổi trạng thái: bật, tắt, nghỉ khi chiếu bài hát.
    func interpretation(running: Bool, resting: Bool) {
        if self.running, !running {
            stoppedAt = Date()
        }
        if !self.running, running {
            // Bật lại sau khi buổi trước đã kết thúc: xoá lịch sử cũ. Tắt bật ngắn (đổi chiều dịch, sửa micrô) giữ
            // lịch sử để người xem không mất các dòng vừa đọc.
            if let stoppedAt, Date().timeIntervalSince(stoppedAt) >= CaptionWebStatus.endedAfter {
                sourceLines.removeAll()
                if let hub { Task { await hub.reset() } }
            }
            stoppedAt = nil
        }
        self.running = running
        self.resting = resting
        pushStatus()
    }

    private func pushStatus() {
        guard let hub else { return }
        let status = CaptionWebStatus.status(running: running, resting: resting, stoppedAt: stoppedAt, now: Date())
        Task { await hub.setStatus(status) }
    }

    /// Dòng đầu trang: tên Hội Thánh (Cài đặt › Tương tác, TP.7) và tên chương trình buổi nhóm đang mở.
    private func pushTitle(_ environment: AppEnvironment) {
        guard let hub else { return }
        let church = environment.audienceWeb.settings.displayChurchName
        let title = environment.activePlan?.title
        guard title != lastTitle || church != lastChurch else { return }
        lastTitle = title
        lastChurch = church
        Task { await hub.setTitle(church: church, service: title) }
    }

    private func update(_ status: LocalWebServer.Status) {
        self.status = status
        warnings?.captionPageProblem = Self.problem(status)
    }

    nonisolated static func problem(_ status: LocalWebServer.Status) -> String? {
        if case .failed(let reason) = status {
            return UIText.s(
                "Không mở được trang phụ đề trên điện thoại: %@ Trình chiếu vẫn chạy bình thường.", "\(reason)")
        }
        return nil
    }

    // MARK: - Thẻ mã QR trên đầu ra

    /// Công tắc "Thẻ mã QR trên đầu ra": dựng ảnh thẻ (mã QR, địa chỉ) ở nền, nhập vào ngăn Lớp phủ và đưa lên Lớp
    /// phủ như mọi media. Tắt thì gỡ Lớp phủ nếu đang là thẻ này.
    func setCardVisible(_ visible: Bool, environment: AppEnvironment) {
        guard visible else {
            hideCard(environment)
            return
        }
        guard let url else { return }
        Task { [weak self] in
            let text = url.absoluteString
            let file = await Task.detached(priority: .userInitiated) { QRCardImage.write(url: text) }.value
            guard let self, let file else {
                self?.logger.error("Không dựng được thẻ mã QR")
                return
            }
            await environment.importLibraryMedia([file], playlist: nil, role: .overlay)
            let name = file.lastPathComponent
            guard let id = environment.library?.media.values.first(where: { $0.originalName == name })?.id else {
                return
            }
            self.cardMediaID = id
            environment.send(.setLayerMedia(.overlay, id))
        }
    }

    private func hideCard(_ environment: AppEnvironment) {
        guard let id = cardMediaID else { return }
        cardMediaID = nil
        if case .media(let current, _)? = environment.show?.state.layers[.overlay], current == id {
            environment.send(.setLayerMedia(.overlay, nil))
        }
    }

    /// Thẻ còn trên Lớp phủ không (bạn có thể đã thay Lớp phủ bằng media khác).
    func isCardShowing(_ environment: AppEnvironment) -> Bool {
        guard let id = cardMediaID, case .media(let current, _)? = environment.show?.state.layers[.overlay] else {
            return false
        }
        return current == id
    }
}

/// Ảnh thẻ mã QR cho Lớp phủ: khung 3840 × 2160 trong suốt, thẻ trắng bo góc ở góc trên phải (tránh phần khuất phía
/// dưới LED), mã QR và hai dòng chữ. Không ném lỗi: hỏng thì `nil`.
enum QRCardImage {
    static let size = CGSize(width: 3840, height: 2160)

    nonisolated static func write(
        url: String, title: String = String(localized: "Phụ đề trên điện thoại"),
        subtitle: String = "Captions on your phone",
        fileName: String = "Ma QR phu de"
    ) -> URL? {
        guard let qr = QRCodeRenderer.image(for: url) else { return nil }
        let width = Int(size.width)
        let height = Int(size.height)
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Thẻ 760 × 980 ở góc trên phải, lề 120.
        let card = CGRect(x: size.width - 120 - 760, y: size.height - 120 - 980, width: 760, height: 980)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
        context.addPath(CGPath(roundedRect: card, cornerWidth: 48, cornerHeight: 48, transform: nil))
        context.fillPath()
        context.interpolationQuality = .none
        let qrRect = CGRect(x: card.minX + 80, y: card.maxY - 80 - 600, width: 600, height: 600)
        context.draw(qr, in: qrRect)
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let ink = NSColor(calibratedWhite: 0.08, alpha: 1)
        let title = NSAttributedString(
            string: title,
            attributes: [.font: NSFont.systemFont(ofSize: 56, weight: .semibold), .foregroundColor: ink])
        let line = NSAttributedString(
            string: subtitle,
            attributes: [.font: NSFont.systemFont(ofSize: 44, weight: .regular), .foregroundColor: ink])
        let address = NSAttributedString(
            string: url.replacingOccurrences(of: "http://", with: ""),
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 34, weight: .regular),
                .foregroundColor: NSColor(calibratedWhite: 0.35, alpha: 1),
            ])
        title.draw(at: CGPoint(x: card.minX + 80, y: qrRect.minY - 100))
        line.draw(at: CGPoint(x: card.minX + 80, y: qrRect.minY - 160))
        address.draw(at: CGPoint(x: card.minX + 80, y: qrRect.minY - 225))
        NSGraphicsContext.restoreGraphicsState()
        guard let image = context.makeImage() else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: image)
        guard let data = bitmap.representation(using: .png, properties: [:]) else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TrinhChieuQR", isDirectory: true)
        // Tên theo địa chỉ: đổi mạng thì thẻ mới là media mới, không lẫn với thẻ cũ.
        let host = url.replacingOccurrences(of: "http://", with: "").filter { $0.isLetter || $0.isNumber || $0 == "." }
        let file = folder.appendingPathComponent("\(fileName) \(host).png")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }
}
