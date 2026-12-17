import Foundation

/// Một Cảnh đèn như trình chiếu thấy (TL.8): `CoreModel` không import `Lighting`, nên chỉ giữ mã, tên và loại cảnh.
public struct LightSceneRef: Sendable, Hashable {
    public var id: UUID
    public var name: String
    /// Cảnh đèn chồng (bật lên trên, nhả là về); `false` là Cảnh đèn nền.
    public var isOverlay: Bool

    public init(id: UUID, name: String, isOverlay: Bool) {
        self.id = id
        self.name = name
        self.isOverlay = isOverlay
    }
}

/// Danh mục Cảnh đèn của máy này (TL.8 mục 4).
public enum LightSceneDirectory: Sendable, Equatable {
    /// Công tắc "Dùng điều khiển đèn" tắt, hoặc máy không có mảng Đèn: hành động đèn bỏ im lặng.
    case unavailable
    case available([UUID: LightSceneRef])

    /// Cảnh theo mã; `nil` khi không có hoặc danh mục không dùng được.
    public func scene(_ id: UUID) -> LightSceneRef? {
        if case .available(let scenes) = self { return scenes[id] }
        return nil
    }

    public var isAvailable: Bool { self != .unavailable }
}

/// Kết quả một lệnh đèn.
public enum LightingSinkResult: Sendable, Equatable {
    /// Mảng Đèn đã nhận (kể cả "cảnh đang chạy rồi", "nhả cảnh không chạy").
    case applied
    /// Cảnh không còn.
    case sceneMissing
    /// Mảng Đèn từ chối (đã đủ 8 Cảnh đèn chồng, nhả Cảnh đèn nền).
    case rejected
    /// Không có phiên đèn đang chạy: bỏ im lặng.
    case unavailable
}

/// Đường duy nhất trình chiếu nói với mảng Đèn (TL.8, kiến trúc mục 9 quy tắc 2): chạy và nhả cảnh, hỏi cảnh đang
/// sáng. Theo mẫu ``DeviceCommandSink``: không đổi ``ShowState``, không vào Sổ trạng thái, Tập dượt không gửi, khôi
/// phục sau crash không gửi lại (mảng Đèn có sổ riêng).
@MainActor public protocol LightingSink: AnyObject {
    /// Cảnh đèn nền đang chạy (không tính cảnh nền cũ đang mờ ra); `nil` khi chưa có.
    var baseSceneID: UUID? { get }
    /// Cảnh đèn chồng đang chạy và chưa nhả.
    func isOverlayRunning(_ id: UUID) -> Bool
    /// Trả ngay; mọi việc mờ, gửi DMX là của mảng Đèn. `fade` `nil` là theo cảnh.
    func runScene(_ id: UUID, fade: Double?) -> LightingSinkResult
    func releaseScene(_ id: UUID, fade: Double?) -> LightingSinkResult
}

/// Nơi nhận giả cho test: ghi lệnh, giả trạng thái cảnh nền và cảnh chồng như mảng Đèn thật.
@MainActor public final class RecordingLightingSink: LightingSink {
    public enum Command: Sendable, Equatable {
        case run(UUID, fade: Double?)
        case release(UUID, fade: Double?)
    }

    public private(set) var commands: [Command] = []
    /// Cảnh có trên máy (mã → có phải cảnh chồng); cảnh lạ trả ``LightingSinkResult/sceneMissing``.
    public var scenes: [UUID: Bool]
    public var baseSceneID: UUID?
    public var runningOverlays: Set<UUID> = []
    /// Kết quả ép cho mọi lệnh (test đường từ chối); `nil` là tính như mảng Đèn thật.
    public var forcedResult: LightingSinkResult?

    public init(scenes: [UUID: Bool] = [:], baseSceneID: UUID? = nil) {
        self.scenes = scenes
        self.baseSceneID = baseSceneID
    }

    public func isOverlayRunning(_ id: UUID) -> Bool { runningOverlays.contains(id) }

    public func runScene(_ id: UUID, fade: Double?) -> LightingSinkResult {
        commands.append(.run(id, fade: fade))
        if let forcedResult { return forcedResult }
        guard let isOverlay = scenes[id] else { return .sceneMissing }
        if isOverlay {
            runningOverlays.insert(id)
        } else {
            baseSceneID = id
        }
        return .applied
    }

    public func releaseScene(_ id: UUID, fade: Double?) -> LightingSinkResult {
        commands.append(.release(id, fade: fade))
        if let forcedResult { return forcedResult }
        guard let isOverlay = scenes[id] else { return .sceneMissing }
        guard isOverlay else { return .rejected }
        runningOverlays.remove(id)
        return .applied
    }

    public func clearCommands() { commands = [] }
}

/// Đếm nơi đang dùng một Cảnh đèn (TL.8 mục 7.10): hộp hỏi khi xoá Cảnh đèn. Chỉ đếm dữ liệu đã nạp, không quét thư viện.
public enum LightSceneUsage {
    /// Số hành động trỏ tới cảnh `id` ở hành động khi vào mục của `plan`, hành động của trang trong `presentations` và
    /// bước của `macros`.
    public static func count(
        of id: UUID, plan: ServicePlan?, macros: [Macro], presentations: [Presentation]
    ) -> Int {
        var total = 0
        for item in plan?.items ?? [] {
            total += item.entryActions.filter { $0.lightSceneID == id }.count
        }
        for macro in macros {
            total += macro.steps.filter { $0.lightSceneID == id }.count
        }
        for presentation in presentations {
            for slide in presentation.groups.flatMap(\.slides) {
                total += slide.actions.filter { $0.lightSceneID == id }.count
            }
        }
        return total
    }
}
