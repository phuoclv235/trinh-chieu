import CoreModel
import CoreVideo
import Foundation
import IOSurface
import Observation
import RenderEngine
import os

/// Gửi hình lên phòng nhìn từ Hệ thống (TZ.14), theo tin `send` của Cầu nối.
enum ZoomSendState: Equatable, Sendable {
    case off
    /// Đã gắn nguồn hình, chờ Zoom cho gửi.
    case waiting
    /// Đang gửi ở cỡ Zoom nhận.
    case sending(width: Int, height: Int)
    case failed

    init(event: ZoomBridgeWire.Event) {
        switch event.state {
        case "waiting":
            self = .waiting
        case "sending":
            let width = event.width ?? 0
            let height = event.height ?? 0
            self = width >= 2 && height >= 2 ? .sending(width: width, height: height) : .waiting
        case "failed":
            self = .failed
        default:
            self = .off
        }
    }

    /// Khung/giây Zoom nhận (tin `send` có `fps` hợp lệ 10…30), không có thì `nil`.
    static func frameRate(event: ZoomBridgeWire.Event) -> Float? {
        guard event.state == "sending", let fps = event.fps, (10...30).contains(fps) else { return nil }
        return Float(fps)
    }

    /// Cỡ Zoom nhận, khi đang gửi.
    var pixelSize: PixelSize? {
        guard case .sending(let width, let height) = self else { return nil }
        return PixelSize(width: Double(width), height: Double(height))
    }

    var title: String {
        switch self {
        case .off: String(localized: "Không gửi")
        case .waiting: String(localized: "Chờ Zoom cho gửi")
        case .sending(let width, let height): UIText.s("Đang gửi %@×%@", "\(width)", "\(height)")
        case .failed: String(localized: "Gửi hình lỗi")
        }
    }
}

/// Gửi "hình gửi Zoom" (đầu ra `broadcast`, bố cục chọn ở ô Zoom tab Gửi đi) lên phòng qua Cầu nối Chính, thay camera
/// ảo và ứng dụng Zoom (TZ.14, Phuoc 2026-12-10). Đầu ra bề mặt riêng ở cỡ lớn nhất Zoom nhận (1280×720 khi tài khoản
/// bật HD, 1920×1080 nếu Zoom mở), khung/giây theo Zoom (Cầu nối cũ không báo thì 25); mỗi khung là IOSurface BGRA gửi
/// qua XPC, Cầu nối đổi sang I420 và gửi.
///
/// Độ bền: Cầu nối sập hay chưa vào phòng thì khung bị bỏ, vòng dựng hình không chờ; tắt gửi hoặc rời phòng thì gỡ
/// đầu ra bề mặt (CPU, GPU về 0). Ứng dụng Zoom kèm camera ảo vẫn là đường lùi.
@MainActor @Observable final class ZoomSendController {
    static let outputID = OutputID("zoom-send")
    static let defaultSize = PixelSize(width: 1280, height: 720)
    static let frameRate: Float = 25
    static let enabledKey = "zoom.send.video"
    /// Công tắc Khử vọng cho tiếng gửi Zoom (Phuoc 19/12 chọn công tắc, mặc định tắt cho tiếng hi-fi).
    static let echoCancellationKey = "zoom.send.echoCancellation"

    private(set) var isEnabled: Bool
    /// Khử vọng của Zoom cho tiếng gửi lên. Cầu nối không phát loa nên không tự gây vọng; bật chỉ khi phòng có vọng.
    private(set) var echoCancellation: Bool

    @ObservationIgnored private weak var engine: RenderEngine?
    @ObservationIgnored private weak var meeting: ZoomMeetingController?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var attachedSize: PixelSize?
    @ObservationIgnored private var attachedRate: Float?
    @ObservationIgnored private weak var attachedClient: ZoomBridgeClient?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private let logger = Logger(.zoom, "ZoomSend")

    /// Tiếng hội trường gửi lên phòng cùng hình (TZ.13b), khi đã chọn thiết bị ở Cài đặt › Âm thanh.
    @ObservationIgnored let audioCapture: ZoomAudioCapture
    @ObservationIgnored private weak var audioClient: ZoomBridgeClient?

    /// Thanh cảnh báo của màn điều khiển: báo khi phòng Zoom không nhận tiếng (sự cố 16/12, 17/12/2026).
    @ObservationIgnored weak var warnings: WarningCenter?
    /// Sổ sự kiện: thiết bị tiếng gửi Zoom rớt, có lại (TR.9 PR 6).
    @ObservationIgnored weak var diagnostics: AppDiagnostics? {
        didSet {
            audioCapture.onPresenceChange = { [weak self] present in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if present {
                            self?.diagnostics?.linkBack(.audioInput, device: "zoom-send")
                        } else {
                            self?.diagnostics?.linkLost(.audioInput, device: "zoom-send")
                        }
                    }
                }
            }
        }
    }
    @ObservationIgnored private var audioWatch = ZoomAudioSendWatch()
    @ObservationIgnored private let clockOrigin = ContinuousClock.now

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        audioCapture = ZoomAudioCapture(defaults: defaults)
        isEnabled = defaults.bool(forKey: Self.enabledKey)
        echoCancellation = defaults.bool(forKey: Self.echoCancellationKey)
    }

    /// Thu tiếng khi đang gửi và đã chọn thiết bị; đổi cầu nối thì đẩy sang cầu nối mới.
    private func updateAudio(client: ZoomBridgeClient, wanted: Bool) {
        guard wanted else {
            stopAudio()
            return
        }
        guard audioClient !== client else { return }
        audioCapture.stop()
        audioClient = client
        audioCapture.start { [weak client] pcm in client?.pushAudio(pcm) }
    }

    private func stopAudio() {
        guard audioClient != nil else { return }
        audioCapture.stop()
        audioClient = nil
    }

    /// Trạng thái gửi hiện tại của Cầu nối Chính, chép lại ở mỗi nhịp kiểm. Cầu nối được tạo khi vào phòng và không được
    /// theo dõi (`@ObservationIgnored`), nên giao diện đọc bản chép này thay vì đọc thẳng `client.sendState`.
    private(set) var state: ZoomSendState = .off

    func start(engine: RenderEngine, meeting: ZoomMeetingController) {
        self.engine = engine
        self.meeting = meeting
        loop?.cancel()
        // Nhịp kiểm mỗi giây: vào, rời phòng, cầu nối mở lại, Zoom đổi cỡ nhận. Rẻ và không cần móc vào từng chỗ.
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.update()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        detach()
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.enabledKey)
        update()
    }

    /// Đổi công tắc Khử vọng: Cầu nối đang gửi tiếng thì áp ngay, không cần vào lại phòng.
    func setEchoCancellation(_ enabled: Bool) {
        echoCancellation = enabled
        defaults.set(enabled, forKey: Self.echoCancellationKey)
        update()
    }

    /// Khớp đầu ra bề mặt và lệnh gửi với ý muốn và trạng thái phòng.
    func update() {
        let current = isEnabled ? (meeting?.client?.sendState ?? .off) : .off
        if state != current { state = current }
        guard let meeting, let client = meeting.client else {
            reportAudio(nil)
            detach()
            return
        }
        let sendsAudio = isEnabled && audioCapture.isConfigured
        client.setSendsVideo(isEnabled, audio: sendsAudio, echoCancellation: echoCancellation)
        watchAudio(client: client, wanted: sendsAudio, inMeeting: meeting.isInMeeting)
        guard isEnabled, meeting.isInMeeting else {
            detach()
            return
        }
        updateAudio(client: client, wanted: sendsAudio)
        let size = client.sendState.pixelSize ?? Self.defaultSize
        let rate = client.sendFrameRate ?? Self.frameRate
        guard attachedSize != size || attachedRate != rate || attachedClient !== client else { return }
        attach(size: size, rate: rate, client: client)
    }

    /// Mỗi nhịp kiểm: phòng Zoom có đang nhận tiếng không. Cầu nối tự gắn lại micro ảo; đây chỉ báo cho người trực.
    private func watchAudio(client: ZoomBridgeClient, wanted: Bool, inMeeting: Bool) {
        audioWatch.noteDetail(reason: client.sendAudioReason, code: client.sendAudioCode)
        let problem = audioWatch.update(
            wanted: wanted, inMeeting: inMeeting, state: client.sendAudioState, at: ContinuousClock.now - clockOrigin)
        reportAudio(problem, sendAudioState: client.sendAudioState)
    }

    private func reportAudio(_ problem: ZoomAudioSendWatch.Problem?, sendAudioState: String? = nil) {
        let message = problem?.message
        guard warnings?.zoomAudioProblem != message else { return }
        if let message {
            logger.error("Cảnh báo tiếng gửi Zoom: \(message, privacy: .public)")
        } else if warnings?.zoomAudioProblem != nil {
            // Thử thật 2/1/2027: hết cảnh báo không có nghĩa là đã gửi (Cầu nối còn "waiting" sau khi gắn lại micro).
            if sendAudioState == "sending" {
                logger.info("Tiếng gửi Zoom đã chạy lại")
            } else {
                logger.info("Hết cảnh báo tiếng gửi Zoom, Cầu nối báo \(sendAudioState ?? "-", privacy: .public)")
            }
        }
        warnings?.zoomAudioProblem = message
    }

    private func attach(size: PixelSize, rate: Float, client: ZoomBridgeClient) {
        guard let engine else { return }
        do {
            try engine.attachSurfaceOutput(
                id: Self.outputID, role: .broadcast, pixelSize: size, frameRate: rate
            ) { [weak client] buffer, _ in
                guard let client, let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue() else {
                    return
                }
                client.pushFrame(surface)
            }
            engine.setSurfaceOutputActive(Self.outputID, true)
            attachedSize = size
            attachedRate = rate
            attachedClient = client
        } catch {
            logger.error("Không gắn được đầu ra gửi Zoom: \(String(describing: error), privacy: .public)")
            attachedSize = nil
            attachedRate = nil
            attachedClient = nil
        }
    }

    private func detach() {
        stopAudio()
        guard attachedSize != nil else { return }
        engine?.detachOutput(Self.outputID)
        attachedSize = nil
        attachedRate = nil
        attachedClient = nil
    }
}
