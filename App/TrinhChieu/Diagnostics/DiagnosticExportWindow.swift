import AppKit
import CoreModel
import LibraryStore
import Observation
import SwiftUI
import UniformTypeIdentifiers

/// Trạng thái hộp Xuất gói chẩn đoán.
@MainActor
@Observable
final class DiagnosticExportModel {
    var range: DiagnosticBundleRange = .session {
        didSet { if range != oldValue { rebuild() } }
    }
    private(set) var bundle: DiagnosticBundle?
    private(set) var isBuilding = false
    private(set) var isSaving = false
    var showsSummary = false
    var failure: String?

    private let sources: DiagnosticBundleSources
    private var task: Task<Void, Never>?
    private var generation = 0

    init(sources: DiagnosticBundleSources) {
        self.sources = sources
    }

    /// Dựng lại gói cho khoảng đang chọn, ở nền; lần dựng mới thay lần cũ.
    func rebuild() {
        generation += 1
        let ticket = generation
        let sources = sources
        let range = range
        isBuilding = true
        task?.cancel()
        task = Task { [weak self] in
            let bundle = await DiagnosticBundleBuilder.build(sources, range: range)
            guard let self, self.generation == ticket else { return }
            self.bundle = bundle
            self.isBuilding = false
        }
    }

    func cancel() {
        task?.cancel()
    }

    func markSaving(_ saving: Bool) {
        isSaving = saving
    }
}

/// Hộp Xuất gói chẩn đoán (TR.9 mục 2.3, mẫu `design/diagnostics.html` mục 3): chọn khoảng thời gian, xem gói có gì
/// và Hệ thống đã che gì, xem tóm tắt, rồi mới chọn nơi lưu. Thay hộp lưu tệp cũ. Hệ thống không tự gửi gói đi đâu.
@MainActor
final class DiagnosticExportWindow: NSObject, NSWindowDelegate {
    let model: DiagnosticExportModel
    private let window: NSWindow
    private let onClose: () -> Void
    /// Gọi sau khi lưu xong (để ghi sự kiện `diag-030`).
    var onSaved: ((DiagnosticBundle) -> Void)?

    init(sources: DiagnosticBundleSources, onClose: @escaping () -> Void) {
        model = DiagnosticExportModel(sources: sources)
        self.onClose = onClose
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
            styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.title = String(localized: "Xuất gói chẩn đoán")
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Palette.bgPanel)
        window.delegate = self
        let view = DiagnosticExportView(
            model: model, cancel: { [weak self] in self?.window.close() }, save: { [weak self] in self?.save() })
        window.contentView = NSHostingView(rootView: view)
        model.rebuild()
    }

    func show() {
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        model.cancel()
        onClose()
    }

    private func save() {
        guard let bundle = model.bundle, !model.isSaving else { return }
        let panel = NSSavePanel()
        panel.title = String(localized: "Lưu gói chẩn đoán")
        panel.nameFieldStringValue = UIText.s("Chẩn đoán TrinhChieu %@.zip", Self.dayStamp())
        panel.allowedContentTypes = [.zip]
        // Cửa sổ riêng thay vì tấm trượt: tấm lưu rộng hơn cửa sổ 560 nên nút Lưu nằm ngoài mép (thử tay 26/12).
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                await self?.write(bundle, to: url)
            }
        }
    }

    private func write(_ bundle: DiagnosticBundle, to url: URL) async {
        model.markSaving(true)
        defer { model.markSaving(false) }
        do {
            try await Task.detached(priority: .userInitiated) { try bundle.write(to: url) }.value
            onSaved?(bundle)
            NSWorkspace.shared.activateFileViewerSelecting([url])
            window.close()
        } catch {
            model.failure = UIText.s("Hệ thống chưa lưu được gói: %@", error.localizedDescription)
        }
    }

    private static func dayStamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

private struct DiagnosticExportView: View {
    @Bindable var model: DiagnosticExportModel
    let cancel: () -> Void
    let save: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Xuất gói chẩn đoán").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Text("Gói là một tệp ZIP lưu ra máy của bạn. Bạn tự quyết có gửi cho người phát triển hay không.")
                .font(Typography.caption).foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
            label("Khoảng thời gian")
            SegmentedChoice(
                options: DiagnosticBundleRange.allCases.map { .init(value: $0, title: title($0)) },
                selection: $model.range, accessibilityTitle: Text("Khoảng thời gian"))
            label("Gói gồm")
            files
            redactionBox.padding(.top, 12)
            if let failure = model.failure {
                Text(verbatim: failure).font(Typography.caption).foregroundStyle(Palette.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
            Spacer(minLength: 0)
            footer.padding(.top, 14)
        }
        .padding(EdgeInsets(top: 30, leading: 20, bottom: 16, trailing: 20))
        .frame(width: 560, height: 520, alignment: .topLeading)
        .background(Palette.bgPanel)
        .sheet(isPresented: $model.showsSummary) { summarySheet }
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text).font(Typography.caption).foregroundStyle(Palette.text2).padding(.top, 12).padding(.bottom, 6)
    }

    private func title(_ range: DiagnosticBundleRange) -> String {
        switch range {
        case .session: return String(localized: "Buổi này")
        case .day: return String(localized: "24 giờ qua")
        case .week: return String(localized: "7 ngày qua")
        }
    }

    @ViewBuilder private var files: some View {
        if let bundle = model.bundle {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(bundle.files.enumerated()), id: \.element.name) { index, file in
                        if index > 0 { Hairline() }
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: "checkmark.square.fill").foregroundStyle(Palette.accent)
                                .font(Typography.caption).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: file.name).font(Typography.number).foregroundStyle(Palette.text)
                                    .lineLimit(1).truncationMode(.middle).help(file.name)
                                Text(verbatim: file.purpose).font(Typography.small).foregroundStyle(Palette.text3)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 8)
                            Text(verbatim: Self.size(file.data.count)).font(Typography.numberSmall)
                                .foregroundStyle(Palette.text3)
                        }
                        .padding(.vertical, 5)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            .frame(maxHeight: 190)
            .opacity(model.isBuilding ? 0.5 : 1)
        } else {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Đang gom dữ liệu…").font(Typography.caption).foregroundStyle(Palette.text2)
            }
            .frame(height: 60)
        }
    }

    private var redactionBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            let bundle = model.bundle
            let total = bundle?.redactedTotal ?? 0
            Text(
                verbatim: total == 0
                    ? String(localized: "Bộ quét không phải che chỗ nào")
                    : UIText.s("Đã che %@ chỗ trước khi đóng gói", "\(total)")
            )
            .font(Typography.controlStrong).foregroundStyle(Palette.text)
            VStack(alignment: .leading, spacing: 2) {
                if let bundle {
                    ForEach(bundle.redactions.keys.sorted(), id: \.self) { kind in
                        if let count = bundle.redactions[kind], count > 0 {
                            Text(verbatim: "• \(count) \(kind.vietnameseName)")
                        }
                    }
                }
                Text(
                    "• Gói không có lời bài hát, câu Kinh Thánh, tên bài, tên tệp, lời phiên dịch, tên người dự Zoom"
                )
                .fixedSize(horizontal: false, vertical: true)
            }
            .font(Typography.caption).foregroundStyle(Palette.text2)
        }
        .padding(EdgeInsets(top: 9, leading: 11, bottom: 9, trailing: 11))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.bgWindow)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if let bundle = model.bundle {
                Text(verbatim: UIText.s("Khoảng %@", Self.size(bundle.totalBytes)))
                    .font(Typography.small).foregroundStyle(Palette.text3)
            }
            Spacer()
            Button("Huỷ", action: cancel)
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
            Button("Xem tóm tắt") { model.showsSummary = true }
                .buttonStyle(ControlButtonStyle())
                .disabled(model.bundle == nil)
            Button("Lưu gói…", action: save)
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(model.bundle == nil || model.isBuilding || model.isSaving)
        }
    }

    private var summarySheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "TOM-TAT.md").font(Typography.blockTitle).foregroundStyle(Palette.text)
            ScrollView {
                Text(verbatim: model.bundle?.summary ?? "")
                    .font(Typography.number).foregroundStyle(Palette.text2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Đóng") { model.showsSummary = false }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 520, height: 440)
        .background(Palette.bgPanel)
    }

    /// Cỡ tệp kiểu Việt: "3,1 MB", "820 KB"; tệp dưới 1 KB hiện số byte thay vì "0 KB".
    static func size(_ bytes: Int) -> String {
        if bytes < 1000 { return UIText.s("%@ byte", "\(max(bytes, 0))") }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        return formatter.string(fromByteCount: Int64(bytes))
    }
}
