import Foundation

/// Ba cảnh xuất cùng lúc: đầu ra chính, cửa sổ phát và màn hình nhắc.
public struct ScenePublication: Sendable, Equatable, Codable {
    /// Đầu ra chính.
    public var program: RenderScene
    /// Cửa sổ phát gửi vào Zoom và camera ảo (TP.1). Chưa có Cảnh đầu ra hay phụ đề riêng thì giống `program`.
    public var broadcast: RenderScene
    /// Màn hình nhắc.
    public var stage: RenderScene

    /// `broadcast` bỏ trống là lấy bằng `program`.
    public init(program: RenderScene, broadcast: RenderScene? = nil, stage: RenderScene) {
        self.program = program
        self.broadcast = broadcast ?? program
        self.stage = stage
    }

    private enum CodingKeys: String, CodingKey {
        case program
        case broadcast
        case stage
    }

    /// Bản cũ thiếu `broadcast`: lấy bằng `program`.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let program = try container.decode(RenderScene.self, forKey: .program)
        self.program = program
        broadcast = try container.decodeIfPresent(RenderScene.self, forKey: .broadcast) ?? program
        stage = try container.decode(RenderScene.self, forKey: .stage)
    }

    /// `broadcast` giống hệt `program` thì không ghi (giải mã lấy lại bằng `program`): JSON gọn, bản cũ không đổi.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(program, forKey: .program)
        if broadcast != program {
            try container.encode(broadcast, forKey: .broadcast)
        }
        try container.encode(stage, forKey: .stage)
    }
}

/// Biến `ShowState` thành cảnh. Bản thật (`SceneResolver`) làm ở T1.5.
public protocol SceneResolving: Sendable {
    @MainActor func resolve(state: ShowState, provider: any ShowContentProvider, now: Date) -> ScenePublication
}

/// Nơi nhận cảnh: lõi dựng hình (đầu ra) và giao diện (xem trước).
@MainActor public protocol SceneSink: AnyObject {
    /// Giao cảnh cho các đầu ra (chính, cửa sổ phát và màn hình nhắc).
    func publishToOutputs(_ publication: ScenePublication)
    /// Giao cảnh cho ô xem trước trên màn điều khiển.
    func publishToPreview(_ publication: ScenePublication)
}
