import CoreModel
import Foundation
import Lighting
import LightingIO
import os

/// Cầu nối trình chiếu sang mảng Đèn (TL.8 mục 6.1): `ShowController` giao lệnh chạy, nhả Cảnh đèn qua đây. Giữ yếu
/// ``LightingModule``; không có phiên đèn đang chạy (công tắc tắt, đang mở, đang dừng) thì trả
/// ``LightingSinkResult/unavailable`` và không làm gì. Lệnh của trang, mục không bật tắt cảnh chồng như nút ở ô Đèn:
/// chạy là chạy, nhả là nhả.
@MainActor final class LightingShowBridge: LightingSink {
    private weak var module: LightingModule?
    private let logger = Logger(.light, "LightingShowBridge")

    init(module: LightingModule) {
        self.module = module
    }

    private var controller: LightingController? {
        guard let session = module?.session, session.phase == .running, module?.isEnabled == true else { return nil }
        return session.controller
    }

    var baseSceneID: UUID? { controller?.state.base?.sceneID }

    func isOverlayRunning(_ id: UUID) -> Bool {
        controller?.state.overlays.contains { $0.sceneID == id && $0.releasingSince == nil } ?? false
    }

    func runScene(_ id: UUID, fade: Double?) -> LightingSinkResult {
        guard let controller else { return .unavailable }
        let notes = controller.send(.runScene(id, fade: fade))
        logger.info("Trình chiếu chạy Cảnh đèn \(controller.scenes[id]?.name ?? id.uuidString, privacy: .public)")
        return Self.result(notes)
    }

    func releaseScene(_ id: UUID, fade: Double?) -> LightingSinkResult {
        guard let controller else { return .unavailable }
        let notes = controller.send(.releaseScene(id, fade: fade))
        logger.info("Trình chiếu nhả Cảnh đèn \(controller.scenes[id]?.name ?? id.uuidString, privacy: .public)")
        return Self.result(notes)
    }

    /// Đổi lời báo của mảng Đèn ra kết quả cho trình chiếu: cảnh không còn, bị từ chối (đủ cảnh chồng, nhả cảnh nền)
    /// là lỗi; "đang chạy rồi", "không đang chạy" là đã nhận.
    nonisolated static func result(_ notes: [LightingNote]) -> LightingSinkResult {
        for note in notes {
            switch note {
            case .sceneMissing: return .sceneMissing
            case .tooManyOverlays, .cannotReleaseBase: return .rejected
            default: continue
            }
        }
        return .applied
    }
}
