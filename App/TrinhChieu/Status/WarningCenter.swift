import CoreModel
import Foundation
import LibraryStore
import Observation
import RenderEngine

/// Một cảnh báo trên thanh cảnh báo dưới thanh công cụ. Lỗi chỉ hiện ở màn điều khiển, không bao giờ lên đầu ra.
struct AppWarning: Identifiable, Equatable {
    enum Source: Hashable {
        case library(UUID)
        case render(RenderIssue)
        case outputMissing(String)
        case outputBlocked(String)
        case outputFailed(String)
        /// Cửa sổ phát không còn trên màn khi đang bật (TZ.1).
        case broadcastHidden
        /// Nguồn Zoom mất hình khi đang lên màn (TZ.3).
        case zoomLost
        /// Phòng Zoom không nhận tiếng gửi của Cầu nối (sự cố 16/12, 17/12/2026); Cầu nối đang tự gắn lại micro ảo.
        case zoomAudioSend
        /// Tệp âm thanh không phát được (T1.18).
        case audioFailed(MediaID)
        /// Không dựng được chỉ mục dò câu đọc nguyên văn (TA.1): chỉ mất lớp gợi ý theo lời.
        case scriptureQuotes
        /// Sự cố đứng hình, thoát không sạch (TR.4): lần chạy trước, hoặc vừa hết đứng.
        case diagnostics
        /// Thiết bị âm thanh đã chọn bị rút (TR.6 PR 2): Hệ thống giữ im lặng.
        case audioDeviceMissing
        /// Đọc Keychain quá hạn: macOS có thể đang chờ bạn bấm hộp hỏi quyền (khoá Zoom, phiên dịch, Trợ lý soạn).
        case keychainWaiting
        /// Điều khiển từ xa không mở được hay mất danh sách thiết bị (giai đoạn 5, X5).
        case remoteWeb
        /// Trang phụ đề trên điện thoại không mở được (TP.7 PR 2).
        case captionPage
        /// Phụ đề gốc của Zoom (nút CC) dừng: mã sai hay cuộc họp đã kết thúc (TP.6).
        case zoomCaptions
        /// Màn chắn không chạy (TR.3): Hệ thống dừng đột ngột thì màn đầu ra không giữ được hình.
        case curtain
        /// Tự sao lưu quá 24 giờ sau lịch mà chưa có bản (TS.4).
        case backup
        /// Rớt dây USB-DMX, dây bị phần mềm khác giữ (TL.5): chỉ khi mảng Đèn bật và đã có cảnh chạy.
        case lighting
        /// Bàn MIDI đang có nút gán bị rút, hay cổng OSC không mở được (N11.4).
        case controlDevices
        /// Lệnh ra thiết bị ngoài gửi không được (N11.5).
        case externalDevices
        /// Một máy con mất liên lạc, chậm, khác bản, thiếu media hay phông (TM.5); khoá là `NodeHostText.warningKey`.
        case node(String)
        /// Ổ chứa thư viện (ổ ngoài, NAS) bị tháo hay rớt khi đang mở thư viện; tự mất khi ổ gắn lại.
        case libraryDrive
        /// Nguồn trang web đang lên màn bị lỗi, sập, không đỗ được, hay ngốn bộ nhớ (TH.1, mã `input`).
        case webPage
    }

    enum Remedy: Equatable {
        /// "Chọn lại màn hình": mở Cài đặt > Đầu ra.
        case chooseScreens
        /// "Mở tệp lỗi trong Finder".
        case revealInFinder(URL)
        /// "Hiện lại Hệ thống": bỏ ẩn ứng dụng.
        case unhideApp
        /// "Chọn lại cửa sổ": mở hộp chọn cửa sổ Zoom.
        case chooseZoomWindow
        /// "Mở thư mục chẩn đoán" (TR.4).
        case openDiagnostics(URL)
        /// "Chọn thiết bị âm thanh": mở Cài đặt > Âm thanh để phát tạm qua thiết bị khác.
        case chooseAudioDevice
        /// "Mở Cài đặt Từ xa".
        case openRemoteSettings
        /// "Mở Cài đặt Đèn".
        case openLightingSettings
        /// "Mở Cài đặt Thiết bị" (N11.4).
        case openDeviceSettings
        /// Mở cửa sổ Thư viện ở mục "Xử lý xung đột" (TS.2): nút "Xem và chọn".
        case openConflicts
        /// "Mở Cài đặt Máy con".
        case openNodeSettings
    }

    let id: Source
    let message: String
    let remedy: Remedy?
    /// Lời gọn tối đa hai dòng cho cửa sổ Kiểm tra (đã có tên ngắn ở trên); `nil` là dùng `message`. Lời đủ vẫn
    /// là `message`, hiện ở lời nhắc khi rê chuột.
    var brief: String? = nil
    /// Tên thiết bị, màn hay đường dẫn mà cảnh báo nói tới, hiện một dòng riêng cắt giữa khi quá dài, để lời gọn
    /// không phụ thuộc độ dài tên; `nil` là không có.
    var subject: String? = nil
}

/// Gom cảnh báo từ thư viện (`loadProblems`), lõi dựng hình (nguồn lỗi, phông thiếu, chữ tràn) và đầu ra (màn bị
/// rút, màn đang chứa cửa sổ chính). Cảnh báo đầu ra tự biến mất khi màn cắm lại.
@MainActor @Observable final class WarningCenter {
    /// Cảnh báo của lõi dựng hình, mới nhất cuối.
    private(set) var renderWarnings: [RenderWarning] = []
    /// Tệp âm thanh không phát được, mới nhất cuối.
    private(set) var audioFailures: [MediaID] = []

    /// Lời báo khi không dò được câu đọc nguyên văn (TA.1); `nil` là không có sự cố.
    var scriptureQuoteProblem: String?

    /// Có lần đọc Keychain đang chờ quá hạn (thường là hộp hỏi quyền của macOS chưa ai bấm).
    var keychainWaiting = false

    /// Lời báo sự cố của nhật ký sự cố cục bộ (TR.4) và thư mục chẩn đoán; `nil` là không có. Lời mới thay lời cũ.
    private(set) var diagnosticNotice: (message: String, folder: URL)?

    func reportDiagnostic(_ message: String, folder: URL) {
        diagnosticNotice = (message, folder)
    }
    /// Lời báo của điều khiển từ xa (``RemoteBridge``); `nil` là ổn hoặc đang tắt.
    var remoteProblem: String?
    /// Lời báo tiếng gửi Zoom của ``ZoomSendController``; `nil` là đang gửi, hay không gửi tiếng. Tự mất khi có tiếng lại.
    var zoomAudioProblem: String?
    /// Lời báo của trang phụ đề trên điện thoại (``CaptionWebBridge``); `nil` là ổn hoặc đang tắt.
    var captionPageProblem: String?
    /// Lời báo của phụ đề gốc Zoom (``ZoomCaptionBridge``); `nil` là ổn hoặc chưa dán mã.
    var zoomCaptionProblem: String?

    /// Thư mục thư viện đang mở mà ổ chứa nó vừa bị tháo; `nil` là ổ còn. ``AppEnvironment`` đặt theo thông báo gắn,
    /// tháo ổ của macOS.
    var libraryDriveMissing: URL?

    /// Lời báo dây USB-DMX của ``LightingModule`` (TL.5); `nil` là ổn, đang tắt, hoặc chưa chạy cảnh nào. Dây về thì tự
    /// mất.
    var lightingProblem: String?

    /// Lời báo của ``ControlLinkService`` (N11.4): mất bàn MIDI có nút gán, cổng OSC bận. `nil` là ổn.
    var controlProblem: String?

    /// Lời báo của ``DeviceCommandDispatcher`` (N11.5): thiết bị ngoài không nhận lệnh. Gửi được lại thì tự mất.
    var deviceProblem: String?

    /// Lời báo của ``WebPageSources`` (TH.1); `nil` là ổn. Tình trạng hết thì tự mất.
    var webPageProblem: String?

    /// Một lời cảnh báo máy con (TM.5).
    struct NodeProblem: Equatable {
        var key: String
        var message: String
    }

    /// Cảnh báo máy con của ``NodeBridge`` (đã qua ân hạn khởi động 15 giây); rỗng khi ổn hay tắt. Tình trạng hết thì
    /// tự mất.
    private(set) var nodeProblems: [NodeProblem] = []

    func setNodeProblems(_ problems: [NodeProblem]) {
        guard problems != nodeProblems else { return }
        nodeProblems = problems
        dismissedNodes.formIntersection(problems.map(\.key))
    }

    /// Cảnh báo máy con bạn đã ẩn; hiện lại khi tình trạng hết rồi xảy ra lại.
    private var dismissedNodes: Set<String> = []

    /// Màn chắn không chạy được (TR.3); `nil` là đang chạy hoặc đã tắt trong Cài đặt.
    var curtainProblem: String?
    /// Tự sao lưu quá hạn (TS.4), do ``BackupScheduler`` đặt một lần cho mỗi mốc lịch; `nil` là không có.
    var backupProblem: String?

    /// Tên thiết bị âm thanh đã chọn đang bị rút (TR.6 PR 2); `nil` là thiết bị đang cắm hoặc theo hệ thống.
    var audioDeviceMissing: String?

    func audioFailed(_ id: MediaID) {
        audioFailures.removeAll { $0 == id }
        audioFailures.append(id)
        if audioFailures.count > 5 {
            audioFailures.removeFirst()
        }
    }

    /// Cảnh báo đầu ra bạn đã ẩn; hiện lại khi tình trạng đổi.
    private var dismissedOutputs: Set<Source> = []

    typealias Source = AppWarning.Source

    /// Nhận cảnh báo mới mỗi giây từ `RenderEngine.statistics`.
    func ingest(_ warnings: [RenderWarning]) {
        for warning in warnings {
            // Màn bị rút đã có cảnh báo riêng theo tên màn (từ `OutputRouter`), rõ hơn mã đầu ra.
            if case .outputDetached = warning.issue {
                continue
            }
            renderWarnings.removeAll { $0.issue == warning.issue }
            renderWarnings.append(warning)
        }
        if renderWarnings.count > 20 {
            renderWarnings.removeFirst(renderWarnings.count - 20)
        }
    }

    /// Mọi cảnh báo đang có, đầu ra trước (khẩn nhất), rồi thư viện, rồi nguồn.
    func warnings(library: LibraryStore?, outputs: OutputRouter, zoomLostWhileLive: Bool = false) -> [AppWarning] {
        var result: [AppWarning] = []
        if zoomLostWhileLive, !hidesZoomLost {
            result.append(
                AppWarning(
                    id: .zoomLost, message: String(localized: "Lost the picture from Zoom; holding the last frame."),
                    remedy: .chooseZoomWindow))
        }
        if let problem = zoomAudioProblem {
            result.append(AppWarning(id: .zoomAudioSend, message: problem, remedy: nil))
        }
        if let device = audioDeviceMissing {
            let format = String(
                localized: "Audio device \"%@\" is disconnected; staying silent instead of the Mac speakers.")
            result.append(
                AppWarning(
                    id: .audioDeviceMissing, message: String(format: format, device), remedy: .chooseAudioDevice,
                    brief: String(localized: "Đang im lặng, không phát ra loa máy. Cắm lại là có tiếng."),
                    subject: device))
        }
        for assignment in outputs.missing {
            let source = Source.outputMissing(assignment.displayUUID)
            guard !dismissedOutputs.contains(source) else { continue }
            let format = String(localized: "Screen \"%@\" (%@) is disconnected.")
            result.append(
                AppWarning(
                    id: source,
                    message: String(format: format, assignment.displayName, assignment.role.localizedName),
                    remedy: .chooseScreens, brief: String(localized: "Cắm lại là tự lên hình."),
                    subject: "\(assignment.displayName) · \(assignment.role.localizedName)"))
        }
        for assignment in outputs.blocked {
            let source = Source.outputBlocked(assignment.displayUUID)
            guard !dismissedOutputs.contains(source) else { continue }
            let format = String(localized: "Screen \"%@\" holds the main window; %@ waits for it to move.")
            result.append(
                AppWarning(
                    id: source,
                    message: String(format: format, assignment.displayName, assignment.role.localizedName),
                    remedy: .chooseScreens,
                    brief: String(localized: "Màn này đang chứa cửa sổ chính. Kéo cửa sổ sang màn khác."),
                    subject: "\(assignment.displayName) · \(assignment.role.localizedName)"))
        }
        for (uuid, _) in outputs.attachFailures.sorted(by: { $0.key < $1.key }) {
            let source = Source.outputFailed(uuid)
            guard !dismissedOutputs.contains(source) else { continue }
            let name = outputs.displays.first { $0.uuid == uuid }?.name ?? uuid
            let format = String(localized: "Cannot show output on screen \"%@\".")
            result.append(
                AppWarning(
                    id: source, message: String(format: format, name), remedy: .chooseScreens,
                    brief: String(localized: "Chưa đưa được hình ra màn này."), subject: name))
        }
        if outputs.broadcast == .hidden {
            result.append(
                AppWarning(
                    id: .broadcastHidden,
                    message: String(localized: "The broadcast window is not on screen; Zoom may lose the picture."),
                    remedy: .unhideApp))
        }
        if let missing = libraryDriveMissing {
            let format = String(
                localized:
                    "Ổ chứa thư viện (%@) đã bị tháo. Bài, chương trình đang mở vẫn chiếu được; gắn ổ lại thì Hệ thống tự đọc tiếp."
            )
            let brief = String(localized: "Bài đang mở vẫn chiếu được; gắn ổ lại là Hệ thống tự đọc tiếp.")
            result.append(
                AppWarning(
                    id: .libraryDrive, message: String(format: format, missing.path), remedy: nil, brief: brief,
                    subject: missing.path))
        }
        if let library {
            for problem in library.loadProblems {
                // Không hỏi đĩa ở đây (hàm chạy mỗi lần vẽ thanh cảnh báo; ổ treo làm màn điều khiển đứng, dò lỗi
                // 25/12, G40): tệp còn hay không được xét lúc bấm "Hiện trong Finder".
                let url = library.root.appendingPathComponent(problem.relativePath)
                // Xung đột đồng bộ (TS.2): chọn bản ngay trong app thay vì mở Finder.
                let remedy: AppWarning.Remedy =
                    problem.kind == .syncConflict ? .openConflicts : .revealInFinder(url)
                result.append(AppWarning(id: .library(problem.id), message: problem.message, remedy: remedy))
            }
        }
        if let notice = diagnosticNotice {
            result.append(
                AppWarning(id: .diagnostics, message: notice.message, remedy: .openDiagnostics(notice.folder)))
        }
        if keychainWaiting {
            result.append(
                AppWarning(
                    id: .keychainWaiting,
                    message: String(
                        localized: """
                            macOS đang hỏi quyền đọc khoá trong Keychain. Zoom, phiên dịch tạm chờ; \
                            bấm Luôn cho phép trong hộp hỏi để chạy tiếp.
                            """),
                    remedy: nil))
        }
        if let problem = remoteProblem {
            result.append(AppWarning(id: .remoteWeb, message: problem, remedy: .openRemoteSettings))
        }
        // Cùng máy chủ với remote: cổng hỏng thì một lời báo là đủ.
        if let problem = captionPageProblem, remoteProblem == nil {
            result.append(AppWarning(id: .captionPage, message: problem, remedy: nil))
        }
        if let problem = zoomCaptionProblem {
            result.append(AppWarning(id: .zoomCaptions, message: problem, remedy: nil))
        }
        if let problem = curtainProblem {
            result.append(AppWarning(id: .curtain, message: problem, remedy: nil))
        }
        if let problem = backupProblem {
            result.append(AppWarning(id: .backup, message: problem, remedy: nil))
        }
        if let problem = lightingProblem {
            result.append(AppWarning(id: .lighting, message: problem, remedy: .openLightingSettings))
        }
        if let problem = controlProblem {
            result.append(AppWarning(id: .controlDevices, message: problem, remedy: .openDeviceSettings))
        }
        if let problem = deviceProblem {
            result.append(AppWarning(id: .externalDevices, message: problem, remedy: .openDeviceSettings))
        }
        if let problem = webPageProblem {
            result.append(AppWarning(id: .webPage, message: problem, remedy: nil))
        }
        for problem in nodeProblems where !dismissedNodes.contains(problem.key) {
            result.append(AppWarning(id: .node(problem.key), message: problem.message, remedy: .openNodeSettings))
        }
        if let problem = scriptureQuoteProblem {
            result.append(AppWarning(id: .scriptureQuotes, message: problem, remedy: nil))
        }
        for id in audioFailures.reversed() {
            let name = library?.media[id]?.originalName ?? id.rawValue
            let format = String(localized: "Cannot play \"%@\"; the audio layer moved on.")
            result.append(
                AppWarning(
                    id: .audioFailed(id), message: String(format: format, name),
                    remedy: library?.mediaURL(id).map(AppWarning.Remedy.revealInFinder)))
        }
        for warning in renderWarnings.reversed() {
            var remedy: AppWarning.Remedy?
            switch warning.issue {
            case .imageFailed(let id), .videoFailed(let id):
                remedy = library?.mediaURL(id).map(AppWarning.Remedy.revealInFinder)
            case .textTruncated, .fontMissing, .outputDetached:
                remedy = nil
            }
            result.append(AppWarning(id: .render(warning.issue), message: warning.message, remedy: remedy))
        }
        return result
    }

    /// Ẩn một cảnh báo.
    func dismiss(_ warning: AppWarning, library: LibraryStore?) {
        switch warning.id {
        case .library(let id):
            library?.dismissProblem(id)
        case .render(let issue):
            renderWarnings.removeAll { $0.issue == issue }
        case .audioFailed(let id):
            audioFailures.removeAll { $0 == id }
        case .scriptureQuotes:
            scriptureQuoteProblem = nil
        case .diagnostics:
            diagnosticNotice = nil
        case .audioDeviceMissing:
            audioDeviceMissing = nil
        case .keychainWaiting:
            keychainWaiting = false
        case .remoteWeb:
            remoteProblem = nil
        case .curtain:
            curtainProblem = nil
        case .backup:
            backupProblem = nil
        case .captionPage:
            captionPageProblem = nil
        case .zoomCaptions:
            zoomCaptionProblem = nil
        case .zoomAudioSend:
            zoomAudioProblem = nil
        case .lighting:
            lightingProblem = nil
        case .controlDevices:
            controlProblem = nil
        case .externalDevices:
            deviceProblem = nil
        case .webPage:
            webPageProblem = nil
        case .libraryDrive:
            libraryDriveMissing = nil
        case .node(let key):
            dismissedNodes.insert(key)
        case .outputMissing, .outputBlocked, .outputFailed, .broadcastHidden, .zoomLost:
            dismissedOutputs.insert(warning.id)
        }
    }

    /// Bạn đã ẩn cảnh báo mất hình Zoom của lần mất hình này.
    var hidesZoomLost: Bool { dismissedOutputs.contains(.zoomLost) }

    /// Hình Zoom đã về (hoặc Zoom rời màn): lần mất hình sau lại báo, dù lần trước bạn đã ẩn cảnh báo (G17).
    func noteZoomPicture(lost: Bool) {
        if !lost {
            dismissedOutputs.remove(.zoomLost)
        }
    }

    /// Quên các cảnh báo đầu ra đã ẩn mà tình trạng đã hết, để lần sau xảy ra lại thì hiện lại.
    func pruneDismissed(outputs: OutputRouter) {
        let active = Set(
            outputs.missing.map { Source.outputMissing($0.displayUUID) }
                + outputs.blocked.map { Source.outputBlocked($0.displayUUID) }
                + outputs.attachFailures.keys.map { Source.outputFailed($0) })
        dismissedOutputs.formIntersection(active)
    }
}

extension OutputRole {
    /// Tên vai trên giao diện.
    var localizedName: String {
        switch self {
        case .program: return String(localized: "Main output")
        case .stage: return String(localized: "Stage display")
        case .broadcast: return String(localized: "Broadcast window")
        }
    }
}
