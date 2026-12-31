import AppKit
import CoreModel
import LiveCaption
import SwiftUI

/// Khối "Phiên dịch" ở cột phải màn Trực tiếp: bản gọn của mẫu `design/translation.js` (TP.1m, TP.4m) cho sự kiện
/// 2026-12-03 (Phuoc: "Nên có các nút bấm để thao tác trực quan"). Bật tắt, chiều dịch, người nói mới, bối cảnh buổi
/// nhóm, phụ đề trên từng đầu ra; mỗi nút làm đúng việc của mục cùng tên trong menu Phiên dịch.
struct InterpretationBlock: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var controller
    @Environment(\.openWindow) private var openWindow
    /// Tên thiết bị vào đang chọn, đọc một lần khi hiện bảng (đọc CoreAudio mỗi lần vẽ thì tốn).
    @State private var sourceName = ""

    /// Đang nghỉ dịch thì chữ vàng cho dễ thấy.
    private var statusColor: Color {
        controller.status == InterpretationController.restingStatus ? Palette.late : Palette.text3
    }

    var body: some View {
        full
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            // Bối cảnh dịch đi theo chương trình đang mở: đổi chương trình là đổi bối cảnh, cả khi đang dịch.
            .task(id: environment.activePlan?.id) { controller.syncEventContext(environment) }
            .task(id: controller.inputDeviceUID) { sourceName = Self.sourceName(uid: controller.inputDeviceUID) }
    }

    /// Tên nguồn tiếng cho hàng "Nguồn tiếng" (TP.4m): thiết bị đã chọn, không thì thiết bị vào của hệ thống.
    private static func sourceName(uid: String?) -> String {
        if let uid {
            return AudioDevices.inputs().first { $0.uniqueID == uid }?.name
                ?? UIText.s("%@ (đang không cắm)", "\(uid)")
        }
        if let id = AudioDevices.defaultInputID(), let name = AudioDevices.name(of: id) { return name }
        return String(localized: "Theo hệ thống")
    }

    private var isListening: Bool { controller.isRunning || controller.listensOnly }

    /// Hàng "Nguồn tiếng" của mẫu TP.1m/TP.4m: tên nguồn trên một dòng riêng (xuống dòng chứ không cắt chữ), dưới là
    /// mức âm và đèn gửi tiếng.
    private var sourceRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "mic").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
                (Text("Nguồn tiếng: ") + Text(verbatim: sourceName).foregroundStyle(Palette.text2).bold())
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 6) {
                InputLevelMeter(level: isListening ? controller.inputLevel : 0, segmentWidth: 4)
                Spacer(minLength: 6)
                AudioSendIndicator(sending: controller.isSendingAudio, listening: isListening, compact: false)
            }
        }
    }

    /// Chi phí dịch của lần Bật này (TP.4m mục 4); ẩn khi tắt hay chưa có lượt dịch nào.
    @ViewBuilder private var costLine: some View {
        if controller.isRunning, let cost = controller.sessionCostUSD {
            Text(verbatim: Self.costText(cost))
                .font(Typography.small)
                .foregroundStyle(Palette.text3)
                .help(
                    Text("Tính theo token thật của bộ dịch Claude từ lúc Bật; chưa gồm phí nhận dạng tiếng nói Gemini"))
        }
    }

    nonisolated static func costText(_ cost: Double) -> String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))
        if cost < 0.01 { return UIText.s("Buổi này: dưới %@ USD tiền dịch", 0.01.formatted(style)) }
        return UIText.s("Buổi này: khoảng %@ USD tiền dịch", cost.formatted(style))
    }

    /// Mở Thư viện › Nhật ký buổi nhóm ở buổi mới nhất, hộp Xuất chọn sẵn Bản chép (TA.3).
    private func exportTranscript() {
        let defaults = UserDefaults.standard
        defaults.set(LibraryWindow.Section.serviceLog.rawValue, forKey: LibraryWindow.sectionKey)
        defaults.set(Date().timeIntervalSince1970, forKey: ServiceLogPane.transcriptRequestKey)
        openWindow(id: LibraryWindow.windowID)
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Lamp(style: controller.isRunning || controller.listensOnly ? .breathing(Palette.ok) : .off)
                Text("Phiên dịch").blockTitleStyle()
                Text(verbatim: controller.status).font(Typography.caption).foregroundStyle(statusColor)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button {
                    controller.toggle(environment)
                } label: {
                    Text(verbatim: controller.isRunning ? String(localized: "Tắt") : String(localized: "Bật"))
                }
                .buttonStyle(ControlButtonStyle(kind: controller.isRunning ? .standard : .primary, small: true))
                .help(Text("Bật hoặc tắt phiên dịch (⌃⌥⌘I)"))
            }
            sourceRow
            ListenForSuggestionsToggle()
            if controller.isRunning, !controller.recentLines.isEmpty {
                RecentCaptionLines(lines: controller.recentLines)
            }
            costLine
            Picker(selection: direction) {
                ForEach(InterpretationDirection.allCases) { direction in
                    Text(verbatim: direction.title).tag(direction)
                }
            } label: {
                Text("Chiều dịch")
            }
            // Menu chứ không phải nút chia đoạn: ba chiều dịch dài hơn cột phải hẹp, nút chia đoạn không co lại được
            // và đẩy cả cột tràn ra ngoài cửa sổ (Phuoc 2026-12-03).
            .pickerStyle(.menu)
            .labelsHidden()
            .help(Text("Đổi chiều khi đang dịch thì Hệ thống nối lại ngay"))
            HStack(spacing: 8) {
                Button {
                    controller.newSpeaker()
                } label: {
                    Text("Người nói mới")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!controller.isRunning && !controller.listensOnly)
                .help(Text("Trao mic: bộ dịch quên ngữ cảnh và phong cách của người trước (⌃⌥⌘N)"))
                Button {
                    controller.askEventContext(environment)
                } label: {
                    Text(
                        verbatim: controller.eventContext.isEmpty
                            ? String(localized: "Bối cảnh…") : String(localized: "Bối cảnh (đã có)…"))
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Chủ đề, tên riêng, thuật ngữ của buổi nhóm để dịch sát hơn"))
            }
            if !controller.isRunning, controller.hasTranscript {
                Button {
                    exportTranscript()
                } label: {
                    Label {
                        Text("Xuất lời buổi này…")
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Phụ đề .srt, .vtt cho bản ghi hình, hay văn bản song ngữ"))
            }
            HStack(spacing: 8) {
                captionToggle(.program, title: "LED")
                captionToggle(.broadcast, title: "Zoom")
                captionToggle(.stage, title: String(localized: "Màn nhắc"))
            }
            HStack(spacing: 8) {
                PhoneCaptionToggle(compact: false)
                ZoomCCToggle(compact: false)
            }
            PhoneCaptionDetails()
            ZoomCCDetails()
        }
    }

    private var direction: Binding<InterpretationDirection> {
        Binding(get: { controller.direction }, set: { controller.direction = $0 })
    }

    /// Nút bật tắt phụ đề trên một đầu ra; đèn sáng khi phụ đề đang hiện ở đó.
    private func captionToggle(_ target: OutputTarget, title: String) -> some View {
        let isOn = environment.show?.state.captions.visible.contains(target) ?? false
        return Button {
            environment.send(.setCaptionsVisible(target, !isOn))
            controller.refreshOverlay(environment)
        } label: {
            HStack(spacing: 6) {
                Lamp(style: isOn ? .steady(Palette.ok) : .idle)
                Text(verbatim: title)
            }
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(Text(verbatim: InterpretationCommands.name(target)))
        .accessibilityValue(Text(verbatim: isOn ? String(localized: "Đang hiện") : String(localized: "Đang ẩn")))
    }
}

/// Ô Phiên dịch thu gọn ở dải màn hình (T1.20, Phuoc 2026-12-03: "Phần phiên dịch có thể thu gọn lại"): đèn và tên,
/// nút mở bảng đầy đủ (``InterpretationBlock`` trong bảng nổi); dòng trạng thái; nút Bật dịch hoặc Tắt dịch rộng hết
/// ô; menu Chiều dịch; ba nút phụ đề lên LED, Zoom, Màn nhắc; nút Người nói mới.
struct InterpretationCompactBlock: View {
    /// Tắt khi nằm trong thẻ của ô đầu (cửa sổ hẹp): tên thẻ đã ghi PHIÊN DỊCH kèm đèn, không lặp lại (2026-12-31).
    var showsTitle = true
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var controller
    @State private var showsFull = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                BandFoldButton()
                if showsTitle {
                    Lamp(style: controller.isRunning || controller.listensOnly ? .breathing(Palette.ok) : .off)
                    Text("Phiên dịch").blockTitleStyle()
                }
                Spacer(minLength: 0)
                // Thu gọn thì đèn gửi tiếng chỉ còn chấm (TP.4m mục 5).
                AudioSendIndicator(
                    sending: controller.isSendingAudio,
                    listening: controller.isRunning || controller.listensOnly, compact: true)
                Button {
                    showsFull.toggle()
                } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .medium))
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                .help(Text("Mở bảng phiên dịch đầy đủ: bối cảnh, người nói mới, phụ đề"))
                .accessibilityLabel(Text("Mở bảng phiên dịch đầy đủ"))
                .popover(isPresented: $showsFull, arrowEdge: .bottom) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Button {
                            showsFull = false
                            InterpretationPanel.shared.show(
                                environment: environment, controller: controller, near: Self.panelAnchor())
                        } label: {
                            Label {
                                Text(verbatim: "Ghim")
                            } icon: {
                                Image(systemName: "pin")
                            }
                            .font(Typography.caption)
                        }
                        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                        .help(Text("Ghim bảng thành cửa sổ nổi, giữ mở khi bấm ra ngoài"))
                        .padding([.top, .trailing], 8)
                        InterpretationBlock()
                    }
                    .frame(width: 360)
                    .environment(environment)
                    .environment(controller)
                }
            }
            .frame(height: 18)
            Text(verbatim: controller.status)
                .font(Typography.caption)
                .foregroundStyle(
                    controller.status == InterpretationController.restingStatus ? Palette.late : Palette.text3
                )
                .lineLimit(2)
            Button {
                controller.toggle(environment)
            } label: {
                Text(verbatim: controller.isRunning ? String(localized: "Tắt dịch") : String(localized: "Bật dịch"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ControlButtonStyle(kind: controller.isRunning ? .standard : .primary, small: true))
            .help(Text("Bật hoặc tắt phiên dịch (⌃⌥⌘I)"))
            ListenForSuggestionsToggle()
            Picker(selection: Binding(get: { controller.direction }, set: { controller.direction = $0 })) {
                ForEach(InterpretationDirection.allCases) { direction in
                    Text(verbatim: direction.title).tag(direction)
                }
            } label: {
                Text("Chiều dịch")
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.small)
            HStack(spacing: 4) {
                captionToggle(.program, title: "LED")
                captionToggle(.broadcast, title: "Zoom")
                captionToggle(.stage, title: String(localized: "Nhắc"))
            }
            HStack(spacing: 4) {
                PhoneCaptionToggle(compact: true)
                ZoomCCToggle(compact: true)
            }
            Button {
                controller.newSpeaker()
            } label: {
                Text("Người nói mới").frame(maxWidth: .infinity)
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(!controller.isRunning && !controller.listensOnly)
            .help(Text("Trao mic: bộ dịch quên ngữ cảnh và phong cách của người trước (⌃⌥⌘N)"))
            latestTranslation
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task(id: environment.activePlan?.id) { controller.syncEventContext(environment) }
    }

    /// Câu dịch mới nhất (tối đa ba dòng) theo chiều dịch đang chọn; chưa có câu thì không chiếm chỗ.
    @ViewBuilder private var latestTranslation: some View {
        let frame = environment.show?.state.captions.frame ?? CaptionFrameSnapshot()
        let text = Self.latestText(frame, direction: controller.direction)
        if controller.isRunning, !text.isEmpty {
            Text(verbatim: text)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .lineLimit(3)
                .truncationMode(.head)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 2)
                .accessibilityLabel(Text("Câu dịch mới nhất"))
        }
    }

    /// Dòng cuối của ngôn ngữ đích. Hai chiều: dòng cuối của mỗi ngôn ngữ, có nhãn.
    nonisolated static func latestText(_ frame: CaptionFrameSnapshot, direction: InterpretationDirection) -> String {
        switch direction {
        case .vietnameseToEnglish:
            return frame.lines(for: "en").last ?? ""
        case .englishToVietnamese:
            return frame.lines(for: "vi").last ?? ""
        case .both:
            let parts = [("EN", "en"), ("VI", "vi")].compactMap { label, code in
                frame.lines(for: code).last.map { "\(label) \($0)" }
            }
            return parts.joined(separator: "\n")
        }
    }

    /// Góc trên trái cửa sổ nổi: cạnh trái cửa sổ chính, dưới thanh công cụ.
    private static func panelAnchor() -> NSPoint? {
        guard let frame = NSApp.mainWindow?.frame ?? NSApp.keyWindow?.frame else { return nil }
        return NSPoint(x: frame.minX + 24, y: frame.maxY - 120)
    }

    /// Biểu tượng thay chữ khi ô quá hẹp (không để chữ bị cắt "…").
    static func symbol(_ target: OutputTarget) -> String {
        switch target {
        case .program: return "rectangle.inset.filled"
        case .broadcast: return "video"
        case .stage: return "text.bubble"
        }
    }

    private func captionToggle(_ target: OutputTarget, title: String) -> some View {
        let isOn = environment.show?.state.captions.visible.contains(target) ?? false
        return Button {
            environment.send(.setCaptionsVisible(target, !isOn))
            controller.refreshOverlay(environment)
        } label: {
            DestinationLabel(title: title, systemImage: Self.symbol(target), lamp: isOn ? .steady(Palette.ok) : .idle)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(Text(verbatim: InterpretationCommands.name(target)))
        .accessibilityValue(Text(verbatim: isOn ? String(localized: "Đang hiện") : String(localized: "Đang ẩn")))
    }
}

/// Công tắc "Chỉ nghe để gợi ý câu" khi phiên dịch tắt (TA.1, Phuoc chọn 2026-12-10; mẫu `design/live.html`, trạng
/// thái "Gợi ý câu: chỉ nghe, không dịch"). Đang dịch thì ẩn: gợi ý đã chạy theo phiên dịch.
struct ListenForSuggestionsToggle: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var controller

    var body: some View {
        if !controller.isRunning {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(
                    isOn: Binding(
                        get: { controller.listensWhenOff },
                        set: { controller.setListensWhenOff($0, environment: environment) })
                ) {
                    Text("Chỉ nghe để gợi ý câu")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.text2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
                .help(Text("Chỉ nghe để gợi ý câu Kinh Thánh khi phiên dịch tắt"))
                if controller.listensOnly {
                    Text(
                        verbatim:
                            "Phiên dịch tắt. Hệ thống vẫn nghe và gửi tiếng đi để nhận ra câu Kinh Thánh, không dịch, không có phụ đề."
                    )
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Đèn gửi tiếng (TP.4m mục 5, Phuoc duyệt 2026-12-02): chấm xanh lá thở kèm chữ "Đang gửi" (đổi từ cam 2026-12-31: Phuoc "indicator ... đang online thì để màu xanh lá") chỉ khi tiếng thật sự rời
/// máy; mọi lúc khác là vòng rỗng "Không gửi". Bản gọn chỉ có chấm, chú giải khi rê chuột.
struct AudioSendIndicator: View {
    let sending: Bool
    /// Phiên dịch (hay chỉ nghe) đang bật; tắt hẳn thì chú giải nói rõ Hệ thống không nghe.
    var listening = true
    let compact: Bool

    var body: some View {
        HStack(spacing: 4) {
            Lamp(style: sending ? .breathing(Palette.ok) : .idle)
            if !compact {
                Text(verbatim: sending ? String(localized: "Đang gửi") : String(localized: "Không gửi"))
                    .font(Typography.small)
                    .foregroundStyle(sending ? Palette.accent : Palette.text3)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .help(Text(verbatim: tip))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: tip))
    }

    private var tip: String {
        if sending { return String(localized: "Tiếng đang được gửi lên dịch vụ nhận dạng") }
        return listening
            ? String(localized: "Hệ thống không gửi tiếng đi")
            : String(localized: "Hệ thống không nghe và không gửi tiếng đi khi phiên dịch tắt.")
    }
}

/// Các dòng phụ đề gần nhất trong bảng Phiên dịch (mẫu TP.1m `tr__lines`), dòng cũ mờ hơn. Dòng đã chốt rồi được sửa
/// (TP.4m mục 3): nền nháy một lần, nhãn "Đã sửa" kèm bút, tự mất sau 10 giây.
struct RecentCaptionLines: View {
    let lines: [CaptionRevisionTracker.Entry]

    var body: some View {
        // Chỉ vẽ lại đúng lúc một nhãn "Đã sửa" hết hạn, không chạy đồng hồ mỗi giây.
        TimelineView(.explicit(lines.compactMap(\.labelExpiry))) { context in
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                    RecentCaptionRow(
                        line: line, isLatest: index == lines.count - 1,
                        showsRevised: line.showsRevisedLabel(at: context.date))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Câu dịch gần nhất"))
    }
}

private struct RecentCaptionRow: View {
    let line: CaptionRevisionTracker.Entry
    let isLatest: Bool
    let showsRevised: Bool
    @State private var flashing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: line.language.rawValue.uppercased())
                .font(Typography.numberSmall)
                .foregroundStyle(Palette.text3)
                .frame(width: 20, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: line.text)
                    .font(Typography.caption)
                    .foregroundStyle(isLatest ? Palette.text : Palette.text2)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if case .scripture(_, let reference) = line.origin, !reference.isEmpty {
                    Label {
                        Text(verbatim: reference)
                    } icon: {
                        Image(systemName: "book")
                    }
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
                    .help(Text("Lấy nguyên văn từ bản dịch Kinh Thánh"))
                }
            }
            Spacer(minLength: 4)
            if showsRevised {
                Label {
                    Text("Đã sửa")
                } icon: {
                    Image(systemName: "pencil")
                }
                .font(Typography.small)
                .foregroundStyle(Palette.accent)
                .fixedSize()
                .help(Text("Dòng này đã lên màn rồi được sửa lại cho đúng"))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 4).fill(flashing ? Palette.accentSoft : Color.clear)
        )
        .onChange(of: line.flashCount) { _, _ in flash() }
    }

    /// Nháy nền một lần: sáng nhanh rồi mờ dần (tắt chuyển động thì chỉ đổi nền rồi trả lại).
    private func flash() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) { flashing = true }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(reduceMotion ? nil : .easeIn(duration: 0.6)) { flashing = false }
        }
    }
}

/// Nhãn nút đích phụ đề ở ô Phiên dịch thu gọn: đèn và tên; ô hẹp không đủ chỗ thì đèn và biểu tượng (tên ở chú giải và
/// nhãn trợ năng), không bao giờ cắt chữ thành "…" (góp ý 30/12, ảnh 1920 của PR 650).
struct DestinationLabel: View {
    let title: String
    let systemImage: String
    let lamp: Lamp.Style
    var trailing: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                Lamp(style: lamp)
                Text(verbatim: title).lineLimit(1).fixedSize()
                if let trailing {
                    Text(verbatim: trailing).font(Typography.numberSmall).foregroundStyle(Palette.text3).fixedSize()
                }
            }
            HStack(spacing: 4) {
                Lamp(style: lamp)
                Image(systemName: systemImage).font(.system(size: 11))
            }
            Lamp(style: lamp)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: title))
    }
}

// Xem trạng thái "Đang gửi" và "Đã sửa" khi chưa có dịch vụ thật: mở tệp này trong Xcode, khung Canvas (⌥⌘↩).
// giữ tiếng Việt: chỉ là khung Xem trước của Xcode, không lên giao diện
#Preview("Đèn gửi tiếng") {
    VStack(alignment: .leading, spacing: 10) {
        AudioSendIndicator(sending: true, compact: false)
        AudioSendIndicator(sending: false, compact: false)
        AudioSendIndicator(sending: false, listening: false, compact: false)
        AudioSendIndicator(sending: true, compact: true)
    }
    .padding(16)
    .background(Palette.bgPanel)
}

// giữ tiếng Việt: chỉ là khung Xem trước của Xcode, không lên giao diện
#Preview("Dòng gần nhất, Đã sửa") {
    RecentCaptionLines(lines: [
        .init(language: .english, text: "For God so loved the world"),
        .init(
            language: .vietnamese,
            // giữ tiếng Việt: chỉ là khung Xem trước của Xcode, không lên giao diện
            text: "Vì Đức Chúa Trời yêu thương thế gian",
            // giữ tiếng Việt: chỉ là khung Xem trước của Xcode, không lên giao diện
            origin: .scripture(translation: "vi1925", reference: "Giăng 3:16")),
        .init(language: .english, text: "that He gave His only Son", revisedAt: Date(), flashCount: 1),
    ])
    .frame(width: 328)
    .padding(16)
    .background(Palette.bgPanel)
}
