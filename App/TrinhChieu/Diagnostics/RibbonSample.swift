import CoreModel
import Foundation

/// Dải Zoom bằng hình mẫu, không cần phòng Zoom (chỉ bản Debug; coordinator dặn 2027-01-02 cho mọi lần kiểm Dải và
/// Sân khấu trên máy không vào phòng được). Đọc biến môi trường lúc mở app, mặc định tắt; bản phát hành không có.
///
/// - `TC_DIAG_FAKE_ZOOM_RIBBON=1`: nút Dải bật được ngoài phòng, dải hiện `TC_DIAG_FAKE_ZOOM_RIBBON_COUNT` (mặc định 4,
///   1 đến 12) thẻ tên mẫu "Người dự 1"… (thẻ tắt camera, không cần hình).
/// - `TC_DIAG_RIBBON_FRAME="x,y,w,h"` (thêm `,bleed` để Cho tràn): lần đầu đưa dải lên thì đặt khối Dải Zoom của Cảnh
///   đang dùng ở khung này (toạ độ đơn vị theo vùng xem chính), để chụp trạng thái mà không phải kéo chuột.
enum RibbonSample {
    #if DEBUG
        static let enabled = ProcessInfo.processInfo.environment["TC_DIAG_FAKE_ZOOM_RIBBON"] == "1"
        static let count: Int = {
            let raw = Int(ProcessInfo.processInfo.environment["TC_DIAG_FAKE_ZOOM_RIBBON_COUNT"] ?? "") ?? 4
            return min(max(raw, 1), 12)
        }()
        static let presetFrame: LivePlacement? = parseFrame(ProcessInfo.processInfo.environment["TC_DIAG_RIBBON_FRAME"])
    #else
        static let enabled = false
        static let count = 0
        static let presetFrame: LivePlacement? = nil
    #endif

    /// Người mẫu trong dải: thẻ tên, không hình.
    static var tiles: [StageTileID] { (1...max(count, 1)).map { StageTileID.participant(UInt32(9000 + $0)) } }

    static var names: [StageTileID: String] {
        // giữ tiếng Việt: tên mẫu chỉ có ở bản Debug
        Dictionary(tiles.enumerated().map { ($1, "Người dự \($0 + 1)") }, uniquingKeysWith: { first, _ in first })
    }

    /// "x,y,w,h[,bleed]" → vị trí; sai dạng hay ngoài khoảng thì `nil` (bỏ qua, không văng).
    static func parseFrame(_ raw: String?) -> LivePlacement? {
        guard let raw, !raw.isEmpty else { return nil }
        let parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 4 || parts.count == 5 else { return nil }
        let numbers = parts.prefix(4).compactMap(Double.init)
        guard numbers.count == 4, numbers.allSatisfy({ $0.isFinite && $0 >= 0 && $0 <= 1.2 }), numbers[2] > 0,
            numbers[3] > 0
        else { return nil }
        let bleed = parts.count == 5 && parts[4].lowercased() == "bleed"
        return LivePlacement(
            frame: UnitRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3]), bleed: bleed)
    }
}

extension AppEnvironment {
    /// Bản Debug có `TC_DIAG_FAKE_ZOOM_RIBBON=1`: đưa người mẫu vào dải (gọi khi dải lên).
    func publishRibbonSampleIfNeeded() {
        guard RibbonSample.enabled, !zoomMeeting.isInMeeting else { return }
        zoomRibbon.publish(
            tiles: RibbonSample.tiles, speaker: RibbonSample.tiles.first, names: RibbonSample.names,
            cameraOff: Set(RibbonSample.tiles))
    }

    /// Bản Debug có `TC_DIAG_RIBBON_FRAME`: lần đầu dải lên thì đặt khối Dải Zoom của Cảnh đang dùng.
    func applyRibbonSampleFrameIfNeeded() {
        guard let placement = RibbonSample.presetFrame, !ribbonSampleFrameApplied else { return }
        ribbonSampleFrameApplied = true
        var value = settings.value.livePlacements
        value.set(placement, look: currentLookID(for: .program), layer: .ribbon)
        settings.value.livePlacements = value
        show?.updateSettings(showSettings)
        show?.tick()
    }
}
