import AppKit
import CoreModel
import SwiftUI

/// Hộp thiết lập Nguồn Zoom (TZ.3), theo mẫu `design/zoom-source.html`: xin quyền, quyền bị từ chối, Zoom chưa mở,
/// chọn cửa sổ, khung cắt.
struct ZoomSourceSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let zoom = environment.zoomSource
        VStack(alignment: .leading, spacing: 14) {
            if zoom.isCropping, zoom.isReady {
                ZoomCropEditor(image: zoom.previewImage, initial: zoom.crop) { crop in
                    environment.applyZoomCrop(crop)
                    zoom.isCropping = false
                    zoom.isPresentingSetup = false
                    Task { await environment.toggleZoomSourceOnIfNeeded() }
                } back: {
                    zoom.isCropping = false
                    Task { await zoom.refreshWindows(autoSelect: false) }
                }
            } else {
                content(zoom)
            }
        }
        .padding(20)
        .frame(width: 640)
        .background(Palette.bgOverlay)
        .task {
            if case .choosing = zoom.phase { return }
            if zoom.phase == .zoomNotRunning { await zoom.refreshWindows(autoSelect: false) }
            await zoom.refreshPermission(userInitiated: true)
        }
        // Bật quyền trong Cài đặt hệ thống rồi quay lại app: tự sang bước chọn cửa sổ, không đứng ở bước "chưa có
        // quyền" (Phuoc 30/12).
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await zoom.refreshPermission(userInitiated: true) }
        }
    }

    @ViewBuilder private func content(_ zoom: ZoomSourceController) -> some View {
        switch zoom.phase {
        case .needsPermission:
            header("Allow the app to take the Zoom window picture")
            permissionText(
                "The app needs **Screen & System Audio Recording** permission to take the Zoom window picture. The app does not record your screen.",
                note: "Click Continue and macOS asks once. Choose Allow, then reopen the app if macOS asks.")
            actions {
                Button("Later") { close() }.buttonStyle(ControlButtonStyle())
                Button("Continue") { Task { await zoom.requestPermission() } }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        case .denied:
            header("No permission to take the Zoom picture yet")
            permissionText(
                "macOS is blocking **Screen & System Audio Recording** for the app, so the Zoom picture is not available.",
                note: "Open System Settings, turn the app on in the list, then reopen the app.")
            actions {
                Button("Close") { close() }.buttonStyle(ControlButtonStyle())
                Button("Open System Settings") { zoom.openSystemSettings() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        case .zoomNotRunning:
            header("No Zoom window found")
            EmptyStateView(
                systemImage: "video.slash",
                title: "Zoom is not open or not in a meeting",
                message: "Open Zoom and join the meeting; the app finds the window in a few seconds."
            ) { EmptyView() }
            actions {
                Button("Close") { close() }.buttonStyle(ControlButtonStyle())
                Button("Search again") { Task { await zoom.refreshWindows(autoSelect: false) } }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        case .choosing(let candidates):
            header("Choose a Zoom window")
            Text(
                verbatim: String(
                    format: String(
                        localized:
                            "%lld Zoom windows are open. Choose the one showing the speaker; next time the app picks it again."
                    ),
                    candidates.count)
            )
            .font(Typography.caption)
            .foregroundStyle(Palette.text2)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                ForEach(candidates) { candidate in
                    Button {
                        Task { await zoom.choose(candidate) }
                    } label: {
                        WindowCard(candidate: candidate)
                    }
                    .buttonStyle(.plain)
                }
            }
            actions {
                Button("Cancel") { close() }.buttonStyle(ControlButtonStyle())
            }
        case .ready, .lost:
            header("Zoom source is ready")
            actions {
                Button("Adjust crop") { zoom.isCropping = true }.buttonStyle(ControlButtonStyle())
                Button("Close") { close() }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func header(_ title: LocalizedStringKey) -> some View {
        Text(title).font(Typography.blockTitle).foregroundStyle(Palette.text)
    }

    private func permissionText(_ body: LocalizedStringKey, note: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "display")
                .font(.system(size: 16))
                .foregroundStyle(Palette.text2)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(body).font(Typography.body).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(note).font(Typography.caption).foregroundStyle(Palette.text3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func actions<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Spacer()
            content()
        }
    }

    private func close() {
        environment.zoomSource.isPresentingSetup = false
        dismiss()
    }
}

/// Thẻ một cửa sổ Zoom: ảnh thu nhỏ, tiêu đề, cỡ.
private struct WindowCard: View {
    let candidate: ZoomWindowCandidate
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack {
                Rectangle().fill(Color.black)
                if let thumbnail = candidate.thumbnail {
                    Image(decorative: thumbnail, scale: 1).resizable().aspectRatio(contentMode: .fit)
                }
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.radius))
            Text(verbatim: candidate.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text)
                .lineLimit(1).truncationMode(.tail).help(Text(verbatim: candidate.title))
            Text(verbatim: "\(Int(candidate.size.width)) × \(Int(candidate.size.height))")
                .font(Typography.small).foregroundStyle(Palette.text3)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgRaised))
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.radiusLarge)
                .strokeBorder(isHovered ? Palette.text3 : Palette.lineStrong, lineWidth: 1)
        )
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
    }
}

/// Khung cắt: ảnh nguồn, bốn cạnh kéo được, nút đặt sẵn bỏ thanh của Zoom, khoá tỉ lệ 16:9.
struct ZoomCropEditor: View {
    let image: CGImage?
    let initial: UnitRect
    let save: (UnitRect) -> Void
    let back: () -> Void
    @State private var crop: UnitRect = .full
    @State private var lockRatio = true
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Zoom source crop").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Text("Kéo bốn cạnh để cắt")
                .font(Typography.caption).foregroundStyle(Palette.text2)
            CropCanvas(image: image, crop: $crop, lockRatio: lockRatio, label: label)
            HStack(spacing: 8) {
                Button("Remove Zoom's top and bottom bars") { crop = ZoomSourceSettings.zoomBarsCrop }
                    .buttonStyle(ControlButtonStyle(small: true))
                Button("Whole window") { crop = .full }
                    .buttonStyle(ControlButtonStyle(small: true))
                Spacer()
                Toggle(isOn: $lockRatio) {
                    Label("16:9 ratio", systemImage: lockRatio ? "lock" : "lock.open")
                }
                .toggleStyle(.button)
                .help(Text("Unlock to crop at any ratio"))
            }
            HStack(spacing: 8) {
                Spacer()
                Button("Back", action: back).buttonStyle(ControlButtonStyle())
                Button("Save crop") { save(crop) }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .onAppear { crop = initial }
    }

    private var label: String {
        String(
            format: String(localized: "Top %lld%% · Bottom %lld%%"), Int((crop.y * 100).rounded()),
            Int(((1 - crop.y - crop.height) * 100).rounded()))
    }

    /// Thu vùng cắt về đúng 16:9 (theo điểm ảnh của ảnh nguồn), giữ tâm, không vượt khung.
    nonisolated static func lockTo16by9(_ crop: UnitRect, imageSize: CGSize) -> UnitRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return crop }
        let width = crop.width * imageSize.width
        let height = crop.height * imageSize.height
        let target = 16.0 / 9.0
        var newWidth = width
        var newHeight = height
        if width / height > target {
            newWidth = height * target
        } else {
            newHeight = width / target
        }
        let centerX = (crop.x + crop.width / 2) * imageSize.width
        let centerY = (crop.y + crop.height / 2) * imageSize.height
        let x = min(max(0, centerX - newWidth / 2), imageSize.width - newWidth)
        let y = min(max(0, centerY - newHeight / 2), imageSize.height - newHeight)
        return UnitRect(
            x: x / imageSize.width, y: y / imageSize.height, width: newWidth / imageSize.width,
            height: newHeight / imageSize.height)
    }
}

/// Ảnh nguồn với vùng cắt kéo bốn cạnh (dùng chung cho Nguồn Zoom và Nguồn bắt hình). Toạ độ chuẩn hoá 0...1.
struct CropCanvas: View {
    let image: CGImage?
    @Binding var crop: UnitRect
    /// Khoá 16:9 khi thả cạnh.
    var lockRatio = false
    var label: String?
    @State private var dragStart: UnitRect?

    private enum Edge {
        case top, bottom, left, right
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let rect = CGRect(
                x: crop.x * size.width, y: crop.y * size.height, width: crop.width * size.width,
                height: crop.height * size.height)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black)
                if let image {
                    Image(decorative: image, scale: 1).resizable().frame(width: size.width, height: size.height)
                }
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: size))
                    path.addRect(rect)
                }
                .fill(Color.black.opacity(0.62), style: FillStyle(eoFill: true))
                Rectangle().strokeBorder(Palette.accent, lineWidth: 2)
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
                handle(.top, at: CGPoint(x: rect.midX, y: rect.minY), size: size)
                handle(.bottom, at: CGPoint(x: rect.midX, y: rect.maxY), size: size)
                handle(.left, at: CGPoint(x: rect.minX, y: rect.midY), size: size)
                handle(.right, at: CGPoint(x: rect.maxX, y: rect.midY), size: size)
                if let label {
                    Text(verbatim: label)
                        .font(Typography.numberSmall).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.6)))
                        .offset(x: rect.minX + 8, y: rect.minY + 8)
                }
            }
        }
        .aspectRatio(aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.radiusLarge))
        .background(RoundedRectangle(cornerRadius: Metrics.radiusLarge).fill(Palette.bgRaised))
    }

    /// Theo tỉ lệ ảnh nguồn (16:10 khi chưa có ảnh), để vùng cắt khớp đúng điểm ảnh.
    private var aspect: CGFloat {
        guard let image, image.width > 0, image.height > 0 else { return 16 / 10 }
        return CGFloat(image.width) / CGFloat(image.height)
    }

    private func handle(_ edge: Edge, at point: CGPoint, size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Palette.accent)
            .frame(width: 12, height: 12)
            .contentShape(Rectangle().inset(by: -8))
            .offset(x: point.x - 6, y: point.y - 6)
            .gesture(
                DragGesture()
                    .onChanged { value in
                        let start = dragStart ?? crop
                        if dragStart == nil { dragStart = crop }
                        crop = Self.drag(
                            start, edge: edge, dx: value.translation.width / size.width,
                            dy: value.translation.height / size.height)
                    }
                    .onEnded { _ in
                        dragStart = nil
                        if lockRatio, let image {
                            crop = ZoomCropEditor.lockTo16by9(
                                crop, imageSize: CGSize(width: image.width, height: image.height))
                        }
                    }
            )
            .accessibilityHidden(true)
    }

    /// Kéo một cạnh, giữ vùng cắt tối thiểu 10% mỗi chiều và trong 0...1.
    private static func drag(_ start: UnitRect, edge: Edge, dx: Double, dy: Double) -> UnitRect {
        var minX = start.x
        var minY = start.y
        var maxX = start.x + start.width
        var maxY = start.y + start.height
        switch edge {
        case .top: minY = min(max(0, minY + dy), maxY - 0.1)
        case .bottom: maxY = max(min(1, maxY + dy), minY + 0.1)
        case .left: minX = min(max(0, minX + dx), maxX - 0.1)
        case .right: maxX = max(min(1, maxX + dx), minX + 0.1)
        }
        return UnitRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}
