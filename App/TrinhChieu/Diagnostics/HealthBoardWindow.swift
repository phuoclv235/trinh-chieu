import AppKit
import CoreModel
import LibraryStore
import Observation
import SwiftUI

/// Trạng thái Bảng Tình trạng: đọc sổ sự kiện (bộ nhớ, gồm bản đang gộp) và số đo 10 phút của bộ đo sức khoẻ mỗi
/// 2 giây khi cửa sổ đang mở, rồi dựng hàng bằng ``HealthBoard`` (thuần, nhẹ). Cửa sổ đóng là thôi đọc.
@MainActor
@Observable
final class HealthBoardModel {
    static let refreshInterval: Duration = .seconds(2)

    var filter: HealthBoard.TimelineFilter = .all {
        didSet { if filter != oldValue { rebuildTimeline() } }
    }
    private(set) var devices: [HealthBoard.DeviceRow] = []
    private(set) var metrics: [HealthBoard.MetricRow] = []
    private(set) var verdict = HealthBoard.verdict(devices: [], health: [])
    private(set) var timeline: [HealthBoard.TimelineRow] = []
    private(set) var now = Date()
    /// Vừa bấm "Đánh dấu lúc này": hiện chữ xác nhận ngắn trên nút.
    private(set) var justMarked = false

    let launchedAt: Date
    private let journal: EventJournalStore?
    private let samples: @Sendable () -> [HealthSample]
    private var events: [DiagnosticEvent] = []
    private var loop: Task<Void, Never>?
    private var markReset: Task<Void, Never>?

    init(journal: EventJournalStore?, launchedAt: Date, samples: @escaping @Sendable () -> [HealthSample]) {
        self.journal = journal
        self.launchedAt = launchedAt
        self.samples = samples
    }

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: Self.refreshInterval)  // im-lang: huỷ vòng đọc khi đóng cửa sổ
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        markReset?.cancel()
    }

    func refresh() async {
        let read = await journal?.live() ?? []
        let samples = samples()
        let now = Date()
        events = read
        self.now = now
        devices = HealthBoard.devices(events: read, launchedAt: launchedAt, now: now)
        metrics = HealthBoard.metrics(samples: samples, events: read, now: now)
        verdict = HealthBoard.verdict(devices: devices, health: metrics)
        rebuildTimeline()
    }

    func marked() {
        justMarked = true
        markReset?.cancel()
        markReset = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))  // im-lang: chỉ là thời gian hiện chữ xác nhận
            guard !Task.isCancelled else { return }
            self?.justMarked = false
        }
        Task { await refresh() }
    }

    private func rebuildTimeline() {
        timeline = HealthBoard.timeline(events, filter: filter)
    }

    /// "Mở lúc 08:42 · đã chạy 1 giờ 07 phút".
    var sessionLine: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        let elapsed = max(0, Int(saturating: now.timeIntervalSince(launchedAt)) / 60)
        let hours = elapsed / 60
        let minutes = elapsed % 60
        let duration =
            hours > 0
            ? UIText.s("%@ giờ %@ phút", "\(hours)", minutes < 10 ? "0\(minutes)" : "\(minutes)")
            : UIText.s("%@ phút", "\(minutes)")
        return UIText.s("Mở lúc %@ · đã chạy %@", formatter.string(from: launchedAt), duration)
    }
}

/// Bảng Tình trạng (TR.9 mục 2.2, mẫu `design/diagnostics.html` mục 1): thiết bị và kết nối có dải nhịp 10 phút,
/// sức khoẻ máy, dòng thời gian của buổi. Cửa sổ riêng, kéo sang màn khác được; không chặn màn điều khiển.
@MainActor
final class HealthBoardWindow: NSObject, NSWindowDelegate {
    let model: HealthBoardModel
    private let window: NSWindow
    private let onClose: () -> Void
    private var hasSavedFrame: Bool
    private static let frameName = "HealthBoardWindow"

    init(
        model: HealthBoardModel, mark: @escaping () -> Void, export: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.model = model
        self.onClose = onClose
        hasSavedFrame = false
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView], backing: .buffered,
            defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.title = String(localized: "Tình trạng")
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(Palette.bgWindow)
        window.minSize = NSSize(width: 900, height: 560)
        hasSavedFrame = window.setFrameUsingName(Self.frameName)
        window.setFrameAutosaveName(Self.frameName)
        window.delegate = self
        let view = HealthBoardView(
            model: model,
            mark: { [weak model] in
                mark()
                model?.marked()
            }, export: export)
        window.contentView = NSHostingView(rootView: view)
    }

    func show() {
        if !window.isVisible, !hasSavedFrame {
            window.center()
            hasSavedFrame = true
        }
        model.start()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        model.stop()
        onClose()
    }
}

private struct HealthBoardView: View {
    @Bindable var model: HealthBoardModel
    let mark: () -> Void
    let export: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            verdictStrip
            HStack(alignment: .top, spacing: 0) {
                devicePane
                Rectangle().fill(Palette.line).frame(width: 1)
                healthPane.frame(width: 330)
            }
            .frame(maxHeight: 360)
            Hairline()
            timelinePane
        }
        .background(Palette.bgWindow)
    }

    // MARK: Thanh tiêu đề

    private var titleBar: some View {
        HStack(spacing: 10) {
            Text("Tình trạng").font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Text(verbatim: model.sessionLine).font(Typography.caption).foregroundStyle(Palette.text3)
            Spacer()
            Button(action: mark) {
                HStack(spacing: 6) {
                    Image(systemName: model.justMarked ? "checkmark" : "flag").accessibilityHidden(true)
                    Text(model.justMarked ? String(localized: "Đã đánh dấu") : String(localized: "Đánh dấu lúc này"))
                    Text(verbatim: "⌥⌘J").font(Typography.numberSmall).foregroundStyle(Palette.text3)
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .help(Text("Ghi một mốc vào sổ sự kiện, để sau buổi biết chỗ nào bạn thấy lạ"))
            Button("Xuất gói chẩn đoán…", action: export)
                .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
        }
        .padding(.leading, Metrics.trafficLightInset)
        .padding(.trailing, 14)
        .frame(height: 44)
        .background(Palette.bgPanel)
        .overlay(alignment: .bottom) { Hairline() }
    }

    // MARK: Kết luận

    private var verdictStrip: some View {
        HStack(spacing: 10) {
            Lamp(style: .steady(Self.color(model.verdict.level)))
            Text(verbatim: model.verdict.title).font(Typography.bodyStrong).foregroundStyle(Palette.text)
            Text(verbatim: model.verdict.detail).font(Typography.body).foregroundStyle(Palette.text2)
                .lineLimit(1).truncationMode(.tail).help(model.verdict.detail)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Self.soft(model.verdict.level))
        .overlay(alignment: .bottom) { Hairline() }
        .accessibilityElement(children: .combine)
    }

    // MARK: Thiết bị

    private var devicePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            groupHeader(Text("Thiết bị và kết nối"), trailing: Text("Rớt trong buổi"))
            HStack(spacing: 12) {
                Color.clear.frame(width: 190 + 118 + 12, height: 1)
                HStack {
                    Text("10 phút trước")
                    Spacer()
                    Text("bây giờ")
                }
                Color.clear.frame(width: 62, height: 1)
            }
            .font(Typography.small).foregroundStyle(Palette.text3)
            .padding(.horizontal, 8).padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(model.devices) { row in DeviceRowView(row: row) }
                }
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: Sức khoẻ máy

    private var healthPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            groupHeader(Text("Sức khoẻ máy"), trailing: nil)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(model.metrics.enumerated()), id: \.element.id) { index, metric in
                        if index > 0 { Hairline() }
                        MetricRowView(metric: metric).padding(.vertical, 7)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 14, leading: 16, bottom: 16, trailing: 16))
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.bgPanel)
    }

    // MARK: Dòng thời gian

    private var timelinePane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                groupHeader(Text("Dòng thời gian của buổi"), trailing: nil)
                Spacer()
                SegmentedChoice(
                    options: HealthBoard.TimelineFilter.allCases.map { .init(value: $0, title: Self.title($0)) },
                    selection: $model.filter, accessibilityTitle: Text("Lọc theo mức"), small: true
                )
                .frame(width: 300)
            }
            if model.timeline.isEmpty {
                Text("Chưa có sự kiện nào trong buổi này")
                    .font(Typography.caption).foregroundStyle(Palette.text3)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(model.timeline) { row in
                            Hairline()
                            TimelineRowView(row: row).padding(.vertical, 5)
                        }
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func groupHeader(_ title: Text, trailing: Text?) -> some View {
        HStack {
            title.font(Typography.small.weight(.semibold)).textCase(.uppercase).tracking(0.4)
            Spacer()
            if let trailing { trailing.font(Typography.small) }
        }
        .foregroundStyle(Palette.text3)
        .padding(.bottom, 8)
    }

    static func title(_ filter: HealthBoard.TimelineFilter) -> String {
        switch filter {
        case .all: return String(localized: "Tất cả")
        case .warnings: return String(localized: "Cảnh báo và lỗi")
        case .errors: return String(localized: "Chỉ lỗi")
        }
    }

    static func color(_ level: HealthBoard.Level) -> Color {
        switch level {
        case .ok: return Palette.ok
        case .attention: return Palette.late
        case .problem: return Palette.danger
        }
    }

    static func soft(_ level: HealthBoard.Level) -> Color {
        switch level {
        case .ok: return Palette.bgPanel
        case .attention: return Palette.late.opacity(0.1)
        case .problem: return Palette.danger.opacity(0.12)
        }
    }
}

private struct DeviceRowView: View {
    let row: HealthBoard.DeviceRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 12) {
                Text(verbatim: row.role.localizedName.capitalizedFirstLetter)
                    .font(Typography.body.weight(.medium)).foregroundStyle(Palette.text)
                    .lineLimit(2).truncationMode(.tail).fixedSize(horizontal: false, vertical: true)
                    .frame(width: 190, alignment: .leading)
                HStack(spacing: 6) {
                    Lamp(style: .steady(HealthBoardView.color(row.level)))
                    Text(verbatim: row.status).font(Typography.caption)
                        .foregroundStyle(row.level == .ok ? Palette.text2 : HealthBoardView.color(row.level))
                        .lineLimit(1)
                }
                .frame(width: 118, alignment: .leading)
                TraceView(marks: row.marks).frame(height: 14)
                Text(verbatim: UIText.s("%@ lần", "\(row.drops)"))
                    .font(Typography.numberSmall)
                    .foregroundStyle(row.level == .ok ? Palette.text3 : Palette.text)
                    .frame(width: 62, alignment: .trailing)
            }
            if let hint = row.hint {
                Text(verbatim: hint).font(Typography.caption).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 3)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 3)
        .frame(minHeight: 30)
        .background(HealthBoardView.soft(row.level == .ok ? .ok : row.level).opacity(row.level == .ok ? 0 : 1))
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(verbatim: "\(row.role.localizedName), \(row.status), \(UIText.s("%@ lần", "\(row.drops)"))"))
    }
}

/// Dải nhịp 10 phút: 60 vạch, vẽ một lần bằng `Canvas` (không 60 view).
private struct TraceView: View {
    let marks: [HealthBoard.Mark]

    var body: some View {
        Canvas { context, size in
            let count = max(1, marks.count)
            let gap: CGFloat = 1
            let width = max(1, (size.width - gap * CGFloat(count - 1)) / CGFloat(count))
            for (index, mark) in marks.enumerated() {
                let x = CGFloat(index) * (width + gap)
                let tall = mark == .absent || mark == .unsteady
                let height: CGFloat = tall ? 12 : 8
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: width, height: height)
                let path = Path(roundedRect: rect, cornerRadius: 1)
                switch mark {
                case .present: context.fill(path, with: .color(Palette.ok.opacity(0.42)))
                case .absent: context.stroke(path.strokedPath(.init(lineWidth: 1)), with: .color(Palette.danger))
                case .unsteady: context.fill(path, with: .color(Palette.late))
                case .unknown: context.fill(path, with: .color(Palette.line))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private struct MetricRowView: View {
    let metric: HealthBoard.MetricRow

    var body: some View {
        let tint = metric.level == .ok ? nil : HealthBoardView.color(metric.level)
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(verbatim: metric.title).font(Typography.body).foregroundStyle(Palette.text2)
                Spacer()
                Text(verbatim: metric.value).font(Typography.number).foregroundStyle(tint ?? Palette.text)
            }
            if let detail = metric.detail {
                Text(verbatim: detail).font(Typography.small).foregroundStyle(tint ?? Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct TimelineRowView: View {
    let row: HealthBoard.TimelineRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: row.time).font(Typography.numberSmall).foregroundStyle(Palette.text3)
                .frame(width: 62, alignment: .leading)
            Text(verbatim: row.isMark ? "" : row.code).font(Typography.numberSmall).foregroundStyle(Palette.text3)
                .frame(width: 84, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Lamp(style: lamp).offset(y: -1)
                Text(verbatim: row.isMark ? String(localized: "Mốc của người trực") : row.text)
                    .font(row.isMark ? Typography.bodyStrong : Typography.body)
                    .foregroundStyle(row.isMark ? Palette.accent : Palette.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: row.action).font(Typography.caption).foregroundStyle(Palette.text2)
                .frame(maxWidth: 300, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var lamp: Lamp.Style {
        if row.isMark { return .steady(Palette.accent) }
        switch row.severity {
        case .info: return .steady(Palette.ok)
        case .warning: return .steady(Palette.late)
        case .error: return .steady(Palette.danger)
        }
    }
}

extension String {
    /// Viết hoa chữ đầu (tên vai đứng đầu hàng).
    fileprivate var capitalizedFirstLetter: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}
