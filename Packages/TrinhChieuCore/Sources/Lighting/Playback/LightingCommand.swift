import Foundation

/// Lệnh của mảng đèn (TL.3 mục 6). Tên case ổn định (README 4.1 quy tắc 5). `fade` kẹp 0...300 giây.
public enum LightingCommand: Sendable, Hashable, Codable {
    case runScene(UUID, fade: Double?)
    case releaseScene(UUID, fade: Double?)
    case releaseAllOverlays(fade: Double?)
    case setGrandMaster(Double)
    case setBlackout(Bool, fade: Double?)
    case toggleBlackout
    /// Xem thử trên đèn cảnh đang soạn (chưa lưu); `nil` là nhả.
    case preview(LightScene?)
    /// Thêm hoặc sửa.
    case saveScene(LightScene)
    case deleteScene(UUID)
    case reorderScenes([UUID])
    /// Sửa Giàn đèn, nhóm (TL.5).
    case replaceRig(LightRig)
    /// Chạy lại trạng thái trong sổ cũ (mục 7.3).
    case restoreLastSession
}

/// Ghi chú sau một lệnh, lời tiếng Việt để tầng ứng dụng đưa vào trung tâm cảnh báo.
public enum LightingNote: Sendable, Hashable {
    /// Cảnh đã đang chạy, không làm gì.
    case alreadyRunning(String)
    /// Đã đủ 8 Cảnh đèn chồng.
    case tooManyOverlays
    /// Nhả một Cảnh đèn nền bị từ chối: lệnh nhả không được làm tối hội trường.
    case cannotReleaseBase(String)
    /// Lệnh trỏ tới cảnh không còn.
    case sceneMissing(UUID)
    /// Lệnh nhả cảnh không đang chạy.
    case notRunning(String)
    /// Cảnh không lưu được vì có vấn đề mức Chặn.
    case sceneRejected(String)
    /// Không có trạng thái cũ để chạy lại.
    case nothingToRestore
    /// Đã khôi phục trạng thái đèn lần trước.
    case restored(String)
    /// Đọc ghi tệp đèn lỗi.
    case storage(LightingStoreNote)

    public var message: String {
        switch self {
        case .alreadyRunning(let name): return LightingUIText.s("Cảnh đèn \"%@\" đang chạy.", "\(name)")
        case .tooManyOverlays:
            return LightingUIText.s(
                "Đã có %@ Cảnh đèn chồng; nhả bớt một cảnh rồi bấm lại.", "\(LightingPlayback.maxOverlays)")
        case .cannotReleaseBase(let name):
            return LightingUIText.s(
                "\"%@\" là Cảnh đèn nền, không nhả được. Muốn tối thì bấm Tắt đèn, muốn đổi thì chạy cảnh khác.",
                "\(name)")
        case .sceneMissing: return LightingUIText.t("Cảnh đèn này không còn; bỏ qua lệnh.")
        case .notRunning(let name): return LightingUIText.s("Cảnh đèn \"%@\" không đang chạy.", "\(name)")
        case .sceneRejected(let reason): return LightingUIText.s("Không lưu được Cảnh đèn: %@", "\(reason)")
        case .nothingToRestore: return LightingUIText.t("Không có Cảnh đèn lần trước để chạy lại.")
        case .restored(let name): return LightingUIText.s("Đã đưa đèn về như lần trước (%@).", "\(name)")
        case .storage(let note): return LightingUIText.s("Tệp đèn: %@", "\(note.description)")
        }
    }
}

/// Việc đọc ghi do bộ điều phối làm ở nền sau một lệnh.
public enum LightingEffect: Sendable, Hashable {
    case persistScene(LightScene)
    case deleteSceneFile(UUID)
    case persistRig(LightRig)
}
