import Foundation

/// Khối màn nhắc đặt trong Cảnh đầu ra (TB.7, ``OutputLook/stageBlocks``): chỉ dựng cho màn hình nhắc.
extension SceneResolver {
    /// Lớp đè của màn nhắc khi Cảnh có khối: từng khối dựng vào khung của nó (khung vẽ của Cảnh) bằng bộ dựng chữ của
    /// ``StageLayout``. Khối ẩn ở Cài đặt › Màn hình nhắc vẫn ẩn; khối không có vùng thì không hiện. Lời nhắn màn nhắc
    /// không phải khối: lớp gọi thêm vào ở chỗ mặc định.
    func stageBlockItems(
        _ blocks: [StageBlockRegion], canvas: PixelSize, state: ShowState, live: LiveContext,
        provider: any ShowContentProvider, now: Date
    ) -> [RenderItem] {
        let options = state.settings.stage
        let textScale = state.settings.effectiveStageTextScale
        var items: [RenderItem] = []
        for region in blocks where region.visible && options.isVisible(region.block) {
            let frame = region.frame.pixelRect(in: canvas)
            let scale = region.effectiveScale * options.scale(region.block)
            switch region.block {
            case .countdown, .clip:
                let widget =
                    region.block == .countdown
                    ? StageLayout.countdownWidget(state.timers[StageLayout.countdownSlot], now: now)
                    : StageLayout.clipWidget(state: state, provider: provider, now: now)
                guard let widget else {
                    continue
                }
                items += StageLayout.widgetItems(widget, frame: frame).map { Self.scaledText($0, by: scale) }
            case .title, .clock, .next, .notes:
                guard let stageRegion = Self.stageRegion(region.block),
                    let string = stageBlockText(region.block, state: state, live: live, provider: provider),
                    !string.allSatisfy(\.isWhitespace)
                else {
                    continue
                }
                var style = stageRegion.style
                // Cỡ theo khung vẽ của Cảnh như lớp đè mặc định (khung 1920x1080 co vào khung vẽ).
                let canvasScale = canvas.height / StageLayout.canvas.height.nonZero
                style.fontSize *= scale * (stageRegion.scales ? textScale : 1) * canvasScale
                let block = TextBlock(
                    string: string, style: style, autoFit: stageRegion.autoFit, maxLines: stageRegion.maxLines)
                items.append(.text(block, frame: frame))
            case .current:
                continue
            }
        }
        return items
    }

    /// Chữ của một khối, như bố cục màn nhắc mặc định đặt.
    private func stageBlockText(
        _ block: StageDisplayOptions.Block, state: ShowState, live: LiveContext, provider: any ShowContentProvider
    ) -> String? {
        let fullZoom = state.stageInput == .full && Self.stageZoomRef(state: state, provider: provider) != nil
        guard let sequence = live.sequence, let index = live.index, state.live != nil else {
            switch block {
            case .title:
                return state.pinnedInput.map { Self.inputLabel($0.id) }
            case .clock:
                return dynamic(Self.stageClockTag)
            case .next:
                guard !fullZoom, let selected = state.selected, let title = provider.sequence(for: selected)?.title
                else { return nil }
                return Self.upNext(title)
            default:
                return nil
            }
        }
        let entry = sequence.slides[index]
        switch block {
        case .title:
            var title = sequence.title
            if let label = entry.groupLabel {
                title += " · " + label.displayName
            }
            if let input = state.pinnedInput {
                title = Self.inputLabel(input.id) + " · " + title
            }
            return title
        case .clock:
            return dynamic(Self.stageClockTag)
        case .next:
            return fullZoom ? nil : upcomingText(sequence: sequence, index: index, provider: provider)
        case .notes:
            return fullZoom ? nil : dynamic(entry.slide.notes)
        case .countdown, .clip, .current:
            return nil
        }
    }

    static func stageRegion(_ block: StageDisplayOptions.Block) -> StageLayout.Region? {
        switch block {
        case .title: return .title
        case .clock: return .clock
        case .next: return .next
        case .notes: return .notes
        case .countdown, .clip, .current: return nil
        }
    }

    /// Nhân cỡ chữ của mục chữ (ô lớn tự lấy cỡ theo chiều cao khung, cỡ riêng của khối nhân thêm).
    static func scaledText(_ item: RenderItem, by scale: Double) -> RenderItem {
        guard scale != 1, case .text(var block, let frame) = item else {
            return item
        }
        block.style.fontSize *= scale
        return .text(block, frame: frame)
    }
}

extension Double {
    /// Chia an toàn: 0 hay không phải số thì 1.
    fileprivate var nonZero: Double {
        isFinite && self != 0 ? self : 1
    }
}
