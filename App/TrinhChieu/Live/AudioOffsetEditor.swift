import CoreModel
import LibraryStore
import SwiftUI
import os

/// Yêu cầu mở bảng "Lệch tiếng" của một clip (Phuoc 2026-12-30, mẫu `design/clip-audio-offset.html`).
struct AudioOffsetEditRequest: Identifiable, Equatable {
    let id = UUID()
    let media: MediaID
}

extension AppEnvironment {
    /// Lệch tiếng (mili giây) của media `id`, 0 khi không lệch.
    func audioOffset(_ id: MediaID) -> Int {
        library?.media[id]?.effectiveAudioOffsetMilliseconds ?? 0
    }

    /// Sửa Lệch tiếng được: có thư viện và không Khoá (như "Khi phát hết", "Mốc của clip").
    var canEditAudioOffset: Bool {
        library != nil && show?.state.isLocked != true
    }

    /// Mở bảng Lệch tiếng của `id` (chỉ video, không phải Nền chuyển động).
    func editAudioOffset(_ id: MediaID) {
        guard let info = library?.media[id], info.kind == .video, !info.isGeneratedBackground else { return }
        audioOffsetEdit = AudioOffsetEditRequest(media: id)
    }

    /// Lưu Lệch tiếng cho media `id` (kẹp ±500 ms, 0 là bỏ). Thư viện đổi thì clip đang lên màn dựng lại tại chỗ đang
    /// chạy (`LibraryMediaLocator.update` → `RenderEngine.audioOffsetsDidChange`). Đang Khoá thì không lưu.
    func setAudioOffset(_ id: MediaID, _ milliseconds: Int) {
        guard canEditAudioOffset, let library, var info = library.media[id], info.kind == .video else { return }
        let next = MediaAssetInfo.normalizedAudioOffset(milliseconds)
        guard info.audioOffsetMilliseconds != next else { return }
        info.audioOffsetMilliseconds = next
        let updated = info
        Task {
            do {
                try await library.updateMediaInfo(updated)
            } catch {
                let reason = String(describing: error)
                Logger(.media, "AudioOffset").error("Không lưu được Lệch tiếng: \(reason, privacy: .public)")
            }
        }
    }
}

/// Chữ của Lệch tiếng trên thẻ clip, dải tua và trong bảng.
enum AudioOffsetText {
    /// "+80 ms", "−40 ms", "0 ms".
    static func value(_ milliseconds: Int) -> String {
        if milliseconds > 0 { return "+\(milliseconds) ms" }
        if milliseconds < 0 { return "−\(-milliseconds) ms" }
        return "0 ms"
    }

    /// Huy hiệu ngắn trên thẻ clip: "♪ +80".
    static func badge(_ milliseconds: Int) -> String {
        milliseconds > 0 ? "♪ +\(milliseconds)" : "♪ −\(-milliseconds)"
    }

    /// Câu giải thích dưới thanh kéo.
    static func summary(_ milliseconds: Int) -> String {
        if milliseconds > 0 { return UIText.s("Tiếng trễ hơn hình %@ ms.", "\(milliseconds)") }
        if milliseconds < 0 { return UIText.s("Tiếng sớm hơn hình %@ ms.", "\(-milliseconds)") }
        return String(localized: "Tiếng và hình phát như tệp gốc.")
    }
}

/// Bảng "Lệch tiếng" của một clip: thanh kéo −500 đến +500 ms (bước 10), nút ±10 ms (⌥[ ⌥]) và ±1 khung, ô gõ số,
/// "Về 0". Mỗi lần đổi lưu sau 0,3 giây đứng yên (kéo thì lưu khi thả), để clip đang chiếu chỉ dựng lại một lần.
struct AudioOffsetEditor: View {
    let media: MediaID
    let onClose: (() -> Void)?
    @Environment(AppEnvironment.self) private var environment

    @State private var value: Double = 0
    @State private var typed = ""
    @State private var loaded = false
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    /// Một khung ở 30 hình mỗi giây, làm tròn.
    static let frameStep = 33
    static let step = 10

    private var info: MediaAssetInfo? { environment.library?.media[media] }
    private var editable: Bool { environment.canEditAudioOffset }
    private var range: ClosedRange<Int> { MediaAssetInfo.audioOffsetRange }
    private var current: Int { Int(saturating: value.rounded()) }
    private var isOnScreen: Bool { environment.transportInfos.contains { $0.mediaID == media } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            head
            slider
            buttons
            Text(verbatim: AudioOffsetText.summary(current) + " " + String(localized: hint))
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgWindow))
            foot
        }
        .padding(16)
        .frame(width: 480)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
        .onDisappear(perform: flush)
    }

    private var hint: String.LocalizationValue {
        "Nghe tiếng tới trước môi thì kéo sang phải (+). Nghe tiếng tới sau môi thì kéo sang trái (−)."
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Lệch tiếng").font(Typography.blockTitle).foregroundStyle(Palette.text)
                Text(verbatim: info?.originalName ?? String(localized: "Clip không còn trong thư viện"))
                    .font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if !editable {
                    Pill(
                        text: String(localized: "Đang Khoá: chỉ xem"), foreground: Palette.text2,
                        background: Palette.bgRaised)
                }
            }
            Text("Chỉ clip này. Hệ thống nhớ cho mọi lần phát sau.")
                .font(Typography.caption).foregroundStyle(Palette.text3)
        }
    }

    private var slider: some View {
        VStack(spacing: 2) {
            Slider(value: $value, in: Double(range.lowerBound)...Double(range.upperBound), step: Double(Self.step)) {
                editing in
                if !editing { commit(current, delay: false) }
            }
            .controlSize(.small)
            .tint(Palette.accent)
            .disabled(!editable)
            .accessibilityLabel(Text("Lệch tiếng"))
            .accessibilityValue(Text(verbatim: AudioOffsetText.value(current)))
            HStack {
                Text(verbatim: AudioOffsetText.value(range.lowerBound))
                Spacer()
                Text(verbatim: "0")
                Spacer()
                Text(verbatim: AudioOffsetText.value(range.upperBound))
            }
            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(Palette.text3)
        }
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            nudge(String(localized: "−1 khung"), by: -Self.frameStep)
                .help(Text("Lùi một khung (33 ms ở 30 hình mỗi giây)"))
            nudge("−10", by: -Self.step)
                .keyboardShortcut("[", modifiers: .option)
                .help(Text("Bớt 10 ms (⌥[)"))
            TextField("", text: $typed)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .padding(.horizontal, 8)
                .frame(width: 96, height: 26)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgWindow))
                .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.accentLine, lineWidth: 1))
                .focused($fieldFocused)
                .disabled(!editable)
                .onSubmit(applyTyped)
                .onChange(of: fieldFocused) { _, focused in if !focused { applyTyped() } }
                .accessibilityLabel(Text("Số mili giây lệch"))
            nudge("+10", by: Self.step)
                .keyboardShortcut("]", modifiers: .option)
                .help(Text("Thêm 10 ms (⌥])"))
            nudge(String(localized: "+1 khung"), by: Self.frameStep)
                .help(Text("Tới một khung (33 ms ở 30 hình mỗi giây)"))
            Spacer(minLength: 4)
            Button("Về 0") { set(0, delay: false) }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!editable || current == 0)
        }
    }

    private func nudge(_ title: String, by delta: Int) -> some View {
        Button {
            set(current + delta, delay: true)
        } label: {
            Text(verbatim: title)
        }
        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
        .disabled(!editable)
    }

    private var foot: some View {
        HStack(spacing: 8) {
            if isOnScreen {
                Circle().fill(Palette.ok).frame(width: 7, height: 7).accessibilityHidden(true)
                Text("Đang chiếu: đổi là áp ngay lên màn và tiếng ra loa")
            } else {
                Text("Áp từ lần phát tới")
            }
            Spacer(minLength: 8)
            Text(verbatim: "⌥[  ⌥]").font(.system(size: 11, design: .monospaced))
            if let onClose {
                Button("Xong", action: onClose)
                    .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .font(.system(size: 11.5)).foregroundStyle(Palette.text3)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let start = environment.audioOffset(media)
        value = Double(start)
        typed = AudioOffsetText.value(start)
    }

    /// Đổi giá trị trên bảng rồi lưu (nút bấm liên tiếp gộp lại một lần lưu).
    private func set(_ milliseconds: Int, delay: Bool) {
        let clamped = min(max(milliseconds, range.lowerBound), range.upperBound)
        value = Double(clamped)
        typed = AudioOffsetText.value(clamped)
        commit(clamped, delay: delay)
    }

    private func applyTyped() {
        let digits = typed.replacingOccurrences(of: "−", with: "-").filter { "-+0123456789".contains($0) }
        guard let number = Int(digits.replacingOccurrences(of: "+", with: "")) else {
            typed = AudioOffsetText.value(current)
            return
        }
        set(number, delay: false)
    }

    private func commit(_ milliseconds: Int, delay: Bool) {
        typed = AudioOffsetText.value(milliseconds)
        saveTask?.cancel()
        guard delay else {
            saveTask = nil
            environment.setAudioOffset(media, milliseconds)
            return
        }
        saveTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            saveTask = nil
            environment.setAudioOffset(media, milliseconds)
        }
    }

    /// Đóng bảng giữa lúc chờ lưu: lưu ngay.
    private func flush() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        environment.setAudioOffset(media, current)
    }
}

/// Chip "♪ Tiếng +80 ms" trên dải tua của clip đang tua khi clip có Lệch tiếng; bấm mở bảng ngay tại chip.
struct AudioOffsetChip: View {
    let media: MediaID
    @Environment(AppEnvironment.self) private var environment
    @State private var open = false

    var body: some View {
        let offset = environment.audioOffset(media)
        if offset != 0 {
            Button {
                open = true
            } label: {
                Text(verbatim: "♪ " + String(localized: "Tiếng") + " " + AudioOffsetText.value(offset))
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Palette.accent)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Palette.accentSoft))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Palette.accentLine, lineWidth: 1))
                    .fixedSize()
            }
            .buttonStyle(.plain)
            .help(Text("Lệch tiếng của clip này. Bấm để chỉnh."))
            .popover(isPresented: $open, arrowEdge: .top) {
                AudioOffsetEditor(media: media, onClose: nil)
            }
        }
    }
}
