import AppKit
import CoreModel
import Foundation
import RenderEngine
import SwiftUI

/// Thứ đang Xem thử (T1.28): một thẻ media hay một thẻ Cảnh.
enum PreviewTrialSubject: Equatable {
    case media(MediaID)
    case look(UUID)
}

/// Ô Xem thử đang mở (T1.28, phương án A ở mẫu `design/live-leftovers.html` mục 1, Phuoc chọn 2026-12-23): hình dựng
/// ngoài màn của đầu ra chính nếu bấm thẻ, LED không đổi.
struct PreviewTrial: Equatable {
    enum Phase: Equatable {
        case rendering
        case ready
        case failed
    }

    var subject: PreviewTrialSubject
    /// Lớp của thẻ media (theo ngăn của thẻ); `nil` với thẻ Cảnh.
    var target: MediaTarget?
    var phase: Phase = .rendering
    var image: CGImage?
    /// Lần dựng: kết quả dựng cũ về muộn thì bỏ.
    var revision = 0

    /// Ghi chú dưới hình thử: chưa có trang trên màn, khung đại diện của video, Cảnh đang dùng để dựng.
    static func note(hasLive: Bool, isVideo: Bool, lookName: String?) -> String {
        var parts: [String] = []
        if !hasLive { parts.append("Chưa có trang trên màn") }
        if isVideo { parts.append("Khung đại diện của video") }
        if let lookName { parts.append(UIText.s("trong Cảnh “%@”", "\(lookName)")) }
        let text = parts.joined(separator: ", ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// Nút lên màn ở chân ô, theo thứ tự hiện (nút mặc định `↩` cuối cùng).
    static func actionTitles(subject: PreviewTrialSubject, target: MediaTarget?) -> [String] {
        switch subject {
        case .look: return [String(localized: "Lên LED")]
        case .media: return target == .clip ? ["Phát Clip"] : ["Lên Lớp phủ", "Lên Nền"]
        }
    }
}

extension AppEnvironment {
    /// Mở Xem thử cho thẻ media. `false` khi thẻ không xem thử được (âm thanh, nền chuyển động, tệp thiếu): bấm như
    /// thường.
    @discardableResult
    func openPreviewTrial(for info: MediaAssetInfo) -> Bool {
        guard info.kind != .audio, !info.isGeneratedBackground, content?.mediaURL(info.id) != nil,
            let role = mediaRole(of: info)
        else { return false }
        previewTrial = PreviewTrial(subject: .media(info.id), target: MediaTarget(role: role))
        return true
    }

    /// Mở Xem thử cho thẻ Cảnh của Màn LED.
    func openPreviewTrial(_ subject: PreviewTrialSubject) {
        if case .media(let id) = subject {
            if let info = library?.media[id] { openPreviewTrial(for: info) }
            return
        }
        previewTrial = PreviewTrial(subject: subject, target: nil)
    }

    func closePreviewTrial() {
        previewTrialTask?.cancel()
        previewTrialTask = nil
        previewTrial = nil
    }

    /// Ô nổi của thẻ `subject` mở hay không (bấm ra ngoài, `Esc` thì đóng).
    func previewTrialBinding(_ subject: PreviewTrialSubject) -> Binding<Bool> {
        Binding(
            get: { [weak self] in self?.previewTrial?.subject == subject },
            set: { [weak self] isOpen in
                guard !isOpen, self?.previewTrial?.subject == subject else { return }
                self?.closePreviewTrial()
            })
    }

    /// Dựng (lại) hình thử: bản sao trạng thái qua `SceneResolver.previewScene`, dựng ngoài màn ở hàng nền, hạn 2 giây.
    func renderPreviewTrial() {
        guard var trial = previewTrial, let show, let content else { return }
        let change: PreviewChange
        switch trial.subject {
        case .media(let id):
            change = .layerMedia((trial.target ?? .background).layer, id)
        case .look(let lookID):
            change = .look(.program, lookID)
        }
        let preview = SceneResolver().previewScene(
            change, target: .program, state: show.state, provider: content, now: Date())
        trial.revision &+= 1
        trial.phase = trial.image == nil ? .rendering : trial.phase
        previewTrial = trial
        let revision = trial.revision
        let subject = trial.subject
        let scene = preview.sceneWithVideos
        let locator = mediaLocator
        previewTrialTask?.cancel()
        previewTrialTask = Task { [weak self] in
            let rendered = await Self.renderTrialImage(scene, locator: locator)
            guard !Task.isCancelled, let self, var current = self.previewTrial, current.subject == subject,
                current.revision == revision
            else { return }
            current.image = rendered?.image ?? current.image
            current.phase = rendered == nil ? .failed : .ready
            self.previewTrial = current
        }
    }

    /// Chữ ghi chú dưới hình thử.
    var previewTrialNote: String {
        guard let trial = previewTrial, let state = show?.state else { return "" }
        var isVideo = false
        let lookID: UUID?
        switch trial.subject {
        case .media(let id):
            isVideo = library?.media[id]?.kind == .video
            lookID = state.looks[.program]
        case .look(let id):
            lookID = id
        }
        return PreviewTrial.note(
            hasLive: state.live != nil, isVideo: isVideo, lookName: lookID.flatMap(previewLookName))
    }

    private func previewLookName(_ id: UUID) -> String? {
        content?.look(id)?.name ?? OutputLook.builtIn(id: id, canvas: .fullHD)?.name
    }

    /// Dựng ngoài màn 840 × 472 (ô 420 điểm ở màn Retina), quá 2 giây thì thôi.
    nonisolated static func renderTrialImage(_ scene: RenderScene, locator: any MediaLocator) async -> TrialImage? {
        let gate = OnceGate<TrialImage?>()
        return await withCheckedContinuation { continuation in
            gate.install(continuation)
            let work = Task.detached(priority: .userInitiated) {
                let image = try? await RenderEngine.renderOffscreen(
                    scene, size: PixelSize(width: 840, height: 472), at: 0.5, mediaLocator: locator)
                gate.resume(with: image.map(TrialImage.init))
            }
            Task.detached {
                try? await Task.sleep(for: .seconds(2))
                if gate.resume(with: nil) {
                    work.cancel()
                }
            }
        }
    }
}

/// Ảnh thử chuyển từ luồng dựng về luồng chính. `CGImage` không đổi sau khi tạo nên chuyển an toàn.
final class TrialImage: @unchecked Sendable {
    let image: CGImage

    init(_ image: CGImage) {
        self.image = image
    }
}

/// Ô nổi Xem thử (mẫu `live-leftovers.html` mục 1, phương án A): đầu ô "Xem thử", tên thẻ, dải "LED chưa đổi"; hình
/// thử rộng 420 điểm; chân ô ghi chú và các nút lên màn.
struct PreviewTrialPopover: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let trial = environment.previewTrial
        VStack(alignment: .leading, spacing: 10) {
            header(trial)
            ZStack {
                Color.black
                if let image = trial?.image {
                    Image(decorative: image, scale: 2).resizable().aspectRatio(16 / 9, contentMode: .fit)
                }
                if trial?.phase == .rendering, trial?.image == nil {
                    ProgressView().controlSize(.small)
                } else if trial?.phase == .failed, trial?.image == nil {
                    Text("Chưa dựng được bản thử").font(Typography.control).foregroundStyle(Palette.text2)
                }
            }
            .frame(width: 420, height: 236)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            footer(trial)
        }
        .padding(12)
        // Trang đang chiếu đổi, hay Cảnh đổi trong lúc ô mở: dựng lại sau 150 ms.
        .task(id: renderKey) {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            environment.renderPreviewTrial()
        }
    }

    private var renderKey: String {
        let state = environment.show?.state
        let subject = environment.previewTrial.map { "\($0.subject)" } ?? ""
        return [
            subject, state?.live?.slideID.uuidString ?? "", state?.looks[.program]?.uuidString ?? "",
            "\(environment.contentRevision)",
        ].joined(separator: "|")
    }

    private func header(_ trial: PreviewTrial?) -> some View {
        HStack(spacing: 8) {
            Text("Xem thử").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text)
            Text(verbatim: title(trial)).font(.system(size: 12)).foregroundStyle(Palette.text2).lineLimit(1)
            Spacer(minLength: 8)
            Pill(text: String(localized: "LED chưa đổi"), foreground: Palette.bgWindow, background: Palette.late)
        }
    }

    private func footer(_ trial: PreviewTrial?) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: environment.previewTrialNote).font(Typography.caption).foregroundStyle(Palette.text3)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button("Đóng") { environment.closePreviewTrial() }
                .keyboardShortcut(.cancelAction)
            actions(trial)
        }
    }

    @ViewBuilder private func actions(_ trial: PreviewTrial?) -> some View {
        switch trial?.subject {
        case .media(let id)?:
            if trial?.target == .clip {
                Button("Phát Clip") { put(id, .clip) }.keyboardShortcut(.defaultAction)
            } else {
                Button("Lên Lớp phủ") { put(id, .overlay) }.keyboardShortcut(.return, modifiers: .shift)
                Button("Lên Nền") { put(id, .background) }.keyboardShortcut(.defaultAction)
            }
        case .look(let lookID)?:
            Button("Lên LED") {
                environment.closePreviewTrial()
                environment.setOutputLook(.program, lookID: lookID)
            }
            .keyboardShortcut(.defaultAction)
        case nil:
            EmptyView()
        }
    }

    private func put(_ id: MediaID, _ target: MediaTarget) {
        environment.closePreviewTrial()
        environment.putMedia(id, on: target)
    }

    private func title(_ trial: PreviewTrial?) -> String {
        switch trial?.subject {
        case .media(let id)?:
            guard let info = environment.library?.media[id] else { return "" }
            if info.kind == .video, let duration = info.duration, duration.isFinite, duration > 0 {
                let seconds = Int(duration.rounded())
                return "\(info.originalName) · video \(seconds / 60):\(String(format: "%02d", seconds % 60))"
            }
            return info.originalName
        case .look(let id)?:
            return environment.content?.look(id)?.name ?? OutputLook.builtIn(id: id, canvas: .fullHD)?.name
                ?? String(localized: "Cảnh")
        case nil:
            return ""
        }
    }
}
