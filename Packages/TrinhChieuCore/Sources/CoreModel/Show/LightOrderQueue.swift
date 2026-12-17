import Foundation

/// Một lệnh đèn chờ giao cho ``LightingSink`` (TL.8 mục 5.2).
struct LightOrder: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case run
        case release
    }

    var kind: Kind
    var sceneID: UUID
    /// Cảnh đèn chồng; `false` là Cảnh đèn nền (chỉ có lệnh chạy).
    var isOverlay: Bool
    var fade: Double?
    /// Hành động của người soạn gây ra lệnh; `nil` là lệnh trả lại khi rời mục: hỏng thì không ghi `failedActions`.
    var action: SlideAction?
}

/// Bộ giữ lệnh đèn của ``ShowController`` (TL.8 mục 5.2): một lần bấm, một lần đổi đèn. Chỉ ở bộ nhớ, không vào
/// ``ShowState`` hay Sổ trạng thái.
struct LightOrderQueue: Equatable, Sendable {
    /// Trần số lệnh, bằng trần hành động của một nơi.
    static let capacity = 16

    private(set) var orders: [LightOrder] = []

    var isEmpty: Bool { orders.isEmpty }

    /// Xếp một lệnh. Chạy cảnh nền bỏ mọi lệnh chạy cảnh nền trước (cái sau thắng); cùng một cảnh chồng chỉ giữ lệnh
    /// sau cùng. Vượt trần thì bỏ lệnh cũ nhất không phải cảnh nền.
    mutating func add(_ order: LightOrder) {
        if order.isOverlay {
            orders.removeAll { $0.isOverlay && $0.sceneID == order.sceneID }
        } else if order.kind == .run {
            orders.removeAll { !$0.isOverlay && $0.kind == .run }
        }
        orders.append(order)
        while orders.count > Self.capacity, let oldest = orders.firstIndex(where: { $0.isOverlay }) {
            orders.remove(at: oldest)
        }
    }

    mutating func removeAll() {
        orders = []
    }

    /// Lấy hết lệnh theo thứ tự xả: nhả cảnh chồng, chạy cảnh nền, chạy cảnh chồng.
    mutating func drain() -> [LightOrder] {
        let releases = orders.filter { $0.isOverlay && $0.kind == .release }
        let bases = orders.filter { !$0.isOverlay && $0.kind == .run }
        let overlays = orders.filter { $0.isOverlay && $0.kind == .run }
        orders = []
        return releases + bases + overlays
    }

    /// Cảnh nền sẽ sáng sau khi xả, khi `current` đang sáng.
    func base(after current: UUID?) -> UUID? {
        orders.last { !$0.isOverlay && $0.kind == .run }?.sceneID ?? current
    }

    /// Cảnh chồng `id` có sáng sau khi xả không, khi `running` là trạng thái hiện tại.
    func overlayRuns(_ id: UUID, running: Bool) -> Bool {
        guard let last = orders.last(where: { $0.isOverlay && $0.sceneID == id }) else {
            return running
        }
        return last.kind == .run
    }
}

/// Những gì một dãy hành động sẽ làm với đèn (tính cả bước Thao tác nhanh): mục sắp vào có tự đặt cảnh nền, tự chạy
/// cảnh chồng nào không, để rời mục trước không đổi đèn hai lần (TL.8 mục 5.4).
struct LightIntent: Equatable, Sendable {
    var setsBase = false
    var overlaysRun: Set<UUID> = []

    init() {}

    init(actions: [SlideAction], directory: LightSceneDirectory, macro: (UUID) -> Macro?) {
        for action in actions {
            add(action, directory: directory, macro: macro)
        }
    }

    private mutating func add(_ action: SlideAction, directory: LightSceneDirectory, macro: (UUID) -> Macro?) {
        switch action {
        case .runLightScene(let id, _):
            guard let scene = directory.scene(id) else { return }
            if scene.isOverlay {
                overlaysRun.insert(id)
            } else {
                setsBase = true
            }
        case .releaseLightScene(let id, _):
            overlaysRun.remove(id)
        case .runMacro(let id):
            for step in macro(id)?.steps ?? [] where !step.isMacro {
                add(step, directory: directory, macro: { _ in nil })
            }
        default:
            break
        }
    }
}
