import AppKit
import CoreModel
import RenderEngine
import SwiftUI

/// Hộp Thêm camera và Thiết lập camera (TV.1 PR 3, mẫu `design/input-sources.html` trạng thái `cam-setup`): danh sách
/// thiết bị bên trái, hình xem trước sống 5 khung mỗi giây ở giữa (chỉ khi hộp mở), tên, định dạng, lật gương, Luôn sẵn
/// sàng, Camera chính bên phải.
struct CameraSetupSheet: View {
    let request: CameraSetupRequest
    @Environment(AppEnvironment.self) private var environment
    @State private var selected: String?
    @State private var name = ""
    @State private var formats: [CameraFormat] = []
    /// `nil`: Tự chọn.
    @State private var format: CameraFormat?
    @State private var mirrored = false
    @State private var keepWarm = true
    /// TV.5: camera này cho phép bố cục có vùng "Tách nền người" bỏ phông.
    @State private var allowsCutout = false
    @State private var cutoutQuality: CutoutQuality = .balanced
    @State private var isMain = false

    private var isNew: Bool { request.existing == nil }

    var body: some View {
        let sources = environment.captureSources
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: isNew ? "Thêm camera" : "Thiết lập camera")
                    .font(Typography.blockTitle).foregroundStyle(Palette.text)
                Text(verbatim: "Chọn thiết bị bên trái. Hình xem trước chỉ chạy khi hộp này đang mở.")
                    .font(Typography.caption).foregroundStyle(Palette.text2)
            }
            HStack(alignment: .top, spacing: 16) {
                deviceList(sources).frame(width: 210)
                VStack(alignment: .leading, spacing: 8) {
                    preview(sources)
                    formatNote
                }
                .frame(minWidth: 360)
                settings.frame(width: 220)
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Huỷ") { sources.closeCameraSetup() }
                    .buttonStyle(ControlButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "Thêm camera" : "Lưu camera") { save(sources) }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
                    .disabled(selectedCandidate == nil && isNew)
            }
        }
        .padding(20)
        .frame(width: 900)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
        .task(id: previewKey) { await startPreview(sources) }
        .task {
            // Hình xem trước 5 khung mỗi giây, chỉ khi hộp đang mở.
            while !Task.isCancelled {
                sources.refreshCameraPreview(hub: environment.zoomSource.hub)
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .onDisappear {
            if sources.cameraSetup?.id == request.id { sources.closeCameraSetup() }
        }
    }

    // MARK: - Ba cột

    private func deviceList(_ sources: CaptureSourcesController) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if devices.isEmpty {
                Text(verbatim: "Chưa thấy thiết bị. Cắm camera hoặc card thu hình, rồi mở lại hộp này.")
                    .font(Typography.caption).foregroundStyle(Palette.late)
            }
            ForEach(devices, id: \.uniqueID) { device in
                let added = isAdded(device, in: sources)
                Button {
                    choose(device)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "video").font(.system(size: 13)).frame(width: 28, height: 20)
                            .foregroundStyle(selected == device.uniqueID ? Palette.accent : Palette.text3)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: device.name).font(Typography.control).foregroundStyle(Palette.text)
                                .lineLimit(1)
                            Text(verbatim: added ? "Đã thêm" : "Đang cắm").font(.system(size: 11))
                                .foregroundStyle(Palette.text3)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radius)
                            .fill(selected == device.uniqueID ? Palette.bgRaised : .clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Metrics.radius)
                            .strokeBorder(
                                selected == device.uniqueID ? Palette.accentLine : .clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(added && isNew)
                .accessibilityAddTraits(selected == device.uniqueID ? .isSelected : [])
            }
            Text(verbatim: "Camera ảo của Hệ thống không có trong danh sách để tránh hình lặp vòng.")
                .font(.system(size: 11)).foregroundStyle(Palette.text3).padding(.top, 4)
        }
    }

    private func preview(_ sources: CaptureSourcesController) -> some View {
        ZStack {
            Palette.bgStage
            if let image = sources.thumbnails[CameraCaptureSupervisor.previewID] {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    .scaleEffect(x: previewNeedsFlip(sources) ? -1 : 1, y: 1)
            } else {
                Image(systemName: "video").font(.system(size: 22, weight: .light)).foregroundStyle(Palette.text3)
                    .accessibilityHidden(true)
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge).strokeBorder(Palette.lineStrong, lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 5) {
                Lamp(style: sources.cameraPreviewID == nil ? .steady(Palette.late) : .steady(Palette.ok))
                Text(verbatim: sources.cameraPreviewID == nil ? "Đang mở camera" : "Xem trước")
                    .font(.system(size: 11)).foregroundStyle(.white)
            }
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.6)))
            .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            if let shown = format ?? sources.autoCameraFormat(formats) {
                Text(verbatim: "\(shown.width) × \(shown.height) · \(shown.frameRate) k/g")
                    .font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Color.black.opacity(0.6)))
                    .padding(8)
            }
        }
    }

    @ViewBuilder private var formatNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Palette.late).accessibilityHidden(true)
            Text(
                verbatim:
                    "Hệ thống không bao giờ tự chọn định dạng dưới 24 khung để hình khỏi giật (FX30 qua USB khai cả 4K 15 khung). Buổi nhóm nên nối HDMI qua card thu."
            )
            .font(Typography.caption).foregroundStyle(Palette.text2)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "Tên").font(Typography.caption).foregroundStyle(Palette.text2)
                TextField("", text: $name).textFieldStyle(.roundedBorder)
                    .accessibilityLabel(Text(verbatim: "Tên"))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: "Định dạng").font(Typography.caption).foregroundStyle(Palette.text2)
                Picker(selection: $format) {
                    Text(verbatim: autoTitle).tag(CameraFormat?.none)
                    ForEach(formats, id: \.self) { item in
                        Text(verbatim: "\(item.width) × \(item.height) · \(item.frameRate)").tag(
                            CameraFormat?.some(item))
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .accessibilityLabel(Text(verbatim: "Định dạng"))
                Text(verbatim: "Chỉ hiện định dạng từ 24 khung trở lên.").font(.system(size: 11))
                    .foregroundStyle(Palette.text3)
            }
            toggle("Lật gương", $mirrored, hint: nil)
            toggle(
                "Luôn sẵn sàng", $keepWarm,
                hint:
                    "Giữ camera mở cả khi chưa có trong cảnh, để bấm là lên hình ngay. Tắt để camera chỉ chạy khi cần.")
            cutoutControls
            toggle(
                "Camera chính", $isMain,
                hint: "Bố cục có vùng “Camera chính” dùng camera này. Đổi camera chính là mọi bố cục đổi theo.")
            VStack(alignment: .leading, spacing: 3) {
                if let hint = cadenceHint {
                    Text(verbatim: hint).font(.system(size: 11)).foregroundStyle(Palette.late)
                }
                Text(verbatim: "Rút cáp: giữ khung cuối 5 giây, cắm lại tự chạy").font(.system(size: 11))
                    .foregroundStyle(Palette.text3)
                Text(verbatim: "Không thu tiếng của camera").font(.system(size: 11)).foregroundStyle(Palette.text3)
            }
        }
    }

    /// Công tắc Tách nền (nhãn Thử nghiệm) và Mức (mẫu `design/input-sources.html` trạng thái `cam-cutout`).
    private var cutoutControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $allowsCutout) {
                HStack(spacing: 6) {
                    Text(verbatim: "Tách nền").font(Typography.control)
                    Pill(text: "Thử nghiệm", foreground: Palette.text2, background: Palette.bgHover)
                }
            }
            .toggleStyle(.switch)
            .accessibilityLabel(Text(verbatim: "Tách nền"))
            if allowsCutout {
                HStack {
                    Text(verbatim: "Mức").font(Typography.control)
                    Spacer()
                    Picker(selection: $cutoutQuality) {
                        Text(verbatim: "Cân bằng").tag(CutoutQuality.balanced)
                        Text(verbatim: "Nhẹ").tag(CutoutQuality.fast)
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel(Text(verbatim: "Mức tách nền"))
                }
            }
            Text(
                verbatim: allowsCutout
                    ? "Cho phép các bố cục có vùng “Tách nền người” bỏ phông sau người. Cân bằng: viền đẹp hơn. Nhẹ: cho máy yếu. Máy bận thì Hệ thống tự hạ mức, rồi tự về nguyên khung để LED không giật."
                    : "Bật để bố cục có vùng “Tách nền người” bỏ được phông sau người. Tắt thì mọi bố cục hiện nguyên khung camera này."
            )
            .font(.system(size: 11)).foregroundStyle(Palette.text3)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func toggle(_ title: String, _ value: Binding<Bool>, hint: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: value) {
                Text(verbatim: title).font(Typography.control)
            }
            .toggleStyle(.switch)
            if let hint {
                Text(verbatim: hint).font(.system(size: 11)).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Dữ liệu

    /// Thiết bị đang cắm; camera đang thiết lập mà chưa cắm thì vẫn hiện để giữ được lựa chọn.
    private var devices: [CameraCandidate] {
        var list = request.candidates
        if let existing = request.existing, case .camera(let identity) = existing.kind,
            !list.contains(where: { $0.uniqueID == identity.uniqueID })
        {
            let matched = CameraMatcher.bestMatch(for: identity, among: list, taken: [])
            if matched == nil {
                list.insert(
                    CameraCandidate(uniqueID: identity.uniqueID, modelID: identity.modelID, name: identity.name), at: 0)
            }
        }
        return list
    }

    private var selectedCandidate: CameraCandidate? {
        devices.first { $0.uniqueID == selected }
    }

    /// Xem trước mở lại khi đổi thiết bị, định dạng hay lật gương.
    private var previewKey: String {
        "\(selected ?? "")|\(format.map { "\($0.width)x\($0.height)@\($0.frameRate)" } ?? "auto")|\(mirrored)"
    }

    private var autoTitle: String {
        guard let auto = environment.captureSources.autoCameraFormat(formats) else { return "Tự chọn" }
        return "Tự chọn · \(auto.width) × \(auto.height) · \(auto.frameRate)"
    }

    private var cadenceHint: String? {
        guard let rate = (format ?? environment.captureSources.autoCameraFormat(formats))?.frameRate else {
            return nil
        }
        return CameraCadenceHint.message(cameraRate: rate, outputRate: environment.captureSources.outputFrameRate)
    }

    /// Thiết bị đang chạy cho chính camera này (lật gương đã áp ở phiên đó): lật thêm ở giao diện khi bật tắt chưa lưu.
    private func previewNeedsFlip(_ sources: CaptureSourcesController) -> Bool {
        guard let existing = request.existing, sources.cameraPreviewID == existing.id else { return false }
        return existing.mirrored != mirrored
    }

    private func isAdded(_ device: CameraCandidate, in sources: CaptureSourcesController) -> Bool {
        sources.list.cameras.contains { source in
            if case .camera(let identity) = source.kind { return identity.uniqueID == device.uniqueID }
            return false
        }
    }

    private func load() {
        let sources = environment.captureSources
        if let existing = request.existing, case .camera(let identity) = existing.kind {
            name = existing.name
            format = existing.cameraFormat
            mirrored = existing.mirrored
            keepWarm = existing.keepWarm
            allowsCutout = existing.allowsCutout
            cutoutQuality = existing.cutoutQuality
            isMain = sources.isMainCamera(existing.id)
            selected =
                (CameraMatcher.bestMatch(for: identity, among: request.candidates, taken: []))?.uniqueID
                ?? identity.uniqueID
        } else {
            let first = request.candidates.first { !isAdded($0, in: sources) }
            isMain = sources.list.cameras.isEmpty
            if let first { choose(first) }
        }
    }

    private func choose(_ device: CameraCandidate) {
        guard selected != device.uniqueID else { return }
        selected = device.uniqueID
        format = nil
        if isNew { name = device.name }
    }

    private func startPreview(_ sources: CaptureSourcesController) async {
        guard let uniqueID = selected else { return }
        let available = await sources.cameraFormatChoices(uniqueID: uniqueID)
        guard !Task.isCancelled else { return }
        formats = available
        if let chosen = format, !available.contains(chosen) { format = nil }
        await sources.previewCamera(uniqueID: uniqueID, format: format, mirrored: mirrored)
    }

    private func save(_ sources: CaptureSourcesController) {
        let identity: CameraIdentity
        if let device = selectedCandidate {
            identity = device.identity
        } else if let existing = request.existing, case .camera(let old) = existing.kind {
            identity = old
        } else {
            return
        }
        let source = InputSource(
            id: request.existing?.id ?? InputSource.newCameraID(),
            name: name.isEmpty ? identity.name : name, kind: .camera(identity),
            cameraFormat: format, mirrored: mirrored, keepWarm: keepWarm, allowsCutout: allowsCutout,
            cutoutQuality: cutoutQuality, adjust: request.existing?.adjust)
        sources.saveCamera(source, isMain: isMain)
    }
}
