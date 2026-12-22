import Foundation

/// Phép soạn khối màn nhắc của một Cảnh (TB.7, ``OutputLook/stageBlocks``): thêm, xoá, dời, đổi cỡ, ẩn hiện, bộ khối
/// mặc định. Mọi phép giữ danh sách đã chuẩn hoá (``StageBlockRegion/normalized(_:)``).
extension LookEditing {
    /// Thêm khối `block` ở `frame` (mặc định: chỗ của khối đó trong bộ mặc định). `nil` khi khối đã có, là `current`
    /// (chữ trang dùng vùng `slide`), hoặc Cảnh dựng sẵn.
    @discardableResult
    public static func addStageBlock(
        _ block: StageDisplayOptions.Block, frame: UnitRect? = nil, to look: inout OutputLook
    ) -> StageBlockRegion? {
        guard !look.builtIn, block != .current, !look.stageBlocks.contains(where: { $0.block == block }) else {
            return nil
        }
        let place = frame ?? StageBlockRegion.defaultSet().first { $0.block == block }?.frame ?? .full
        let region = StageBlockRegion(block: block, frame: place)
        look.stageBlocks = StageBlockRegion.normalized(look.stageBlocks + [region])
        return region
    }

    /// "Thêm bộ khối mặc định": thêm các khối chưa có, theo vị trí của bố cục mặc định. Trả số khối thêm.
    @discardableResult
    public static func addDefaultStageBlocks(to look: inout OutputLook) -> Int {
        guard !look.builtIn else {
            return 0
        }
        let have = Set(look.stageBlocks.map(\.block))
        let added = StageBlockRegion.defaultSet().filter { !have.contains($0.block) }.map {
            StageBlockRegion(block: $0.block, frame: $0.frame)
        }
        look.stageBlocks = StageBlockRegion.normalized(look.stageBlocks + added)
        return added.count
    }

    /// Xoá khối `id`. `false` khi không có.
    @discardableResult
    public static func removeStageBlock(_ id: UUID, from look: inout OutputLook) -> Bool {
        guard let index = look.stageBlocks.firstIndex(where: { $0.id == id }) else {
            return false
        }
        look.stageBlocks.remove(at: index)
        return true
    }

    /// Đặt khung (dời, đổi cỡ) của khối `id`, kẹp vào khung vẽ.
    @discardableResult
    public static func setStageBlockFrame(_ frame: UnitRect, of id: UUID, in look: inout OutputLook) -> Bool {
        update(id, in: &look) { $0.frame = frame.clamped }
    }

    /// Ẩn hiện khối `id`.
    @discardableResult
    public static func setStageBlockVisible(_ visible: Bool, of id: UUID, in look: inout OutputLook) -> Bool {
        update(id, in: &look) { $0.visible = visible }
    }

    /// Cỡ chữ riêng của khối `id` (kẹp `0.5...2`; `nil` là 1).
    @discardableResult
    public static func setStageBlockScale(_ scale: Double?, of id: UUID, in look: inout OutputLook) -> Bool {
        update(id, in: &look) { $0.scale = StageBlockRegion.validatedScale(scale) }
    }

    /// Khối nên có mà Cảnh chưa có, để trình soạn cảnh báo ("Cảnh này không có ô Đếm ngược"). Rỗng khi Cảnh không có
    /// khối nào (màn nhắc dùng bố cục mặc định).
    public static func missingStageBlocks(in look: OutputLook) -> [StageDisplayOptions.Block] {
        guard !look.stageBlocks.isEmpty else {
            return []
        }
        let have = Set(look.stageBlocks.map(\.block))
        return StageBlockRegion.placeable.filter { !have.contains($0) }
    }

    private static func update(
        _ id: UUID, in look: inout OutputLook, _ body: (inout StageBlockRegion) -> Void
    ) -> Bool {
        guard !look.builtIn, let index = look.stageBlocks.firstIndex(where: { $0.id == id }) else {
            return false
        }
        body(&look.stageBlocks[index])
        return true
    }
}
