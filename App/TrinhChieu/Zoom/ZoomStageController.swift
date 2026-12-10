import AppKit
import CoreModel
import Foundation
import Metal
import RenderEngine
import os

/// Sân khấu Zoom trên LED (TZ.11): giữ ``StageState``, giải bố cục khi có thay đổi, lập chuyển động
/// (``StageTransition``) và giao cho nguồn vào `zoom-stage` (``StageSource``) vẽ ngoài màn.
///
/// Chưa có bảng điều khiển (TZ.12, cần mẫu được duyệt): thử bằng tham số dòng lệnh, xem ``ZoomBridgeDebug``.
@MainActor final class ZoomStageController {
    /// `nil` khi không có GPU: Sân khấu không có hình, phần còn lại chạy như thường.
    let source: StageSource?
    private(set) var state = StageState()
    private(set) var frame: StageFrame?
    private var transition: StageTransition?
    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "ZoomStage")

    /// Mặt dựng 1920×1080; vùng xem chính là 5/6 phía trên (LED cao 3 m, phần dưới dễ bị khuất), chừa lề.
    static let canvas = (width: 1920, height: 1080)
    static let area = PixelRect(x: 32, y: 28, width: 1920 - 64, height: 900 - 40)

    init(frames: @escaping @Sendable (StageTileID) -> InputFrame?) {
        do {
            source = try StageSource(width: Self.canvas.width, height: Self.canvas.height, frames: frames)
        } catch {
            source = nil
            Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "ZoomStage")
                .error("Không tạo được mặt dựng Sân khấu Zoom: \(String(describing: error), privacy: .public)")
        }
    }

    /// Đổi trạng thái Sân khấu; bố cục mới khác bố cục đang hiện thì chuyển động từ đúng dáng đang thấy.
    func update(_ change: (inout StageState) -> Void) {
        change(&state)
        resolve()
    }

    /// Luồng hình cần nhận cho bố cục hiện tại (tiêu điểm 720p, ô lưới nhỏ hơn).
    var demands: [ZoomStreamDemand] {
        frame?.streamDemands() ?? []
    }

    private func resolve() {
        guard let source else { return }
        let next = StageLayoutSolver.solve(state, in: Self.area)
        guard next != frame else { return }
        frame = next
        let made = StageTransition.make(from: transition, to: next, at: source.now())
        transition = made
        source.setTransition(made)
        logger.notice(
            "Sân khấu: \(next.layout.rawValue, privacy: .public), \(next.targets.count) khung, chuyển \(String(describing: made.end - made.start), privacy: .public)"
        )
    }
}

// MARK: - Chạy thử không cần phòng Zoom

/// Người dự giả có hình màu và tên, để xem chuyển động của Sân khấu trên LED khi chưa có phòng Zoom (TZ.11). Mở Hệ
/// thống với `-zoomStageDemo YES`: Sân khấu lên Nền và tự đi qua các bố cục, mỗi bước vài giây.
@MainActor enum ZoomStageDemo {
    private static var controller: ZoomStageController?
    private static var task: Task<Void, Never>?

    static func startIfRequested(environment: AppEnvironment, arguments: UserDefaults = .standard) {
        guard controller == nil, arguments.bool(forKey: "zoomStageDemo") else { return }
        let names = [
            "Mục sư Minh Đức", "Chị Hạnh", "Anh Tuấn", "Gia đình Phúc", "Cô Lan", "Anh Khoa", "Chị Mai", "Ban hát",
            "Anh Bình", "Chị Thảo", "Anh Long", "Em Vy",
        ]
        let images = DemoImages(names: names)
        let stage = ZoomStageController { id in images.frame(for: id) }
        controller = stage
        guard let source = stage.source else { return }
        environment.zoomSource.hub.register(source)
        task = Task { @MainActor in
            // Chờ thư viện mở xong rồi đưa Sân khấu lên Nền.
            while environment.show == nil || environment.content == nil {
                try? await Task.sleep(for: .milliseconds(300))
                if Task.isCancelled { return }
            }
            environment.showInputOnBackground(source.id)
            await run(stage, names: names)
        }
    }

    private static func roster(_ names: [String], count: Int, video: Set<Int> = []) -> ZoomRoster {
        ZoomRoster(
            participants: names.prefix(count).enumerated().map { index, name in
                ZoomParticipant(id: UInt32(index + 1), displayName: name, hasVideo: !video.contains(index + 1))
            })
    }

    /// Kịch bản lặp: tụ lại, người nói, tiêu điểm kèm dải, tiêu điểm, cạnh nhau, người vào, người rời, lướt trang.
    private static func run(_ stage: ZoomStageController, names: [String]) async {
        let step: Duration = .seconds(3)
        let person = { (number: UInt32) in StageTileID.participant(number) }
        while !Task.isCancelled {
            stage.update { state in
                state = StageState()
                state.update(roster: roster(names, count: 6), speaker: nil)
            }
            try? await Task.sleep(for: step)
            stage.update { $0.update(roster: roster(names, count: 6), speaker: 1) }
            try? await Task.sleep(for: step)
            stage.update { $0.update(roster: roster(names, count: 6), speaker: 3) }
            try? await Task.sleep(for: step)
            stage.update { $0.spotlight(person(1)) }
            try? await Task.sleep(for: step)
            stage.update { $0.layout = .spotlight }
            try? await Task.sleep(for: step)
            stage.update { state in
                state.toggleSpotlight(person(2))
                state.layout = .sideBySide
            }
            try? await Task.sleep(for: step)
            stage.update { state in
                state.clearSpotlight()
                state.layout = .grid
                state.update(roster: roster(names, count: 8), speaker: nil)
            }
            try? await Task.sleep(for: step)
            stage.update { $0.update(roster: roster(names, count: 8).removing(4), speaker: nil) }
            try? await Task.sleep(for: step)
            stage.update { $0.update(roster: roster(names, count: 12), speaker: nil) }
            try? await Task.sleep(for: step)
            stage.update { $0.spotlight(person(5)) }
            try? await Task.sleep(for: step)
            stage.update { $0.clearSpotlight() }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}

extension ZoomRoster {
    fileprivate func removing(_ id: UInt32) -> ZoomRoster {
        ZoomRoster(participants: participants.filter { $0.id != id }, shares: shares)
    }
}

/// Ảnh màu có tên cho từng người dự giả; tạo một lần, đọc từ luồng dựng hình.
private final class DemoImages: @unchecked Sendable {
    private var textures: [UInt32: any MTLTexture] = [:]

    init(names: [String]) {
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        for (index, name) in names.enumerated() {
            if let texture = Self.texture(device: device, name: name, hue: Double(index) / Double(names.count)) {
                textures[UInt32(index + 1)] = texture
            }
        }
    }

    func frame(for id: StageTileID) -> InputFrame? {
        guard case .participant(let number) = id, let texture = textures[number] else { return nil }
        return InputFrame(texture: texture, timestamp: 0, retain: nil)
    }

    private static func texture(device: any MTLDevice, name: String, hue: Double) -> (any MTLTexture)? {
        let width = 640
        let height = 360
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        let top = NSColor(hue: hue, saturation: 0.45, brightness: 0.55, alpha: 1).cgColor
        let bottom = NSColor(hue: hue, saturation: 0.6, brightness: 0.25, alpha: 1).cgColor
        if let gradient = CGGradient(colorsSpace: nil, colors: [top, bottom] as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(
                gradient, start: CGPoint(x: 0, y: height), end: CGPoint(x: 0, y: 0), options: [])
        }
        // Bóng người: đầu và vai, để thấy hình bị cắt hay méo.
        context.setFillColor(NSColor(white: 1, alpha: 0.22).cgColor)
        context.fillEllipse(in: CGRect(x: width / 2 - 60, y: 150, width: 120, height: 130))
        context.fillEllipse(in: CGRect(x: width / 2 - 150, y: -120, width: 300, height: 260))
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 34, weight: .semibold), .foregroundColor: NSColor.white,
        ]
        NSAttributedString(string: name, attributes: attributes).draw(at: CGPoint(x: 24, y: 20))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = context.data else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(
            region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: data, bytesPerRow: width * 4)
        return texture
    }
}
