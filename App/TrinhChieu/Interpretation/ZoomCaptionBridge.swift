import AppKit
import CoreModel
import Foundation
import LiveCaption
import Observation
import os

/// Phụ đề gốc của Zoom (TP.6): người dự họp bật nút "CC" của chính Zoom và thấy phụ đề dịch. Chủ phòng bấm "Sao chép mã
/// API" trong mục Phụ đề của Zoom, bạn dán vào nút "CC Zoom" ở khối Phiên dịch. Gửi dòng đã chốt của ngôn ngữ đang hiện
/// trên Zoom (chiều dịch, đầu ra "Cửa sổ phát") qua ``ZoomCaptionSender``.
///
/// Mã API là bí mật của cuộc họp: chỉ giữ trong bộ nhớ, không ghi đĩa, không ghi nhật ký; thoát Hệ thống là mất, cuộc
/// họp sau dán lại. Zoom chậm hay hỏng không chạm phụ đề trên màn và trang điện thoại (``ZoomCaptionSender/update(frame:)``
/// trả về ngay).
@MainActor @Observable final class ZoomCaptionBridge {
    private(set) var status = ZoomCaptionStatus.idle
    /// Tên máy chủ Zoom của mã đang dán (không có mã), để hiện.
    private(set) var host: String?

    @ObservationIgnored private let sender = ZoomCaptionSender(transport: URLSessionTransport())
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private weak var warnings: WarningCenter?
    @ObservationIgnored private var language: CaptionLanguage?
    @ObservationIgnored private let logger = Logger(.caption, "ZoomCaptions")

    var isOn: Bool { host != nil }

    /// Dòng ngắn cho khối Phiên dịch.
    var statusText: String {
        switch status {
        case .idle:
            return isOn ? String(localized: "Đang chờ dòng phụ đề") : String(localized: "Chưa dán mã API của Zoom")
        case .sending(let sent):
            return sent == 0 ? String(localized: "Đang chờ dòng phụ đề") : UIText.s("Đã gửi %@ dòng", "\(sent)")
        case .retrying: return String(localized: "Zoom chưa nhận, đang thử lại")
        case .stopped(let error): return error.description
        }
    }

    /// Đặt mã API đã dán. Trả lời báo lỗi khi địa chỉ không phải của Zoom; `nil` là đã nhận.
    @discardableResult
    func setEndpoint(pasted: String, environment: AppEnvironment) -> String? {
        let endpoint: ZoomCaptionEndpoint
        do {
            endpoint = try ZoomCaptionEndpoint(pasted: pasted)
        } catch {
            return error.description
        }
        warnings = environment.warnings
        host = endpoint.host
        watchStatuses()
        Task { await sender.setEndpoint(endpoint) }
        logger.notice("Bật phụ đề gốc Zoom (\(endpoint.host, privacy: .public))")
        return nil
    }

    /// Tắt: dừng gửi, xoá mã khỏi bộ nhớ.
    func clear() {
        host = nil
        status = .idle
        warnings?.zoomCaptionProblem = nil
        Task { await sender.setEndpoint(nil) }
        logger.notice("Tắt phụ đề gốc Zoom")
    }

    /// Ngôn ngữ đang hiện trên Zoom (đầu ra Cửa sổ phát) theo chiều dịch.
    func setLanguage(_ code: String?) {
        guard let code else { return }
        let language = CaptionLanguage(rawValue: code)
        guard language != self.language else { return }
        self.language = language
        Task { await sender.setLanguage(language) }
    }

    /// Khung đầy đủ của phiên. Trả về ngay.
    func feed(_ frame: CaptionFrame) {
        guard host != nil else { return }
        Task { await sender.update(frame: frame) }
    }

    /// Phiên dịch tắt: bỏ hàng chờ, giữ mã cho lần bật sau.
    func interpretationStopped() {
        guard host != nil else { return }
        Task { await sender.reset() }
    }

    private func watchStatuses() {
        guard watcher == nil else { return }
        let statuses = sender.statuses
        watcher = Task { [weak self] in
            for await status in statuses {
                guard let self else { return }
                self.status = status
                if case .stopped(let error) = status {
                    self.warnings?.zoomCaptionProblem = UIText.s(
                        "Phụ đề CC của Zoom đã dừng: %@", "\(error.description)")
                } else {
                    self.warnings?.zoomCaptionProblem = nil
                }
            }
        }
    }

    /// Hộp dán mã API của cuộc họp. Trả `true` khi đã nhận mã.
    @discardableResult
    func askEndpoint(environment: AppEnvironment) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Phụ đề trong nút CC của Zoom")
        alert.informativeText = """
            Trong Zoom, chủ phòng mở Phụ đề (Captions) > Thiết lập phụ đề thủ công > Sao chép mã API, rồi dán vào đây. \
            Mã chỉ dùng cho cuộc họp này, Hệ thống chỉ giữ trong bộ nhớ. Zoom chỉ nhận một ngôn ngữ: ngôn ngữ đang \
            hiện trên Zoom theo chiều dịch.
            """
        alert.addButton(withTitle: String(localized: "Bật"))
        alert.addButton(withTitle: String(localized: "Huỷ"))
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
        field.placeholderString = "https://wmcc.zoom.us/closedcaption?id=…"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        if let problem = setEndpoint(pasted: field.stringValue, environment: environment) {
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = String(localized: "Hệ thống chưa nhận mã này")
            failure.informativeText = problem
            failure.runModal()
            return false
        }
        return true
    }
}
