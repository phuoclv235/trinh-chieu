import Foundation

/// Con số của bố cục Sân khấu. Các con số mặc định là đề xuất của kế hoạch (`TZ.10-san-khau-zoom.md` mục 3.3b), mức
/// cuối cùng do Phuoc duyệt trên mẫu chuyển động; giá trị ngoài khoảng cho phép được kẹp lại.
public struct StageLayoutParameters: Sendable, Hashable {
    /// Số ô một trang lưới, 1 đến 25.
    public var maxGridTiles: Int
    /// Tỉ lệ ngang trên dọc của một khung người.
    public var tileAspect: Double
    /// Khe hở giữa các khung và lề ngoài, theo bề rộng khung; tối thiểu 0,05 để khung người nói (một khung mỗi lúc)
    /// phóng 108% vẫn nằm trong khe hở, không đè khung bên.
    public var gapFraction: Double
    /// Bề dày dải nhỏ của Tiêu điểm kèm dải, theo chiều cao vùng (dải trên, dưới) hay bề rộng vùng (dải phải).
    public var stripFraction: Double
    /// Bề dày "Dải người tắt camera" ở mép dưới vùng, theo chiều cao vùng.
    public var nameRowFraction: Double
    /// Tỉ lệ ngang trên dọc của một thẻ tên trong dải người tắt camera.
    public var nameCardAspect: Double
    /// Bề rộng cột người nói của bố cục Chia sẻ kèm người nói, theo bề rộng vùng.
    public var sideColumnFraction: Double
    /// Khung người nói trong Lưới phóng quanh tâm ô, 1 đến 1,08.
    public var speakerScale: Double
    /// Độ sáng các khung khác khi có người nói trong Lưới, 0,7 đến 1.
    public var othersBrightness: Double
    /// Nhấn người nói trong Lưới (phóng và làm tối khung khác). Mặc định bật.
    public var emphasizesSpeaker: Bool

    public init(
        maxGridTiles: Int = 25, tileAspect: Double = 16.0 / 9.0, gapFraction: Double = 0.05,
        stripFraction: Double = 0.2, sideColumnFraction: Double = 0.24, speakerScale: Double = 1.04,
        othersBrightness: Double = 0.82, emphasizesSpeaker: Bool = true, nameRowFraction: Double = 0.11,
        nameCardAspect: Double = 3.4
    ) {
        self.maxGridTiles = min(max(maxGridTiles, 1), ZoomReceiveConfig.maxGridTilesLimit)
        self.tileAspect = Self.clamp(tileAspect, 0.5...4, fallback: 16.0 / 9.0)
        self.gapFraction = Self.clamp(gapFraction, 0.05...0.5, fallback: 0.05)
        self.stripFraction = Self.clamp(stripFraction, 0.08...0.4, fallback: 0.2)
        self.sideColumnFraction = Self.clamp(sideColumnFraction, 0.1...0.45, fallback: 0.24)
        self.speakerScale = Self.clamp(speakerScale, 1...1.08, fallback: 1.04)
        self.othersBrightness = Self.clamp(othersBrightness, 0.7...1, fallback: 0.82)
        self.emphasizesSpeaker = emphasizesSpeaker
        self.nameRowFraction = Self.clamp(nameRowFraction, 0.06...0.2, fallback: 0.11)
        self.nameCardAspect = Self.clamp(nameCardAspect, 1.5...6, fallback: 3.4)
    }

    public static let standard = StageLayoutParameters()

    private static func clamp(_ value: Double, _ range: ClosedRange<Double>, fallback: Double) -> Double {
        guard value.isFinite else {
            return fallback
        }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Ô đích của một khung người khi đứng yên.
public struct StageTarget: Sendable, Hashable {
    public enum Role: String, Sendable, Hashable, Codable {
        /// Ô của Lưới.
        case grid
        /// Người lớn: tiêu điểm, cạnh nhau, màn chia sẻ và người nói của Chia sẻ kèm người nói.
        case main
        /// Ô của dải nhỏ.
        case strip
        /// Thẻ tên của "Dải người tắt camera": không cần luồng hình.
        case nameCard
    }

    public var id: StageTileID
    /// Trong hệ toạ độ của mặt dựng Sân khấu (gốc góc trên trái), chưa tính phóng của người nói.
    public var rect: PixelRect
    public var role: Role
    /// 0 hoặc 1: khung này đang được nhấn là người nói (phóng ``StageLayoutParameters/speakerScale``, viền sáng).
    public var emphasis: Double
    /// 1, hoặc ``StageLayoutParameters/othersBrightness`` khi có người khác đang được nhấn.
    public var brightness: Double

    public init(id: StageTileID, rect: PixelRect, role: Role, emphasis: Double = 0, brightness: Double = 1) {
        self.id = id
        self.rect = rect
        self.role = role
        self.emphasis = emphasis
        self.brightness = brightness
    }
}

/// Trang đang hiện trên tổng số trang (lưới hay dải). `count` là 0 khi không có gì để chia trang.
public struct StagePageInfo: Sendable, Hashable {
    public var index: Int
    public var count: Int

    public init(index: Int, count: Int) {
        self.index = index
        self.count = count
    }

    public static let none = StagePageInfo(index: 0, count: 0)
}

/// Kết quả một lần giải bố cục: ô đích của mọi khung đang lên Sân khấu, theo thứ tự vẽ (sau đè trước).
public struct StageFrame: Sendable, Hashable {
    /// Vùng được giao (vùng xem chính của đầu ra quy về mặt dựng). Không ô đích nào ra ngoài vùng này.
    public var area: PixelRect
    /// Bố cục thật sự đã dùng (bố cục chọn không đủ người thì lùi về bố cục gần nhất, xem ``StageLayoutSolver``).
    public var layout: StageLayoutKind
    public var targets: [StageTarget]
    public var gridPage: StagePageInfo
    public var stripPage: StagePageInfo

    public init(
        area: PixelRect, layout: StageLayoutKind, targets: [StageTarget], gridPage: StagePageInfo = .none,
        stripPage: StagePageInfo = .none
    ) {
        self.area = area
        self.layout = layout
        self.targets = targets
        self.gridPage = gridPage
        self.stripPage = stripPage
    }

    public func target(for id: StageTileID) -> StageTarget? {
        targets.first { $0.id == id }
    }

    /// Luồng cần đăng ký cho đúng các khung đang lên Sân khấu (khung ở trang khác không đăng ký): cỡ theo chiều cao ô
    /// trên mặt dựng, người lớn vào Cầu nối Chính trước, ô lưới và dải vào Cầu nối lưới trước. Gọi ngay khi bắt đầu
    /// chuyển (không chờ chuyển xong), để khung sắp lớn lên có luồng nét sớm nhất (mục 3.3, 8.3).
    public func streamDemands(maximum: ZoomResolution = .p720) -> [ZoomStreamDemand] {
        let streamed = targets.filter { $0.role != .nameCard }
        let ordered = streamed.filter { $0.role == .main } + streamed.filter { $0.role != .main }
        return ordered.map { target in
            ZoomStreamDemand(
                target: target.id,
                resolution: ZoomResolution.fitting(height: target.rect.height, maximum: maximum),
                placement: target.role == .main ? .prominent : .grid)
        }
    }
}

/// Giải bố cục Sân khấu (TZ.10): hàm thuần từ ``StageState`` và vùng được giao ra ô đích của từng khung.
///
/// Bất biến (có test): mọi ô đích nằm trọn trong `area` (vùng xem chính, nên không ô nào vào phần khuất của LED); hai
/// ô bất kỳ không giao nhau, cách nhau ít nhất khe hở; Lưới tối đa ``StageLayoutParameters/maxGridTiles`` ô một trang.
///
/// Bố cục không đủ người thì lùi: không có ai được tiêu điểm thì lấy người nói, rồi người đầu tiên; Tiêu điểm kèm dải
/// không còn ai cho dải thì xếp người lớn như Cạnh nhau; Chia sẻ kèm người nói không có màn chia sẻ thì về Lưới.
public enum StageLayoutSolver {
    public static func solve(
        _ state: StageState, in area: PixelRect, parameters: StageLayoutParameters = .standard
    ) -> StageFrame {
        guard area.width.isFinite, area.height.isFinite, area.x.isFinite, area.y.isFinite, area.width >= 1,
            area.height >= 1
        else {
            return StageFrame(area: .zero, layout: state.layout, targets: [])
        }
        let visible = state.visibleTiles
        guard !visible.isEmpty else {
            return StageFrame(area: area, layout: state.layout, targets: [])
        }
        switch state.layout {
        case .grid:
            return grid(state, visible, area, parameters)
        case .spotlight:
            let main = mains(state, visible, limit: 1)
            return StageFrame(
                area: area, layout: .spotlight, targets: main.map { StageTarget(id: $0, rect: area, role: .main) })
        case .spotlightStrip:
            return spotlightStrip(state, visible, area, parameters)
        case .sideBySide:
            let chosen = mains(state, visible, limit: StageState.maxSideBySide, fillTo: 2)
            let rects = gridRects(count: chosen.count, in: area, parameters)
            return StageFrame(
                area: area, layout: .sideBySide,
                targets: zip(chosen, rects).map { StageTarget(id: $0, rect: $1, role: .main) })
        case .shareWithSpeaker:
            return shareWithSpeaker(state, visible, area, parameters)
        }
    }

    // MARK: Lưới

    private static func grid(
        _ state: StageState, _ visible: [StageTileID], _ area: PixelRect, _ parameters: StageLayoutParameters
    ) -> StageFrame {
        if state.rowsNoVideo {
            let cards = visible.filter(state.isCameraOff)
            if !cards.isEmpty, cards.count < visible.count {
                return gridWithNameRow(state, visible, cards, area, parameters)
            }
        }
        let (targets, page) = gridTargets(state, visible, area, parameters)
        return StageFrame(area: area, layout: .grid, targets: targets, gridPage: page)
    }

    private static func gridTargets(
        _ state: StageState, _ visible: [StageTileID], _ area: PixelRect, _ parameters: StageLayoutParameters
    ) -> (targets: [StageTarget], page: StagePageInfo) {
        let capacity = parameters.maxGridTiles
        let pageCount = (visible.count + capacity - 1) / capacity
        let page = min(state.gridPage, pageCount - 1)
        var tiles = Array(visible[(page * capacity)..<min(visible.count, (page + 1) * capacity)])
        if state.pullsSpeakerIntoView, let speaker = state.speaker, visible.contains(speaker),
            !tiles.contains(speaker), let last = tiles.indices.last
        {
            tiles[last] = speaker
        }
        let rects = gridRects(count: tiles.count, in: area, parameters)
        let emphasized = emphasizedSpeaker(state, tiles, parameters)
        let targets = zip(tiles, rects).map { id, rect in
            StageTarget(
                id: id, rect: rect, role: .grid, emphasis: id == emphasized ? 1 : 0,
                brightness: emphasized == nil || id == emphasized ? 1 : parameters.othersBrightness)
        }
        return (targets, StagePageInfo(index: page, count: pageCount))
    }

    /// Lưới kèm "Dải người tắt camera": người bật camera (và màn chia sẻ) chia lưới ở phần trên, người tắt camera thành
    /// một hàng thẻ tên ở mép dưới vùng (vẫn trong vùng xem chính, nên không vào phần khuất của LED). Hàng dài hơn bề
    /// rộng thì chia trang theo trang dải; người nói tắt camera được kéo vào trang đang hiện và được nhấn viền.
    private static func gridWithNameRow(
        _ state: StageState, _ visible: [StageTileID], _ cards: [StageTileID], _ area: PixelRect,
        _ parameters: StageLayoutParameters
    ) -> StageFrame {
        let thickness = area.height * parameters.nameRowFraction
        let band = PixelRect(x: area.x, y: area.y + area.height - thickness, width: area.width, height: thickness)
        let upper = PixelRect(x: area.x, y: area.y, width: area.width, height: area.height - thickness)
        let video = visible.filter { !cards.contains($0) }
        let solved = gridTargets(state, video, upper, parameters)
        var targets = solved.targets
        // Người nói bật camera đang được nhấn thì thẻ tên cũng tối đi như các khung khác.
        let dimmed = solved.targets.contains { $0.emphasis > 0 }

        let spacing = thickness * 0.14
        let height = thickness - 2 * spacing
        let width = min(height * parameters.nameCardAspect, area.width - 2 * spacing)
        let capacity = max(1, Int(((area.width - spacing) / (width + spacing)).rounded(.down)))
        let pageCount = (cards.count + capacity - 1) / capacity
        var page = min(state.stripPage, pageCount - 1)
        if state.pullsSpeakerIntoView, let speaker = state.speaker, let position = cards.firstIndex(of: speaker) {
            page = position / capacity
        }
        let shown = Array(cards[(page * capacity)..<min(cards.count, (page + 1) * capacity)])
        let rowWidth = Double(shown.count) * width + Double(shown.count - 1) * spacing
        let left = area.x + (area.width - rowWidth) / 2
        let talking = parameters.emphasizesSpeaker ? state.speaker : nil
        for (offset, id) in shown.enumerated() {
            let rect = PixelRect(
                x: left + Double(offset) * (width + spacing), y: band.y + spacing, width: width, height: height)
            targets.append(
                StageTarget(
                    id: id, rect: rect, role: .nameCard, emphasis: id == talking ? 1 : 0,
                    brightness: dimmed ? parameters.othersBrightness : 1))
        }
        return StageFrame(
            area: area, layout: .grid, targets: targets, gridPage: solved.page,
            stripPage: StagePageInfo(index: page, count: pageCount))
    }

    private static func emphasizedSpeaker(
        _ state: StageState, _ tiles: [StageTileID], _ parameters: StageLayoutParameters
    ) -> StageTileID? {
        guard parameters.emphasizesSpeaker, tiles.count > 1, let speaker = state.speaker, tiles.contains(speaker)
        else {
            return nil
        }
        return speaker
    }

    /// Ô đều nhau tỉ lệ ``StageLayoutParameters/tileAspect`` cho `count` khung trong `area`: chọn số cột cho khung lớn
    /// nhất, hàng cuối thiếu thì canh giữa, cả khối canh giữa. Lề ngoài và khe hở bằng `gapFraction` bề rộng khung.
    static func gridRects(count: Int, in area: PixelRect, _ parameters: StageLayoutParameters) -> [PixelRect] {
        guard count > 0 else {
            return []
        }
        let aspect = parameters.tileAspect
        let gap = parameters.gapFraction
        var best = (width: 0.0, columns: 1, rows: count)
        for columns in 1...count {
            let rows = (count + columns - 1) / columns
            let byWidth = area.width / (Double(columns) + Double(columns + 1) * gap)
            let byHeight = area.height / (Double(rows) / aspect + Double(rows + 1) * gap)
            let width = min(byWidth, byHeight)
            if width > best.width + 1e-9 {
                best = (width, columns, rows)
            }
        }
        let width = best.width
        let height = width / aspect
        let spacing = gap * width
        let blockHeight = Double(best.rows) * height + Double(best.rows - 1) * spacing
        let top = area.y + (area.height - blockHeight) / 2
        var rects: [PixelRect] = []
        rects.reserveCapacity(count)
        for row in 0..<best.rows {
            let inRow = row < best.rows - 1 ? best.columns : count - best.columns * (best.rows - 1)
            let rowWidth = Double(inRow) * width + Double(inRow - 1) * spacing
            let left = area.x + (area.width - rowWidth) / 2
            let y = top + Double(row) * (height + spacing)
            for column in 0..<inRow {
                let x = left + Double(column) * (width + spacing)
                rects.append(PixelRect(x: x, y: y, width: width, height: height))
            }
        }
        return rects
    }

    // MARK: Tiêu điểm

    /// Người lớn: người được tiêu điểm còn đang hiện; thiếu thì người nói, rồi người đầu tiên, cho tới `fillTo` người.
    private static func mains(
        _ state: StageState, _ visible: [StageTileID], limit: Int, fillTo: Int = 1
    ) -> [StageTileID] {
        var chosen = Array(state.spotlit.filter(visible.contains).prefix(limit))
        var candidates: [StageTileID] = []
        if let speaker = state.speaker {
            candidates.append(speaker)
        }
        candidates += visible
        for id in candidates where chosen.count < min(fillTo, limit) && visible.contains(id) && !chosen.contains(id) {
            chosen.append(id)
        }
        return chosen
    }

    private static func spotlightStrip(
        _ state: StageState, _ visible: [StageTileID], _ area: PixelRect, _ parameters: StageLayoutParameters
    ) -> StageFrame {
        let big = mains(state, visible, limit: StageState.maxSpotlit)
        let others = visible.filter { !big.contains($0) }
        guard !others.isEmpty else {
            let rects = gridRects(count: big.count, in: area, parameters)
            return StageFrame(
                area: area, layout: .spotlightStrip,
                targets: zip(big, rects).map { StageTarget(id: $0, rect: $1, role: .main) })
        }
        let edge = state.stripEdge
        let band: PixelRect
        let mainRegion: PixelRect
        switch edge {
        case .bottom:
            let thickness = area.height * parameters.stripFraction
            band = PixelRect(x: area.x, y: area.y + area.height - thickness, width: area.width, height: thickness)
            mainRegion = PixelRect(x: area.x, y: area.y, width: area.width, height: area.height - thickness)
        case .top:
            let thickness = area.height * parameters.stripFraction
            band = PixelRect(x: area.x, y: area.y, width: area.width, height: thickness)
            mainRegion = PixelRect(
                x: area.x, y: area.y + thickness, width: area.width, height: area.height - thickness)
        case .right:
            let thickness = area.width * parameters.stripFraction
            band = PixelRect(x: area.x + area.width - thickness, y: area.y, width: thickness, height: area.height)
            mainRegion = PixelRect(x: area.x, y: area.y, width: area.width - thickness, height: area.height)
        }
        let slots = stripSlots(in: band, vertical: edge == .right, parameters)
        let capacity = max(1, slots.count)
        let pageCount = (others.count + capacity - 1) / capacity
        var page = min(state.stripPage, pageCount - 1)
        if state.pullsSpeakerIntoView, let speaker = state.speaker, let position = others.firstIndex(of: speaker) {
            page = position / capacity
        }
        let shown = Array(others[(page * capacity)..<min(others.count, (page + 1) * capacity)])
        // Hàng thiếu thì canh giữa: dời cả hàng theo số ô trống.
        let shift = Double(slots.count - shown.count) / 2
        let step = slots.count > 1 ? (edge == .right ? slots[1].y - slots[0].y : slots[1].x - slots[0].x) : 0
        var targets = shown.enumerated().map { offset, id in
            var rect = slots.isEmpty ? band : slots[offset]
            if edge == .right {
                rect.y += shift * step
            } else {
                rect.x += shift * step
            }
            return StageTarget(id: id, rect: rect, role: .strip)
        }
        let mainRects = gridRects(count: big.count, in: mainRegion, parameters)
        targets += zip(big, mainRects).map { StageTarget(id: $0, rect: $1, role: .main) }
        return StageFrame(
            area: area, layout: .spotlightStrip, targets: targets,
            stripPage: StagePageInfo(index: page, count: pageCount))
    }

    /// Chỗ của dải nhỏ: khung tỉ lệ chuẩn, khe hở và lề như lưới, xếp từ đầu dải.
    private static func stripSlots(
        in band: PixelRect, vertical: Bool, _ parameters: StageLayoutParameters
    ) -> [PixelRect] {
        let aspect = parameters.tileAspect
        let gap = parameters.gapFraction
        let width: Double
        if vertical {
            width = band.width / (1 + 2 * gap)
        } else {
            // Chiều cao khung cộng hai lề bằng bề dày dải.
            width = band.height / (1 / aspect + 2 * gap)
        }
        let height = width / aspect
        let spacing = gap * width
        let length = vertical ? band.height : band.width
        let size = vertical ? height : width
        let count = Int(((length - spacing) / (size + spacing)).rounded(.down))
        guard count > 0, width > 0 else {
            return []
        }
        let used = Double(count) * size + Double(count - 1) * spacing
        let start = (length - used) / 2
        return (0..<count).map { index in
            let offset = start + Double(index) * (size + spacing)
            if vertical {
                return PixelRect(x: band.x + spacing, y: band.y + offset, width: width, height: height)
            }
            return PixelRect(x: band.x + offset, y: band.y + spacing, width: width, height: height)
        }
    }

    // MARK: Chia sẻ kèm người nói

    private static func shareWithSpeaker(
        _ state: StageState, _ visible: [StageTileID], _ area: PixelRect, _ parameters: StageLayoutParameters
    ) -> StageFrame {
        let share = visible.last { id in
            if case .share = id {
                return true
            }
            return false
        }
        guard let share else {
            var fallback = state
            fallback.layout = .grid
            return grid(fallback, visible, area, parameters)
        }
        let people = visible.filter { $0 != share }
        let person = state.speaker.flatMap { people.contains($0) ? $0 : nil } ?? people.first
        guard let person else {
            return StageFrame(
                area: area, layout: .shareWithSpeaker, targets: [StageTarget(id: share, rect: area, role: .main)])
        }
        let column = area.width * parameters.sideColumnFraction
        let shareRegion = PixelRect(x: area.x, y: area.y, width: area.width - column, height: area.height)
        let sideRegion = PixelRect(x: area.x + area.width - column, y: area.y, width: column, height: area.height)
        let shareRect = gridRects(count: 1, in: shareRegion, parameters)
        let personRect = gridRects(count: 1, in: sideRegion, parameters)
        var targets: [StageTarget] = []
        if let rect = personRect.first {
            targets.append(StageTarget(id: person, rect: rect, role: .main))
        }
        if let rect = shareRect.first {
            targets.append(StageTarget(id: share, rect: rect, role: .main))
        }
        return StageFrame(area: area, layout: .shareWithSpeaker, targets: targets)
    }
}
