import Foundation

/// Một ô chữ của chương trình cần đo xem có tràn không (TD.8 PR 3): khối chữ đúng như lúc lên màn và khung của nó theo
/// điểm ảnh khung vẽ của mẫu. Lõi chỉ gom; đo bằng Core Text ở tầng Mac (``TextOverflowCheck/measure``).
public struct PreflightTextBox: Sendable, Equatable {
    public var itemID: UUID
    /// Tên bài, để hiện trong dòng con.
    public var title: String
    /// Số thứ tự trang trong bài, đếm từ 1.
    public var slideNumber: Int
    public var block: TextBlock
    public var size: PixelSize

    public init(itemID: UUID, title: String, slideNumber: Int, block: TextBlock, size: PixelSize) {
        self.itemID = itemID
        self.title = title
        self.slideNumber = slideNumber
        self.block = block
        self.size = size
    }
}

extension PreflightContent {
    /// Tối đa số ô chữ gom một lần kiểm: chương trình rất dài thì đo phần đầu, không kéo dài lần kiểm.
    public static let textBoxLimit = 2_000

    /// Các ô chữ của bài hát, bài trình chiếu trong chương trình (kiểu ô mẫu đã áp phần đè, chữ đã đổi hoa, thường).
    /// Bỏ ô rỗng; thẻ động giữ nguyên chữ thẻ (dài hơn giá trị thật nên không bỏ sót). Kinh Thánh tự chia trang nên
    /// không gom.
    @MainActor public static func textBoxes(plan: ServicePlan, provider: any ShowContentProvider) -> [PreflightTextBox]
    {
        var boxes: [PreflightTextBox] = []
        let saved = provider.plan(plan.id) == plan
        for item in plan.items where item.isLiveable {
            let byItem = saved ? provider.sequence(for: .planItem(planID: plan.id, itemID: item.id)) : nil
            guard let sequence = byItem ?? item.preflightSource.flatMap({ provider.sequence(for: $0) }) else {
                continue
            }
            let theme = provider.theme(sequence.themeID)
            for (index, entry) in sequence.slides.enumerated() {
                for case .text(let text) in entry.slide.elements {
                    for part in SceneResolver.textBlocks(text, theme: theme, expand: { $0 }) {
                        guard part.frame.width >= 1, part.frame.height >= 1 else { continue }
                        boxes.append(
                            PreflightTextBox(
                                itemID: item.id, title: sequence.title, slideNumber: index + 1, block: part.block,
                                size: PixelSize(width: part.frame.width, height: part.frame.height)))
                        if boxes.count >= textBoxLimit {
                            return boxes
                        }
                    }
                }
            }
        }
        return boxes
    }
}

/// Chữ vẫn tràn ô sau khi tự co chữ tới cỡ nhỏ nhất (bảng mục 2 của đặc tả TD.8, mức Nên sửa). Mỗi trang tràn một
/// điểm; `subject` là `<tên bài>\u{1F}<số trang>`.
public struct TextOverflowCheck: PreflightCheck {
    public let name = "text-fit"
    public var boxes: [PreflightTextBox]
    /// Đo một khối chữ trong khung (điểm ảnh khung vẽ): `true` khi chữ vẫn tràn ở cỡ nhỏ nhất. Tầng Mac dùng bộ đo chữ
    /// của lõi dựng hình để đúng như trên màn.
    public var measure: @Sendable (TextBlock, PixelSize) -> Bool

    public init(boxes: [PreflightTextBox], measure: @escaping @Sendable (TextBlock, PixelSize) -> Bool) {
        self.boxes = boxes
        self.measure = measure
    }

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var found: [PreflightFinding] = []
        var reported: Set<String> = []
        for box in boxes {
            try Task.checkCancellation()
            let subject = "\(box.title)\u{1F}\(box.slideNumber)"
            let key = "\(box.itemID.uuidString)|\(subject)"
            guard !reported.contains(key), measure(box.block, box.size) else { continue }
            reported.insert(key)
            found.append(
                PreflightFinding(kind: .textOverflow, severity: .shouldFix, planItemID: box.itemID, subject: subject))
        }
        return found
    }
}
