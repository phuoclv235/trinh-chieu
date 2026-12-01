import CoreModel
import Foundation
import LibraryStore
import RenderEngine

/// Cảnh đầu ra của từng đầu ra (TB.1): chọn bố cục, khung vẽ, lưu vào ``AppSettings`` và nạp lại khi mở ứng dụng.
/// Điều khiển tạm trong Cài đặt, Đầu ra và Bảng lệnh; trình soạn đầy đủ là TB.2.
extension AppEnvironment {
    /// Đầu ra có Cảnh đầu ra ở bản này. Cửa sổ phát (`broadcast`) thêm vào khi TZ.1 gắn đầu ra đó.
    static let lookTargets: [OutputTarget] = [.program]

    /// Bốn bố cục dựng sẵn rồi các cảnh tự tạo trong thư viện (theo tên).
    func availableLooks(for target: OutputTarget) -> [OutputLook] {
        let canvas = outputCanvas(for: target) ?? .fullHD
        let custom = (library?.looks.values).map(Array.init) ?? []
        return OutputLook.builtIns(canvas: canvas)
            + custom.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Cảnh đang áp cho `target`: trạng thái của lõi (cảnh đã chọn không có trong thư viện đang mở thì là
    /// "Toàn màn"), chưa mở thư viện thì theo cài đặt.
    func currentLookID(for target: OutputTarget) -> UUID {
        if let show {
            return show.state.looks[target] ?? OutputLook.fullScreenID
        }
        return settings.value.outputLooks[target.rawValue] ?? OutputLook.fullScreenID
    }

    /// Áp và ghi nhớ một Cảnh đầu ra. Trả `false` khi lõi bỏ qua (cảnh không còn).
    @discardableResult func setOutputLook(_ target: OutputTarget, lookID: UUID) -> Bool {
        guard send(.setLook(target, lookID: lookID)) == .applied else { return false }
        settings.value.outputLooks[target.rawValue] = lookID
        return true
    }

    /// Khung vẽ bạn nhập cho `target`; `nil` là theo màn đang gắn.
    func customCanvas(for target: OutputTarget) -> PixelSize? {
        settings.value.outputCanvases[target.rawValue]
    }

    /// Khung vẽ đang dùng: số bạn nhập, không thì điểm ảnh thật của màn đang gắn, không có màn thì khung của mẫu.
    func outputCanvas(for target: OutputTarget) -> PixelSize? {
        if let custom = customCanvas(for: target) {
            return custom
        }
        guard let role = target.outputRole, let display = outputs.attached[role] else { return nil }
        return PixelSize(width: Double(display.pixelWidth), height: Double(display.pixelHeight))
    }

    /// Đặt (hoặc bỏ, `nil`) khung vẽ của `target` rồi dựng lại cảnh.
    func setOutputCanvas(_ target: OutputTarget, _ size: PixelSize?) {
        if let size, !(size.width >= OutputLook.minimumCanvasSide && size.height >= OutputLook.minimumCanvasSide) {
            return
        }
        settings.value.outputCanvases[target.rawValue] = size
        syncOutputCanvases()
    }

    /// Đưa khung vẽ vào nguồn nội dung và dựng lại cảnh nếu khung đổi.
    func syncOutputCanvases() {
        guard let content else { return }
        var canvases: [OutputTarget: PixelSize] = [:]
        for target in Self.lookTargets {
            canvases[target] = outputCanvas(for: target)
        }
        guard canvases != content.outputCanvases else { return }
        content.outputCanvases = canvases
        // Gửi lại cảnh đang áp: lõi dựng lại cảnh trên khung mới (không đổi lựa chọn).
        for target in Self.lookTargets {
            send(.setLook(target, lookID: currentLookID(for: target)))
        }
    }

    /// Lúc mở thư viện: khung vẽ rồi các cảnh đã chọn. Cảnh không có trong thư viện này thì đầu ra là "Toàn màn"
    /// nhưng cài đặt vẫn giữ lựa chọn, để mở lại thư viện có cảnh đó thì cảnh trở lại.
    func restoreOutputLooks() {
        guard let content else { return }
        for target in Self.lookTargets {
            content.outputCanvases[target] = outputCanvas(for: target)
        }
        for target in Self.lookTargets {
            guard let id = settings.value.outputLooks[target.rawValue] else { continue }
            send(.setLook(target, lookID: id))
        }
    }

    /// Lệnh "Đổi cảnh đầu ra: <tên>" cho Bảng lệnh, mỗi cảnh một dòng.
    func paletteLookCommands() -> [PaletteCommand] {
        availableLooks(for: .program).map { look in
            let title = String(format: String(localized: "Change output look: %@"), look.name)
            return PaletteCommand(
                id: .setLook, title: title, keywords: ["output look \(look.name)", "canh dau ra"], lookID: look.id)
        }
    }
}

extension OutputTarget {
    /// Vai màn mang đầu ra này. Cửa sổ phát không phải một màn.
    var outputRole: OutputRole? {
        switch self {
        case .program: return .program
        case .stage: return .stage
        case .broadcast: return nil
        }
    }
}
