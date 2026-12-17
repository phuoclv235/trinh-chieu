import CoreModel
import Foundation
import Lighting
import LightingIO
import Testing

@testable import TrinhChieu

/// TL.8 PR 2: cầu nối trình chiếu sang mảng Đèn, danh mục Cảnh đèn, số liệu Kiểm tra trước buổi nhóm.
@Suite("Đèn: cầu nối trình chiếu")
@MainActor
struct LightingShowBridgeTests {
    @Test("Lời báo của mảng Đèn đổi ra kết quả cho trình chiếu")
    func noteMapping() {
        let id = UUID()
        #expect(LightingShowBridge.result([]) == .applied)
        #expect(LightingShowBridge.result([.alreadyRunning("A")]) == .applied)
        #expect(LightingShowBridge.result([.notRunning("A")]) == .applied)
        #expect(LightingShowBridge.result([.sceneMissing(id)]) == .sceneMissing)
        #expect(LightingShowBridge.result([.tooManyOverlays]) == .rejected)
        #expect(LightingShowBridge.result([.cannotReleaseBase("A")]) == .rejected)
    }

    @Test("Thời gian mờ của hành động đèn khớp giới hạn của Cảnh đèn")
    func fadeRange() {
        #expect(SlideAction.lightFadeRange == LightScene.fadeRange)
    }

    @Test("Công tắc tắt: cầu nối không làm gì, danh mục không dùng được, không có số liệu Kiểm tra")
    func switchedOff() {
        let module = LightingModule(journalDirectory: FileManager.default.temporaryDirectory)
        let bridge = LightingShowBridge(module: module)
        #expect(bridge.runScene(UUID(), fade: nil) == .unavailable)
        #expect(bridge.releaseScene(UUID(), fade: nil) == .unavailable)
        #expect(bridge.baseSceneID == nil)
        #expect(module.sceneDirectory == .unavailable)
        #expect(module.diagnostics.preflightFacts == nil)
        #expect(!module.pressScene(at: 0))
    }

    @Test("Số liệu Kiểm tra từ trạng thái đèn: dây, Tắt đèn, Cần tổng, Xem thử")
    func preflightFacts() {
        var diagnostics = LightingModule.Diagnostics(
            enabled: true, link: .noCable, rigIssueCount: 1, sessionIssueCount: 0, isBlackout: true,
            grandMaster: 0.05, isPreviewing: true)
        #expect(
            diagnostics.preflightFacts
                == PreflightMachineFacts.LightingFacts(
                    cableConnected: false, rigIssueCount: 1, isBlackout: true, grandMaster: 0.05,
                    isPreviewing: true))
        diagnostics.link = .sending("DMX")
        #expect(diagnostics.preflightFacts?.cableConnected == true)
        diagnostics.enabled = false
        #expect(diagnostics.preflightFacts == nil)
    }
}
