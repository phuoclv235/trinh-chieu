import AppKit
import CoreModel
import SwiftUI

/// Hàng vị trí nhớ của các camera PTZ dưới lưới Nguồn vào (TV.4, mẫu `design/ptz.html` phương án (a), Phuoc chọn
/// 24/12): mỗi camera một hàng, tối đa 6 ô hình thu nhỏ và tên, còn lại trong "Thêm…"; bấm là camera quay tới. Vị trí
/// vừa gọi có viền cam đất. Camera không trả lời: hàng mờ, dòng chữ vàng, hình vẫn lên bình thường.
struct PTZPresetRows: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let cameras = environment.ptzCameras
        if !cameras.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(cameras) { camera in
                    PTZPresetRow(camera: camera)
                }
            }
            .padding(.top, 12)
        }
    }
}

private struct PTZPresetRow: View {
    let camera: ExternalDevice
    @Environment(AppEnvironment.self) private var environment

    static let shown = 6

    var body: some View {
        let down = environment.ptzIsDown(camera.id)
        let presets = camera.ptzPresets
        let last = environment.ptz.lastPreset[camera.id]
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "video.badge.ellipsis").font(.system(size: 11)).foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
                Text(verbatim: camera.name).font(Typography.control).foregroundStyle(Palette.text).lineLimit(1)
                Text(verbatim: down ? String(localized: "chưa điều khiển được") : Self.subtitle(presets, last))
                    .font(.system(size: 11)).foregroundStyle(down ? Palette.late : Palette.text3).lineLimit(1)
                Spacer()
                Button {
                    environment.ptz.controlling = PTZControlRequest(deviceID: camera.id)
                } label: {
                    Label("Điều khiển camera", systemImage: "arrow.up.and.down.and.arrow.left.and.right")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text("Điều khiển camera: quay tay, lưu vị trí nhớ"))
            }
            if presets.isEmpty {
                Text("Chưa có vị trí nhớ. Mở Điều khiển camera, quay tới góc ưng ý rồi bấm Lưu vào vị trí.")
                    .font(.system(size: 11)).foregroundStyle(Palette.text3)
            } else {
                HStack(spacing: 8) {
                    ForEach(presets.prefix(Self.shown)) { preset in
                        PTZPresetTile(
                            preset: preset, image: environment.ptz.image(preset.thumbnail),
                            selected: preset.number == last
                        ) {
                            environment.ptzSend(.recallPreset(preset.number), to: camera.id)
                        }
                        .frame(width: 104)
                    }
                    if presets.count > Self.shown {
                        Menu {
                            ForEach(presets.dropFirst(Self.shown)) { preset in
                                Button(preset.name) {
                                    environment.ptzSend(.recallPreset(preset.number), to: camera.id)
                                }
                            }
                        } label: {
                            Text(verbatim: UIText.s("Thêm… %@", "\(presets.count - Self.shown)"))
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                    }
                    Spacer(minLength: 0)
                }
            }
            if down {
                HStack(spacing: 8) {
                    Text("Hình vẫn lên bình thường. Kiểm dây mạng của camera; có lại là Hệ thống tự dùng tiếp.")
                        .font(.system(size: 11)).foregroundStyle(Palette.late)
                    Button("Thử lại") {
                        Task { _ = await environment.devices.test(camera, nudge: false) }
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                }
            }
        }
        .opacity(down ? 0.6 : 1)
    }

    static func subtitle(_ presets: [PTZPreset], _ last: Int?) -> String {
        if let last, let name = presets.first(where: { $0.number == last })?.name {
            return UIText.s("góc %@", "\(name)")
        }
        return String(localized: "PTZ sẵn sàng")
    }
}

/// Một ô vị trí nhớ: hình thu nhỏ 16:9 và tên; đang dùng thì viền cam đất.
struct PTZPresetTile: View {
    let preset: PTZPreset
    let image: NSImage?
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                ZStack {
                    Palette.bgStage
                    if let image {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "video").font(.system(size: 14, weight: .light))
                            .foregroundStyle(Palette.text3).accessibilityHidden(true)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(selected ? Palette.accent : Palette.lineStrong, lineWidth: selected ? 2 : 1))
                Text(verbatim: preset.name).font(.system(size: 11))
                    .foregroundStyle(selected ? Palette.accent : Palette.text2).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: preset.name))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Bảng Điều khiển camera (mẫu `design/ptz.html` mục 2): ô xem lớn, bốn mũi tên và Về giữa, Thu và Phóng (giữ để
/// chạy, nhả là dừng), thanh tốc độ, vị trí nhớ, "Lưu vào vị trí…". Đóng bảng, rời cửa sổ hay app vào nền đều gửi
/// lệnh dừng: camera không bao giờ quay mãi. Mũi tên trên bàn phím cũng quay được.
struct PTZControlSheet: View {
    let request: PTZControlRequest
    @Environment(AppEnvironment.self) private var environment
    @State private var speed = 0.5
    @State private var moving = false
    /// P5: lệnh quay, phóng đang giữ (nhắc lại mỗi 2 giây).
    @State private var lastMove: VISCACommand?
    @State private var naming = false
    @State private var newName = ""
    /// G16: vị trí nhớ đang chờ hỏi lại trước khi xoá.
    @State private var removingPreset: PTZPreset?
    @State private var notice: String?
    @State private var frame: CGImage?

    private var camera: ExternalDevice? {
        environment.ptzCameras.first { $0.id == request.deviceID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(verbatim: UIText.s("Điều khiển camera: %@", "\(camera?.name ?? "")"))
                    .font(Typography.blockTitle).foregroundStyle(Palette.text)
                Spacer()
                let down = environment.ptzIsDown(request.deviceID)
                Lamp(style: .steady(down ? Palette.late : Palette.ok))
                Text(verbatim: down ? String(localized: "Chưa điều khiển được") : String(localized: "Sẵn sàng"))
                    .font(Typography.caption)
                    .foregroundStyle(down ? Palette.late : Palette.text2)
            }
            HStack(alignment: .top, spacing: 16) {
                viewer.frame(minWidth: 480)
                pad.frame(width: 210)
            }
            presets
            if isLive {
                Text("Đang lên màn LED: người xem thấy camera quay. Muốn đổi góc kín, chuyển sang nguồn khác trước.")
                    .font(.system(size: 11)).foregroundStyle(Palette.late)
            }
            if let notice {
                Text(verbatim: notice).font(.system(size: 11)).foregroundStyle(Palette.text3)
            }
            HStack {
                Text("Rời cửa sổ hay nhả nút là camera dừng.").font(.system(size: 11)).foregroundStyle(Palette.text3)
                Spacer()
                Button("Xong") { close() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 760)
        .background(Palette.bgOverlay)
        .focusable()
        .focusEffectDisabled()
        // G47: nhận cả lượt lặp phím khi giữ mũi tên (bỏ qua thì hệ thống kêu bíp liên tục).
        .onKeyPress(phases: [.down, .repeat, .up]) { press in
            guard let direction = Self.direction(press.key) else { return .ignored }
            if press.phase == .repeat { return .handled }
            if press.phase == .down {
                if !moving { start(direction) }
            } else {
                stop()
            }
            return .handled
        }
        .onExitCommand { close() }
        .onDisappear { stop(force: true) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            stop(force: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            stop()
        }
        .task {
            // Khung của Nguồn vào gắn với camera, 4 lần mỗi giây khi bảng mở. P28: đọc GPU, thu nhỏ ở nền, rộng 640.
            while !Task.isCancelled {
                if let source = camera?.inputSourceID {
                    frame = await environment.captureSources.snapshotAsync(
                        of: source, hub: environment.zoomSource.hub, width: 640)
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
        .task(id: moving) {
            // P5: còn giữ nút thì nhắc lại lệnh quay mỗi 2 giây, để hẹn tự dừng 5 giây không cắt lúc đang giữ.
            while moving, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard moving, !Task.isCancelled, let lastMove else { break }
                send(lastMove)
            }
        }
        .sheet(isPresented: $naming) { nameSheet }
    }

    private var isLive: Bool {
        guard let source = camera?.inputSourceID else { return false }
        return environment.show?.state.layer(holdingInput: source) != nil
    }

    // MARK: - Ô xem

    private var viewer: some View {
        ZStack {
            Palette.bgStage
            if let frame {
                Image(decorative: frame, scale: 1).resizable().aspectRatio(contentMode: .fit)
            } else {
                Text(
                    verbatim: camera?.inputSourceID == nil
                        ? String(localized: "Chưa gắn Nguồn vào cho camera này (Cài đặt › Thiết bị).")
                        : String(localized: "Nguồn vào của camera chưa chạy. Vẫn quay được, chỉ không thấy hình ở đây.")
                )
                .font(Typography.caption).foregroundStyle(Palette.text3).multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .overlay(alignment: .topLeading) {
            if isLive {
                HStack(spacing: 5) {
                    Lamp(style: .steady(Palette.accent))
                    Text("Đang lên màn LED")
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(.white)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.66)))
                .padding(8)
            }
        }
        .accessibilityLabel(Text("Hình của camera"))
    }

    // MARK: - Phím quay

    enum Direction {
        case left, right, up, down
    }

    private var pad: some View {
        VStack(spacing: 10) {
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    holdButton("chevron.up", Text("Ngẩng lên")) { start(.up) }
                    Color.clear.frame(width: 44, height: 44)
                }
                GridRow {
                    holdButton("chevron.left", Text("Quay trái")) { start(.left) }
                    Button {
                        send(.home)
                    } label: {
                        Image(systemName: "scope").frame(width: 44, height: 44)
                    }
                    .buttonStyle(ControlButtonStyle())
                    .help(Text("Về giữa"))
                    .accessibilityLabel(Text("Về giữa"))
                    holdButton("chevron.right", Text("Quay phải")) { start(.right) }
                }
                GridRow {
                    Color.clear.frame(width: 44, height: 44)
                    holdButton("chevron.down", Text("Cúi xuống")) { start(.down) }
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            HStack(spacing: 6) {
                holdLabel(String(localized: "− Thu"), Text("Thu (giữ để chạy)")) { zoom(-1) }
                holdLabel(String(localized: "＋ Phóng"), Text("Phóng (giữ để chạy)")) { zoom(1) }
            }
            VStack(alignment: .leading, spacing: 2) {
                Slider(value: $speed, in: 0.1...1).controlSize(.small)
                    .accessibilityLabel(Text("Tốc độ quay"))
                HStack {
                    Text("Chậm")
                    Spacer()
                    Text("Nhanh")
                }
                .font(.system(size: 10)).foregroundStyle(Palette.text3)
            }
            Button {
                newName = ""
                naming = true
            } label: {
                Label("Lưu vào vị trí…", systemImage: "plus")
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
    }

    /// Nút giữ để chạy: nhấn là gửi lệnh, nhả (hay kéo ra ngoài) là dừng.
    private func holdButton(_ symbol: String, _ label: Text, onPress: @escaping () -> Void) -> some View {
        Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
            .frame(width: 44, height: 44)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !moving { onPress() } }
                    .onEnded { _ in stop() }
            )
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                onPress()
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    stop()
                }
            }
    }

    private func holdLabel(_ title: String, _ label: Text, onPress: @escaping () -> Void) -> some View {
        Text(verbatim: title).font(Typography.control)
            .padding(.horizontal, 10).frame(height: Metrics.controlHeightSmall)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
            .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !moving { onPress() } }
                    .onEnded { _ in stop() }
            )
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
    }

    private func start(_ direction: Direction) {
        let pan = Int((Double(VISCACommand.maxPanSpeed) * speed).rounded())
        let tilt = Int((Double(VISCACommand.maxTiltSpeed) * speed).rounded())
        moving = true
        switch direction {
        case .left: send(.move(pan: -max(pan, 1), tilt: 0))
        case .right: send(.move(pan: max(pan, 1), tilt: 0))
        case .up: send(.move(pan: 0, tilt: max(tilt, 1)))
        case .down: send(.move(pan: 0, tilt: -max(tilt, 1)))
        }
    }

    private func zoom(_ sign: Int) {
        moving = true
        let value = max(Int((Double(VISCACommand.maxZoomSpeed) * speed).rounded()), 1)
        send(.zoom(speed: sign * value))
    }

    /// Dừng quay và phóng. `force`: gửi cả khi không thấy đang chạy (đóng bảng, app vào nền: cho chắc).
    private func stop(force: Bool = false) {
        guard moving || force else { return }
        moving = false
        send(.stop)
    }

    private func send(_ command: VISCACommand) {
        switch command {
        case .move, .zoom: lastMove = command
        case .stop: lastMove = nil
        default: break
        }
        environment.ptzSend(command, to: request.deviceID)
    }

    static func direction(_ key: KeyEquivalent) -> Direction? {
        switch key {
        case .leftArrow: .left
        case .rightArrow: .right
        case .upArrow: .up
        case .downArrow: .down
        default: nil
        }
    }

    // MARK: - Vị trí nhớ

    private var presets: some View {
        let list = camera?.ptzPresets ?? []
        let last = environment.ptz.lastPreset[request.deviceID]
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(list) { preset in
                    PTZPresetTile(
                        preset: preset, image: environment.ptz.image(preset.thumbnail), selected: preset.number == last
                    ) {
                        send(.recallPreset(preset.number))
                    }
                    .frame(width: 112)
                    .contextMenu {
                        Button(UIText.s("Xoá vị trí “%@”", "\(preset.name)"), role: .destructive) {
                            removingPreset = preset
                        }
                    }
                }
                Button {
                    newName = ""
                    naming = true
                } label: {
                    Label("Lưu mới", systemImage: "plus")
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
        .scrollIndicators(.automatic)
        .confirmingDelete(
            $removingPreset, title: { UIText.s("Xoá vị trí “%@”?", "\($0.name)") },
            message: String(localized: "Vị trí nhớ và ảnh của nó mất khỏi Hệ thống. Không hoàn tác được."),
            perform: { environment.removePTZPreset($0.number, on: request.deviceID) })
    }

    private var nameSheet: some View {
        let list = camera?.ptzPresets ?? []
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        let replaces = list.contains { $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Lưu góc hiện tại thành vị trí nhớ").font(Typography.blockTitle).foregroundStyle(Palette.text)
            TextField("", text: $newName, prompt: Text("Ban hát")).textFieldStyle(.roundedBorder)
            Text(
                replaces
                    ? UIText.s("Đã có vị trí “%@”: lưu sẽ ghi đè góc và hình cũ.", "\(trimmed)")
                    : String(localized: "Hình thu nhỏ chụp ngay lúc lưu.")
            )
            .font(.system(size: 11)).foregroundStyle(replaces ? Palette.late : Palette.text3)
            HStack {
                Spacer()
                Button("Huỷ") { naming = false }.buttonStyle(ControlButtonStyle()).keyboardShortcut(.cancelAction)
                Button(replaces ? String(localized: "Ghi đè vị trí") : String(localized: "Lưu vị trí")) {
                    naming = false
                    // P12: camera đang không trả lời thì không ghi vị trí (camera không nhận lệnh lưu, ảnh sẽ sai góc).
                    if environment.ptzIsDown(request.deviceID) {
                        notice = String(
                            localized:
                                "Camera đang không trả lời nên chưa lưu được vị trí. Kiểm tra dây mạng rồi lưu lại.")
                    } else if let saved = environment.savePTZPreset(name: trimmed, on: request.deviceID) {
                        notice = UIText.s("Đã lưu vị trí “%@” (số %@).", "\(saved.name)", "\(saved.number)")
                    } else {
                        notice = String(localized: "Đã đủ 128 vị trí nhớ. Xoá bớt một vị trí rồi lưu lại.")
                    }
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(trimmed.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 380)
        .background(Palette.bgOverlay)
    }

    private func close() {
        stop(force: true)
        environment.ptz.controlling = nil
    }
}
