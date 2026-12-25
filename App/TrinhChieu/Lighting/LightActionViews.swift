import AppKit
import CoreModel
import LibraryStore
import Lighting
import SwiftUI

/// Phần giao diện của hành động đèn dùng chung cho trang, mục và Thao tác nhanh (TL.8 PR 3, mẫu
/// `design/service-flow.html?state=item-actions-light`, Phuoc duyệt như mẫu 2026-12-17): trình đơn "Đèn" trong "Thêm
/// hành động", ô thời gian mờ của dòng hành động đèn, dòng "Cảnh đèn" của bảng Hành động của mục. Mọi thứ ở đây chỉ hiện
/// khi công tắc "Dùng điều khiển đèn" bật và mảng Đèn đang chạy.

/// Trình đơn con "Đèn" của "Thêm hành động": "Chạy Cảnh đèn" liệt kê mọi cảnh theo thứ tự ô Đèn (dải màu, nhãn
/// "Chồng"), "Nhả Cảnh đèn chồng" chỉ cảnh chồng. Chưa có cảnh: "Chưa có Cảnh đèn" và "Soạn cảnh…".
struct LightAddMenu: View {
    let onAdd: (SlideAction) -> Void
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let scenes = environment.lighting.menuScenes
        if environment.lighting.sceneDirectory.isAvailable {
            Menu {
                if scenes.isEmpty {
                    Text("Chưa có Cảnh đèn")
                } else {
                    Section("Chạy Cảnh đèn") {
                        ForEach(scenes) { scene in
                            Button {
                                onAdd(.runLightScene(scene.id, fade: nil))
                            } label: {
                                LightSceneMenuLabel(scene: scene, showsTag: true)
                            }
                        }
                    }
                    let overlays = scenes.filter { $0.stacking == .overlay }
                    if !overlays.isEmpty {
                        Section("Nhả Cảnh đèn chồng") {
                            ForEach(overlays) { scene in
                                Button {
                                    onAdd(.releaseLightScene(scene.id, fade: nil))
                                } label: {
                                    LightSceneMenuLabel(scene: scene, showsTag: false)
                                }
                            }
                        }
                    }
                }
                Divider()
                Button {
                    openWindow(id: LightSceneEditorWindow.windowID)
                } label: {
                    Text("Soạn cảnh…")
                }
            } label: {
                Label {
                    Text("Đèn")
                } icon: {
                    Image(systemName: "lightbulb")
                }
            }
        }
    }
}

/// Một dòng cảnh trong trình đơn: dải màu nhỏ, tên, nhãn "Chồng".
struct LightSceneMenuLabel: View {
    let scene: SceneSummary
    let showsTag: Bool

    var body: some View {
        Label {
            Text(
                verbatim: showsTag && scene.stacking == .overlay
                    ? UIText.s("%@  ·  Chồng", "\(scene.name)") : scene.name)
        } icon: {
            Image(nsImage: SceneSwatchImage.image(scene.swatches))
        }
    }
}

/// Dải màu của cảnh vẽ thành ảnh nhỏ 22x10 để đặt trong trình đơn (trình đơn của macOS chỉ nhận chữ và ảnh).
enum SceneSwatchImage {
    static let size = NSSize(width: 22, height: 10)

    @MainActor static func image(_ swatches: [GroupSwatch]) -> NSImage {
        let colors =
            swatches.isEmpty
            ? [NSColor(LightingLiveText.keepColor)] : swatches.map { NSColor(LightingLiveText.color(of: $0)) }
        let image = NSImage(size: size, flipped: false) { rect in
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 2, yRadius: 2)
            NSColor.black.setFill()
            shape.fill()
            shape.addClip()
            let gap: CGFloat = 1
            let width = (rect.width - gap * CGFloat(colors.count - 1)) / CGFloat(colors.count)
            for (index, color) in colors.enumerated() {
                color.setFill()
                NSRect(x: CGFloat(index) * (width + gap), y: 0, width: width, height: rect.height).fill()
            }
            NSColor(white: 1, alpha: 0.18).setStroke()
            shape.lineWidth = 1
            shape.stroke()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// Ô thời gian mờ của dòng hành động đèn: Theo cảnh (mặc định), Cắt ngay, 1, 2, 3, 5, 10 giây. Giá trị khác (tệp cũ,
/// tự gõ) hiện thêm một dòng để không mất.
struct LightFadePicker: View {
    let fade: Double?
    let onChange: (Double?) -> Void

    var body: some View {
        Picker(selection: Binding(get: { fade }, set: { onChange($0) })) {
            ForEach(choices, id: \.self) { value in
                Text(verbatim: Self.title(value)).tag(value)
            }
        } label: {
            EmptyView()
        }
        .labelsHidden()
        .controlSize(.small)
        .fixedSize()
        .help(Text("Thời gian mờ"))
    }

    private var choices: [Double?] {
        let base = ItemActionsEditing.lightFadeChoices
        guard let fade, !base.contains(fade) else { return base }
        return base + [fade]
    }

    static func title(_ value: Double?) -> String {
        guard let value else { return String(localized: "Theo cảnh") }
        if value == 0 { return String(localized: "Cắt ngay") }
        return UIText.s("%@ giây", "\(LightingLiveText.seconds(value))")
    }
}

extension SlideAction {
    /// Thời gian mờ của hành động đèn; `nil` khi không phải hành động đèn. Giá trị trong là `nil` khi theo cảnh.
    var lightFade: Double?? {
        switch self {
        case .runLightScene(_, let fade), .releaseLightScene(_, let fade): return .some(fade)
        default: return nil
        }
    }
}

/// Đuôi của dòng hành động trong mọi danh sách (trang, mục, Thao tác nhanh): ô thời gian mờ cho hành động đèn khi mảng
/// Đèn dùng được, không thì không có gì.
struct LightFadeAccessory: View {
    let action: SlideAction
    let onChange: (Double?) -> Void
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let fade = action.lightFade, environment.lighting.sceneDirectory.isAvailable {
            LightFadePicker(fade: fade, onChange: onChange)
        }
    }
}

/// Dòng "Cảnh đèn" của bảng Hành động của mục (TL.8 mục 7.3): "Không đổi" hoặc một Cảnh đèn nền. Chọn là thêm hay thay
/// hành động chạy cảnh nền đầu tiên; "Không đổi" là xoá nó.
struct LightBasePicker: View {
    let item: ServicePlanItem
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let lights = environment.lighting.sceneDirectory
        let current = ItemActionsEditing.lightBase(in: item.entryActions, lights: lights)
        let bases = environment.lighting.menuScenes.filter { $0.stacking == .base }
        Picker(selection: Binding(get: { current }, set: { set($0, lights: lights) })) {
            Text("Không đổi").tag(UUID?.none)
            Divider()
            ForEach(bases) { scene in
                Label {
                    Text(verbatim: scene.name)
                } icon: {
                    Image(nsImage: SceneSwatchImage.image(scene.swatches))
                }
                .tag(UUID?.some(scene.id))
            }
        } label: {
            EmptyView()
        }
        .labelsHidden()
        .controlSize(.small)
    }

    private func set(_ id: UUID?, lights: LightSceneDirectory) {
        environment.editItemActions(String(localized: "Đổi Cảnh đèn của mục"), id: item.id) { list in
            ItemActionsEditing.setLightBase(id, in: &list, lights: lights)
        }
    }
}

// MARK: - Bảng lệnh (TL.8 mục 7.8)

extension AppEnvironment {
    /// "Cảnh đèn: <tên>" cho từng cảnh (bấm như ở ô Đèn) và "Nhả mọi Cảnh đèn chồng". Công tắc Đèn tắt: không có dòng
    /// nào. Tìm được bằng "den", "canh den", "light".
    func paletteLightCommands() -> [PaletteCommand] {
        let scenes = lighting.menuScenes
        guard lighting.sceneDirectory.isAvailable else { return [] }
        var commands = scenes.enumerated().map { index, scene in
            PaletteCommand(
                id: .runLightScene, title: UIText.s("Cảnh đèn: %@", "\(scene.name)"),
                keywords: ["den", "canh den", "light \(scene.name)"],
                shortcut: index < KeyBindingCatalog.lightSceneSlots ? keyLabel(.lightScene(index)) : nil,
                lightSceneID: scene.id)
        }
        if scenes.contains(where: { $0.stacking == .overlay }) {
            commands.append(
                PaletteCommand(
                    id: .releaseLightOverlays, title: String(localized: "Nhả mọi Cảnh đèn chồng"),
                    keywords: ["den", "canh den chong", "release light overlays"]))
        }
        return commands
    }
}
