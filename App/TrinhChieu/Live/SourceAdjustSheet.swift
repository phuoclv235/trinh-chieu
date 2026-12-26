import AppKit
import CoreImage
import CoreModel
import RenderEngine
import SwiftUI

/// Hộp Chỉnh hình một Nguồn vào (N3a.3, mẫu `design/input-sources.html` trạng thái `adjust`, `adjust-pick`,
/// `adjust-compare`, `adjust-copy`): ô xem lớn bên trái (Lấy trắng, giữ So với gốc, Xoay 180°), năm thanh trượt bên
/// phải, nhóm Tách nền (TV.7, mẫu `design/chroma-key.html`: Không tách, Tách người, Khoá màu với Lấy màu, ba thanh,
/// Xem mặt nạ, ô xem nền ca rô), ô Trễ tiếng của camera (TV.3b; Đo trễ còn chờ card thu), Chép sang nguồn khác. Kéo là LED và hình gửi Zoom đổi ngay (đẩy vào bộ
/// trộn); lưu cài đặt sau 0,3 giây ngừng kéo.
struct SourceAdjustSheet: View {
    let request: SourceAdjustRequest
    @Environment(AppEnvironment.self) private var environment
    @State private var adjust = SourceAdjust.none
    @State private var isPicking = false
    /// Ống hút đang lấy gì: chỗ trắng (cân màu) hay màu phông (Khoá màu).
    @State private var pickTarget = PickTarget.white
    @State private var matte = MatteMode.none
    @State private var chroma = ChromaKey()
    @State private var isShowingMask = false
    @State private var showsAdjust = true
    @State private var isComparing = false
    @State private var isCopying = false
    @State private var hover: CGPoint?
    @State private var hoverColor: RGBA?
    @State private var saveTask: Task<Void, Never>?
    @State private var loaded = false
    @State private var audioDelay: Double = 0
    @State private var shown: CGImage?
    @State private var redrawGeneration = 0
    @State private var context = SourceAdjustImaging.makeContext()

    private var sources: CaptureSourcesController { environment.captureSources }
    private var source: InputSource? { sources.list[request.sourceID] }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "Thiết lập nguồn: \(source?.name ?? "")")
                    .font(Typography.blockTitle).foregroundStyle(Palette.text)
                Text(verbatim: subtitle).font(Typography.caption).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    viewer
                    tools
                    Text(verbatim: viewerHint)
                        .font(.system(size: 11)).foregroundStyle(Palette.text3)
                }
                .frame(minWidth: 480)
                side.frame(width: 300)
            }
            HStack(spacing: 8) {
                Text("Tự lưu khi ngừng kéo").font(.system(size: 11)).foregroundStyle(Palette.text3)
                Spacer()
                Button("Xong") { finish() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 860)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
        .onExitCommand {
            if isPicking { isPicking = false } else { finish() }
        }
        .task {
            // Khung thô 5 lần mỗi giây, chỉ khi hộp đang mở.
            while !Task.isCancelled {
                sources.refreshAdjustFrame(hub: environment.zoomSource.hub)
                redraw()
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .onChange(of: adjust) { _, _ in
            pushPreview()
            redraw()
            scheduleSave()
        }
        .onChange(of: isComparing) { _, _ in
            pushPreview()
            redraw()
        }
        .onChange(of: matte) { _, _ in
            if matte != .chroma { isShowingMask = false }
            pushPreview()
            redraw()
            scheduleSave()
        }
        .onChange(of: chroma) { _, _ in
            pushPreview()
            redraw()
            scheduleSave()
        }
        .onChange(of: isShowingMask) { _, _ in redraw() }
        .onDisappear {
            // Đóng bằng cách nào cũng lưu, và bộ trộn trở về đúng phép chỉnh đã lưu (thôi So với gốc).
            saveTask?.cancel()
            if source != nil {
                sources.commitAdjust(adjust, for: request.sourceID)
                sources.commitMatte(matte, chroma: chroma, for: request.sourceID)
            }
            commitAudioDelay()
            if sources.adjusting?.id == request.id { sources.closeAdjust() }
        }
        .sheet(isPresented: $isCopying) {
            SourceAdjustCopySheet(from: request.sourceID, adjust: adjust) { isCopying = false }
        }
    }

    // MARK: - Ô xem

    private var viewer: some View {
        GeometryReader { geometry in
            ZStack {
                if matte == .chroma && !isShowingMask && !isComparing {
                    CheckerBackground()
                } else {
                    Palette.bgStage
                }
                if let shown {
                    Image(decorative: shown, scale: 1).resizable().aspectRatio(contentMode: .fit)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "video").font(.system(size: 22, weight: .light))
                            .foregroundStyle(Palette.text3).accessibilityHidden(true)
                        Text(
                            verbatim:
                                "Nguồn chưa chạy. Đưa nguồn lên Xem trước để thấy hình khi chỉnh; phép chỉnh vẫn được lưu."
                        )
                        .font(Typography.caption).foregroundStyle(Palette.text3).multilineTextAlignment(.center)
                        .frame(maxWidth: 320)
                    }
                }
                if isPicking, let hover {
                    dropper(at: hover)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard isPicking else { return }
                switch phase {
                case .active(let point):
                    hover = point
                    hoverColor = sample(at: point, in: geometry.size)
                    NSCursor.crosshair.set()
                case .ended:
                    hover = nil
                    hoverColor = nil
                    NSCursor.arrow.set()
                }
            }
            .onTapGesture(coordinateSpace: .local) { point in
                guard isPicking else { return }
                if let color = sample(at: point, in: geometry.size) {
                    switch pickTarget {
                    case .white: adjust = SourceAdjust.whiteBalance(sample: color, keeping: adjust)
                    case .key: chroma.color = color
                    }
                }
                isPicking = false
                hover = nil
                NSCursor.arrow.set()
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong, lineWidth: 1)
        )
        .overlay(alignment: .topLeading) { tag.padding(8) }
        .accessibilityLabel(Text("Hình của nguồn"))
    }

    private var tag: some View {
        HStack(spacing: 5) {
            if isComparing {
                Image(systemName: "eye").accessibilityHidden(true)
                Text("Gốc, chưa chỉnh")
            } else if isPicking {
                Image(systemName: "eyedropper").accessibilityHidden(true)
                Text(pickTarget == .key ? "Bấm vào phông · Esc để thôi" : "Bấm vào chỗ đáng lẽ màu trắng")
            } else if isShowingMask {
                Image(systemName: "circle.lefthalf.filled").accessibilityHidden(true)
                Text("Mặt nạ · trắng là giữ")
            } else if matte == .chroma {
                Lamp(style: .steady(Palette.ok))
                Text("Đang khoá màu · LED đổi theo")
            } else {
                Lamp(style: .steady(Palette.ok))
                Text("Đang chỉnh · LED đổi theo")
            }
        }
        .font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
        .padding(.horizontal, 7).padding(.vertical, 2)
        .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.66)))
    }

    /// Vòng ống hút: màu dưới con trỏ và ba số R, G, B (khung thô, chưa chỉnh).
    private func dropper(at point: CGPoint) -> some View {
        let color = hoverColor ?? RGBA(red: 0, green: 0, blue: 0)
        return HStack(spacing: 8) {
            Circle()
                .fill(
                    Color(
                        red: Double(color.red) / 255, green: Double(color.green) / 255,
                        blue: Double(color.blue) / 255)
                )
                .frame(width: 46, height: 46)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
            Text(verbatim: "R \(color.red) · G \(color.green) · B \(color.blue)")
                .font(.system(size: 11).monospacedDigit()).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.72)))
        }
        .fixedSize()
        .position(x: point.x + 60, y: point.y)
        .allowsHitTesting(false)
    }

    private var tools: some View {
        HStack(spacing: 6) {
            Button {
                togglePicking(.white)
            } label: {
                Label("Lấy trắng", systemImage: "eyedropper")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isPicking && pickTarget == .white ? Palette.accentLine : .clear, lineWidth: 1)
            )
            .disabled(sources.adjustFrame == nil)
            if matte == .chroma {
                Button {
                    isShowingMask.toggle()
                } label: {
                    Label("Xem mặt nạ", systemImage: "circle.lefthalf.filled")
                }
                .buttonStyle(ControlButtonStyle(kind: isShowingMask ? .primary : .standard, small: true))
                .help(Text("Trắng là phần giữ lại, đen là phần bỏ"))
            }
            compareButton
            Spacer()
            Text(verbatim: "Xoay 180°").font(Typography.control).foregroundStyle(Palette.text2)
            Toggle(isOn: $adjust.rotate180) { EmptyView() }
                .toggleStyle(.switch).labelsHidden()
                .accessibilityLabel(Text("Xoay 180 độ"))
        }
    }

    /// Nút giữ: nhấn giữ là bộ trộn vẽ hình gốc (LED cũng thấy), thả ra về hình đã chỉnh.
    private var compareButton: some View {
        Label("Giữ: So với gốc", systemImage: "eye")
            .font(Typography.control).lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: Metrics.controlHeightSmall)
            .foregroundStyle(isComparing ? Palette.text : Palette.text2)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .fill(isComparing ? Palette.accentSoft : Palette.bgRaised)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius)
                    .strokeBorder(isComparing ? Palette.accentLine : Palette.lineStrong, lineWidth: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !isComparing { isComparing = true } }
                    .onEnded { _ in isComparing = false }
            )
            .help(Text("Giữ để xem hình gốc, thả ra về hình đã chỉnh"))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text("So với gốc trong 2 giây")) {
                isComparing = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    isComparing = false
                }
            }
    }

    // MARK: - Cột phải

    private var side: some View {
        ScrollView(.vertical) {
            sideContent
        }
        .scrollIndicators(.automatic)
        .frame(maxHeight: 560)
    }

    private var sideContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Button {
                        showsAdjust.toggle()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: showsAdjust ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold)).accessibilityHidden(true)
                            Text("Chỉnh hình").font(Typography.caption.weight(.semibold))
                        }
                        .foregroundStyle(Palette.text2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(
                        Text(showsAdjust ? String(localized: "đang mở") : String(localized: "đang gập")))
                    Spacer()
                    if showsAdjust {
                        Button("Về mặc định") { adjust = .none }
                            .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                            .disabled(adjust.isNone)
                    } else if !adjust.isNone {
                        Text("đã chỉnh").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    }
                }
                if showsAdjust { adjustRows }
            }
            Divider().overlay(Palette.line)
            matteSection
            Divider().overlay(Palette.line)
            audioSection
            Button {
                isCopying = true
            } label: {
                Label("Chép sang nguồn khác…", systemImage: "square.on.square")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .disabled(!adjust.changesColor || copyTargets.isEmpty)
        }
    }

    @ViewBuilder private var adjustRows: some View {
        Group {
            row(String(localized: "Sáng"), $adjust.brightness, SourceAdjust.brightnessRange, signed: true)
            row(String(localized: "Tương phản"), $adjust.contrast, SourceAdjust.contrastRange, signed: false)
            row(String(localized: "Bão hoà"), $adjust.saturation, SourceAdjust.saturationRange, signed: false)
            row(
                String(localized: "Nhiệt màu"), $adjust.temperature, SourceAdjust.temperatureRange, signed: true,
                track: [
                    Color(red: 0.36, green: 0.55, blue: 0.84), Color(white: 0.85),
                    Color(red: 0.88, green: 0.63, blue: 0.31),
                ])
            row(
                String(localized: "Xanh – hồng"), $adjust.tint, SourceAdjust.tintRange, signed: true,
                track: [
                    Color(red: 0.37, green: 0.75, blue: 0.48), Color(white: 0.85),
                    Color(red: 0.82, green: 0.44, blue: 0.72),
                ])
        }
    }

    // MARK: - Tách nền (TV.7)

    private var matteSection: some View {
        let isCamera = source?.kind.isCamera == true
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Tách nền").font(Typography.caption.weight(.semibold)).foregroundStyle(Palette.text2)
                Spacer()
                if matte == .chroma {
                    Button("Về mặc định") { chroma = ChromaKey() }
                        .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                        .disabled(chroma == ChromaKey())
                }
            }
            SegmentedChoice(
                options: [
                    .init(value: MatteMode.none, title: String(localized: "Không tách")),
                    .init(value: MatteMode.person, title: String(localized: "Tách người")),
                    .init(value: MatteMode.chroma, title: String(localized: "Khoá màu")),
                ],
                selection: $matte, accessibilityTitle: Text("Tách nền"), small: true,
                disabled: isCamera ? [] : [.person],
                disabledHelp: String(localized: "Tách người chỉ dùng cho camera."))
            if !isCamera {
                Text("Tách người chỉ dùng cho camera.").font(.system(size: 11)).foregroundStyle(Palette.text3)
            }
            if matte == .chroma {
                Text("Màu phông").font(Typography.control).foregroundStyle(Palette.text2).padding(.top, 4)
                HStack(spacing: 6) {
                    keyChip(String(localized: "Xanh lá"), color: ChromaKey.green)
                    keyChip(String(localized: "Xanh dương"), color: ChromaKey.blue)
                    Button {
                        togglePicking(.key)
                    } label: {
                        HStack(spacing: 6) {
                            if !isPresetColor {
                                swatch(chroma.color)
                            }
                            Label("Lấy màu", systemImage: "eyedropper")
                        }
                    }
                    .buttonStyle(ControlButtonStyle(kind: isPresetColor ? .standard : .primary, small: true))
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.radius)
                            .strokeBorder(isPicking && pickTarget == .key ? Palette.accentLine : .clear, lineWidth: 1)
                    )
                    .disabled(sources.adjustFrame == nil)
                    .help(Text("Bấm vào phông trong ô xem để lấy đúng màu phông của phòng"))
                }
                chromaRow(String(localized: "Độ rộng màu"), $chroma.similarity, ChromaKey.similarityRange)
                chromaRow(String(localized: "Viền mềm"), $chroma.smoothness, ChromaKey.smoothnessRange)
                chromaRow(String(localized: "Khử ám màu"), $chroma.spill, ChromaKey.spillRange)
                Text("Còn sót mảng xanh thì tăng Độ rộng màu. Tóc, vai bị ăn mất thì giảm lại và tăng Viền mềm.")
                    .font(.system(size: 11)).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            } else if matte == .person {
                Text("Tách người tự nhận ra người, hợp khi không dựng phông. Mức tách chỉnh ở Thiết lập camera.")
                    .font(.system(size: 11)).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var isPresetColor: Bool {
        chroma.color == ChromaKey.green || chroma.color == ChromaKey.blue
    }

    private func keyChip(_ title: String, color: RGBA) -> some View {
        let selected = chroma.color == color
        return Button {
            chroma.color = color
        } label: {
            HStack(spacing: 6) {
                swatch(color)
                Text(verbatim: title)
            }
        }
        .buttonStyle(ControlButtonStyle(kind: selected ? .primary : .standard, small: true))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func swatch(_ color: RGBA) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Color(red: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255))
            .frame(width: 12, height: 12)
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.white.opacity(0.25), lineWidth: 1))
            .accessibilityHidden(true)
    }

    private func chromaRow(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: title).font(Typography.control).foregroundStyle(Palette.text2)
                .frame(width: 86, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small)
                .accessibilityLabel(Text(verbatim: title))
                .accessibilityValue(Text(verbatim: SourceAdjustImaging.label(value.wrappedValue, signed: false)))
            Text(verbatim: SourceAdjustImaging.label(value.wrappedValue, signed: false))
                .font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.text3)
                .frame(width: 40, alignment: .trailing)
        }
    }

    private func togglePicking(_ target: PickTarget) {
        if isPicking && pickTarget == target {
            isPicking = false
            NSCursor.arrow.set()
        } else {
            pickTarget = target
            isPicking = true
        }
    }

    private var viewerHint: String {
        if isPicking {
            return pickTarget == .key
                ? String(localized: "Bấm vào phông xanh trong hình. Esc để thôi.")
                : String(localized: "Bấm vào tờ giấy, áo sơ mi trắng hay bức tường trắng. Esc để thôi.")
        }
        if isShowingMask {
            return String(
                localized:
                    "Xem mặt nạ: trắng là phần giữ lại, đen là phần bỏ. Chỉnh tới khi người trắng đều, phông đen đều.")
        }
        return String(localized: "Lấy trắng: bấm vào một chỗ màu trắng trong hình để Hệ thống tự cân màu.")
    }

    private func row(
        _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, signed: Bool,
        track: [Color]? = nil
    ) -> some View {
        let neutral = signed ? 0.0 : 1.0
        return HStack(spacing: 8) {
            Text(verbatim: title).font(Typography.control)
                .foregroundStyle(value.wrappedValue == neutral ? Palette.text3 : Palette.text2)
                .frame(width: 78, alignment: .leading)
            VStack(spacing: 2) {
                Slider(value: value, in: range).controlSize(.small)
                    .accessibilityLabel(Text(verbatim: title))
                    .accessibilityValue(Text(verbatim: SourceAdjustImaging.label(value.wrappedValue, signed: signed)))
                if let track {
                    Capsule().fill(LinearGradient(colors: track, startPoint: .leading, endPoint: .trailing))
                        .frame(height: 3).padding(.horizontal, 2).accessibilityHidden(true)
                }
            }
            Text(verbatim: SourceAdjustImaging.label(value.wrappedValue, signed: signed))
                .font(.system(size: 11).monospacedDigit()).foregroundStyle(Palette.text3)
                .frame(width: 40, alignment: .trailing)
        }
        .contextMenu {
            Button(UIText.s("Về %@", "\(SourceAdjustImaging.label(neutral, signed: signed))")) {
                value.wrappedValue = neutral
            }
        }
    }

    /// TV.3b: Trễ tiếng của camera (lùi tiếng gửi Zoom khi camera đang chạy). Đo trễ vẫn chờ card thu. Nguồn cửa sổ
    /// không có tiếng đi kèm: ô vẽ mờ như mẫu.
    private var audioSection: some View {
        let isCamera = source?.kind.isCamera == true
        let range = InputSource.audioDelayRange
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Âm thanh đi kèm hình").font(Typography.caption.weight(.semibold))
                Spacer()
                Button("Đo trễ…") {}.buttonStyle(ControlButtonStyle(small: true)).disabled(true)
                    .help(Text("Cần card thu HDMI và camera chĩa vào màn LED. Chưa dùng được."))
            }
            HStack(spacing: 8) {
                Text("Trễ tiếng").font(Typography.control).frame(width: 78, alignment: .leading)
                Slider(
                    value: $audioDelay, in: Double(range.lowerBound)...Double(range.upperBound), step: 10
                ) { editing in
                    if !editing { commitAudioDelay() }
                }
                .controlSize(.small).disabled(!isCamera)
                .accessibilityLabel(Text("Trễ tiếng"))
                .accessibilityValue(Text(verbatim: UIText.s("%@ mili giây", "\(Int(audioDelay))")))
                Text(verbatim: "\(Int(audioDelay)) ms").font(.system(size: 11).monospacedDigit())
                    .frame(width: 44, alignment: .trailing)
            }
            .contextMenu {
                Button("Về 0 ms") {
                    audioDelay = 0
                    commitAudioDelay()
                }
            }
            Text(
                verbatim: isCamera
                    ? String(
                        localized:
                            "Tiếng gửi Zoom lùi lại chừng này khi camera đang chạy, để khớp miệng người nói. Nghe tiếng sớm hơn môi thì tăng; card thu thường cần 40 đến 120 ms. Bản ghi có ô Bù trễ tiếng riêng ở Cài đặt › Ghi hình."
                    )
                    : String(localized: "Chỉ camera mới có Trễ tiếng.")
            )
            .font(.system(size: 11)).foregroundStyle(isCamera ? Palette.text3 : Palette.textDisabled)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(isCamera ? Palette.text2 : Palette.textDisabled)
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line, lineWidth: 1))
    }

    private func commitAudioDelay() {
        guard source?.kind.isCamera == true else { return }
        sources.commitAudioDelay(Int(audioDelay.rounded()), for: request.sourceID)
    }

    // MARK: - Dữ liệu

    private var subtitle: String {
        var parts: [String] = []
        if let source, source.kind.isCamera {
            if let format = sources.cameraFormats[source.id] {
                parts.append("\(format.width) × \(format.height) · \(format.frameRate) k/g")
            }
        } else {
            parts.append("Nguồn bắt hình")
        }
        let lead = parts.isEmpty ? "" : parts.joined(separator: " · ") + ". "
        return lead + String(localized: "Chỉnh hình áp cho mọi chỗ dùng nguồn này: LED, hình gửi Zoom, bản ghi.")
    }

    private var copyTargets: [InputSource] {
        sources.list.sources.filter { $0.id != request.sourceID && $0.kind.isCamera }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        adjust = source?.adjust ?? .none
        matte = source?.matteMode ?? .none
        var key = source?.chromaKey ?? ChromaKey()
        key.enabled = true
        chroma = key
        showsAdjust = matte != .chroma
        audioDelay = Double(source?.audioDelayMilliseconds ?? 0)
    }

    private func pushPreview() {
        sources.previewAdjust(isComparing ? nil : adjust, for: request.sourceID)
        sources.previewChroma(isComparing || matte != .chroma ? nil : chroma, for: request.sourceID)
    }

    /// P16: khoá màu và chỉnh hình của ảnh xem thử tính ở nền (trước đây trên luồng chính, 5 lần mỗi giây); lần tính cũ
    /// về sau lần mới thì bỏ.
    private func redraw() {
        guard let raw = sources.adjustFrame else {
            shown = nil
            return
        }
        if isComparing {
            shown = raw
            return
        }
        redrawGeneration &+= 1
        let generation = redrawGeneration
        let job = AdjustPreviewJob(
            raw: raw, context: context, adjust: adjust, chroma: matte == .chroma ? chroma : nil, mask: isShowingMask)
        Task {
            let image = await Task.detached(priority: .userInitiated) { job.render() }.value
            guard generation == redrawGeneration else { return }
            shown = image.value
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let value = adjust
        let choice = matte
        let key = chroma
        let id = request.sourceID
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            sources.commitAdjust(value, for: id)
            sources.commitMatte(choice, chroma: key, for: id)
        }
    }

    /// Màu khung thô dưới điểm `point` của ô xem cỡ `size`.
    private func sample(at point: CGPoint, in size: CGSize) -> RGBA? {
        guard let raw = sources.adjustFrame,
            let normalized = SourceAdjustImaging.normalizedPoint(
                at: point, viewSize: size, imageSize: CGSize(width: raw.width, height: raw.height),
                rotated: adjust.rotate180 && !isComparing)
        else { return nil }
        return SourceAdjustImaging.averageColor(of: raw, at: normalized)
    }

    private func finish() {
        saveTask?.cancel()
        if source != nil {
            sources.commitAdjust(adjust, for: request.sourceID)
            sources.commitMatte(matte, chroma: chroma, for: request.sourceID)
        }
        sources.closeAdjust()
    }
}

/// Ống hút của hộp: chỗ trắng để cân màu, hay màu phông để Khoá màu.
private enum PickTarget {
    case white
    case key
}

/// Nền ca rô của ô xem khi Khoá màu (mẫu `.v.check`): thấy rõ chỗ đã trong suốt.
private struct CheckerBackground: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 9
            context.fill(
                Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.106, green: 0.114, blue: 0.137)))
            var path = Path()
            var y: CGFloat = 0
            var row = 0
            while y < size.height {
                var x: CGFloat = row.isMultiple(of: 2) ? 0 : cell
                while x < size.width {
                    path.addRect(CGRect(x: x, y: y, width: cell, height: cell))
                    x += cell * 2
                }
                y += cell
                row += 1
            }
            context.fill(path, with: .color(Color(red: 0.169, green: 0.180, blue: 0.212)))
        }
        .accessibilityHidden(true)
    }
}

/// Hộp "Chép chỉnh hình sang nguồn khác" (mẫu trạng thái `adjust-copy`): chỉ chép phần màu sang camera khác.
private struct SourceAdjustCopySheet: View {
    let from: InputSourceID
    let adjust: SourceAdjust
    let close: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var chosen: Set<InputSourceID> = []

    var body: some View {
        let others = environment.captureSources.list.sources.filter { $0.id != from }
        VStack(alignment: .leading, spacing: 12) {
            Text("Chép chỉnh hình sang nguồn khác").font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Text("Chép Sáng, Tương phản, Bão hoà, Nhiệt màu, Xanh – hồng. Không chép Xoay 180° và vùng cắt.")
                .font(Typography.caption).foregroundStyle(Palette.text2)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(others) { source in
                    let isCamera = source.kind.isCamera
                    Toggle(
                        isOn: Binding(
                            get: { chosen.contains(source.id) },
                            set: { if $0 { chosen.insert(source.id) } else { chosen.remove(source.id) } })
                    ) {
                        HStack(spacing: 6) {
                            Text(verbatim: source.name).font(Typography.control)
                            Text(verbatim: isCamera ? "camera" : String(localized: "cửa sổ · không cần chỉnh màu"))
                                .font(.system(size: 11)).foregroundStyle(Palette.text3)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .disabled(!isCamera)
                }
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Huỷ") { close() }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(UIText.s("Chép sang %@ nguồn", "\(chosen.count)")) {
                    environment.captureSources.copyAdjust(adjust, to: Array(chosen))
                    close()
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Palette.bgOverlay)
        .onAppear {
            chosen = Set(others.filter { $0.kind.isCamera }.map(\.id))
        }
    }
}

/// Đầu vào một lần tính ảnh xem thử của hộp Chỉnh nguồn (P16), chạy ở nền.
private struct AdjustPreviewJob: @unchecked Sendable {
    let raw: CGImage
    let context: CIContext
    let adjust: SourceAdjust
    let chroma: ChromaKey?
    let mask: Bool

    struct Result: @unchecked Sendable {
        let value: CGImage?
    }

    /// Khoá màu trước, chỉnh hình sau: cùng thứ tự với shader `source_chroma_fragment`.
    func render() -> Result {
        var keyed = raw
        if let chroma, let image = SourceAdjustImaging.chromaKeyed(raw, key: chroma, mask: mask) {
            if mask { return Result(value: image) }
            keyed = image
        }
        return Result(value: SourceAdjustImaging.adjusted(keyed, adjust: adjust, context: context) ?? keyed)
    }
}
