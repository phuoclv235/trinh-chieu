import Foundation

/// Bản ghi trả lại Cảnh Màn LED khi tắt Zoom (Phuoc 2026-12-16: "Có cue khi bấm nguồn zoom với scene chưa", chọn A).
/// Bật Zoom thì Màn LED đổi sang ``ShowSettings/zoomLookID`` và ghi lại Cảnh cũ; tắt Zoom thì trả về Cảnh cũ, chỉ khi
/// Màn LED vẫn còn ở Cảnh Zoom (bạn hay mục đã tự đổi Cảnh trong lúc Zoom bật thì giữ nguyên).
public struct ZoomLookRestore: Sendable, Equatable, Codable {
    /// Cảnh Màn LED trước khi bật Zoom; `nil` là Cảnh mặc định của đầu ra.
    public var previousLookID: UUID?
    /// Cảnh đã đổi sang khi bật Zoom.
    public var lookID: UUID

    public init(previousLookID: UUID?, lookID: UUID) {
        self.previousLookID = previousLookID
        self.lookID = lookID
    }
}

extension InputSourceID {
    /// Nguồn Zoom: chụp cửa sổ Zoom hoặc hình nhận qua Cầu nối (Sân khấu, người đang nói, chia sẻ, từng người).
    public var isZoom: Bool {
        self == .zoomWindow || zoomFeed != nil
    }
}
