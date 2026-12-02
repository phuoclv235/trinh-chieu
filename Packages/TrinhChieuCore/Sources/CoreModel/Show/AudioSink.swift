import Foundation

/// Nơi nhận lớp Âm thanh (T1.18): bộ phát tiếng ở `TrinhChieuMedia`. Âm thanh không đi qua `RenderScene`; bộ điều
/// khiển gọi nơi này mỗi khi ``ShowState/audio`` đổi.
///
/// Độ bền (`plans/do-ben/README.md` mục 5): bộ phát mở và giải mã ở nền có thời hạn, không chặn luồng chính. Tệp
/// thiếu, hỏng, cụt hay định dạng lạ, hoặc thiết bị phát rớt giữa chừng: bộ phát gửi
/// `ShowCommand.advanceAudio(playbackID:)` như khi bản đã hết (lớp sang bản kế trong hàng chờ hoặc để trống, các lớp
/// hình không đổi) và báo cảnh báo ở màn điều khiển. Thiết bị cắm lại thì phát tiếp trên đúng thiết bị đã chọn.
@MainActor public protocol AudioSink: AnyObject {
    /// - Parameters:
    ///   - audio: bản phải phát; `nil` là dừng hẳn. `playbackID` mới là một lần phát mới. Có `fadeOutUntil` thì mờ
    ///     dần tới mốc đó.
    ///   - crossfade: giây mờ chéo từ bản cũ sang bản mới; 0 là cắt ngay.
    func audioDidChange(_ audio: AudioLayerState?, crossfade: Double)
}

/// Bộ ghi lại lệnh âm thanh, dùng khi không có bộ phát (Linux, test).
@MainActor public final class RecordingAudioSink: AudioSink {
    /// Một lần giao.
    public struct Delivery: Sendable, Equatable {
        public var audio: AudioLayerState?
        public var crossfade: Double
    }

    public private(set) var deliveries: [Delivery] = []

    public init() {}

    public func audioDidChange(_ audio: AudioLayerState?, crossfade: Double) {
        deliveries.append(Delivery(audio: audio, crossfade: crossfade))
    }
}
