import CoreModel
import Foundation
import LibraryStore
import RenderEngine

/// Cảnh đầu ra của từng đầu ra (TB.1): chọn bố cục, khung vẽ, lưu vào ``AppSettings`` và nạp lại khi mở ứng dụng.
/// Điều khiển tạm trong Cài đặt, Đầu ra và Bảng lệnh; trình soạn đầy đủ là TB.2.
extension AppEnvironment {
    /// Đầu ra có Cảnh đầu ra: LED và hình gửi lên Zoom (Cửa sổ phát, camera ảo), lưu và nạp lại khi mở ứng dụng.
    static let lookTargets: [OutputTarget] = [.program, .broadcast]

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

    /// Cảnh trên dải Cảnh: các cảnh bạn tick, theo thứ tự của ``availableLooks(for:)``.
    func stripLooks() -> [OutputLook] {
        let hidden = settings.value.hiddenStripLooks
        return availableLooks(for: .program).filter { !hidden.contains($0.id) }
    }

    /// Tick hoặc bỏ tick một cảnh trên dải Cảnh.
    func setLookOnStrip(_ lookID: UUID, visible: Bool) {
        if visible {
            settings.value.hiddenStripLooks.remove(lookID)
        } else {
            settings.value.hiddenStripLooks.insert(lookID)
        }
    }

    /// `⌃⌥1` đến `⌃⌥9` và dải nút Cảnh: đổi đầu ra chính sang cảnh thứ `index` của ``stripLooks()``.
    @discardableResult func switchLook(at index: Int) -> Bool {
        let looks = stripLooks()
        guard looks.indices.contains(index) else { return false }
        return setOutputLook(.program, lookID: looks[index].id)
    }

    /// Nhân bản một cảnh vào thư viện, không đổi màn đang chiếu. Trả bản sao, `nil` khi chưa mở thư viện.
    @discardableResult func duplicateLook(_ source: OutputLook) -> OutputLook? {
        guard let library else { return nil }
        var copy = source.duplicated(name: source.name + String(localized: " (bản sao)"))
        copy.setCanvasSize(outputCanvas(for: .program) ?? source.canvasSize)
        library.save(copy)
        return copy
    }

    /// Đổi tên cảnh tự tạo. Cảnh dựng sẵn hay tên rỗng thì bỏ qua.
    @discardableResult func renameLook(_ look: OutputLook, to name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !look.builtIn, !trimmed.isEmpty, let library else { return false }
        var updated = look
        updated.name = trimmed
        library.save(updated)
        return true
    }

    /// Xoá cảnh tự tạo vào thùng rác. Xoá trước, đổi màn sau: xoá lỗi thì LED giữ nguyên cảnh đang chiếu.
    @discardableResult func deleteLook(_ look: OutputLook) -> Bool {
        guard !look.builtIn, let library else { return false }
        do {
            _ = try library.moveToTrash([look.id])
        } catch {
            return false
        }
        if currentLookID(for: .program) == look.id {
            setOutputLook(.program, lookID: OutputLook.fullScreenID)
        }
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

    // MARK: - Phần khuất (TB.4)

    /// Đầu ra có phần khuất: đầu ra chính và cửa sổ phát (màn hình nhắc không dùng Cảnh đầu ra).
    static let blindZoneTargets: [OutputTarget] = [.program, .broadcast]

    /// Chiều cao màn và phần khuất của `target`: số bạn nhập, không thì mặc định của đầu ra.
    func blindZone(for target: OutputTarget) -> BlindZoneSettings {
        settings.value.blindZones[target.rawValue] ?? .defaults(for: target)
    }

    /// Vùng xem chính của `target` theo cài đặt.
    func viewingArea(for target: OutputTarget) -> ViewingArea {
        blindZone(for: target).viewingArea
    }

    /// Ghi chiều cao màn và phần khuất của `target` rồi dựng lại cảnh. Số không hợp lệ (âm, không phải số, chiều cao
    /// bằng 0) thì bỏ qua; phần khuất quá nửa màn thì giữ nguyên số bạn nhập nhưng chỉ tính nửa màn.
    func setBlindZone(_ target: OutputTarget, _ zone: BlindZoneSettings) {
        guard zone.screenHeight.isFinite, zone.screenHeight > 0, zone.hiddenHeight.isFinite, zone.hiddenHeight >= 0
        else { return }
        settings.value.blindZones[target.rawValue] = zone
        syncOutputCanvases()
    }

    /// Đưa khung vẽ và vùng xem chính vào nguồn nội dung và dựng lại cảnh nếu có gì đổi.
    func syncOutputCanvases() {
        guard let content else { return }
        var canvases: [OutputTarget: PixelSize] = [:]
        for target in Self.lookTargets {
            canvases[target] = outputCanvas(for: target)
        }
        var areas: [OutputTarget: ViewingArea] = [:]
        for target in Self.blindZoneTargets {
            areas[target] = viewingArea(for: target)
        }
        guard canvases != content.outputCanvases || areas != content.viewingAreas else { return }
        content.outputCanvases = canvases
        content.viewingAreas = areas
        syncZoomRibbon()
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
        for target in Self.blindZoneTargets {
            content.viewingAreas[target] = viewingArea(for: target)
        }
        syncZoomRibbon()
        for target in Self.lookTargets + [.stage] {
            guard let id = settings.value.outputLooks[target.rawValue] else { continue }
            send(.setLook(target, lookID: id))
        }
    }

    /// Bố cục đang áp cho màn hình nhắc: "Màn nhắc mặc định" (``StageLayout/promptLookID``) hoặc một Cảnh đầu ra.
    var stageLookID: UUID {
        if let show {
            return show.state.looks[.stage] ?? StageLayout.promptLookID
        }
        return settings.value.outputLooks[OutputTarget.stage.rawValue] ?? StageLayout.promptLookID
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
