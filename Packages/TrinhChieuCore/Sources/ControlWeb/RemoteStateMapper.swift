import CoreModel
import Foundation

/// Chép `ShowState` và chuỗi trang đang lên thành đầu vào của remote (giai đoạn 5, X3). Thuần, chạy trên luồng chính
/// của ứng dụng mỗi lần gộp (100 ms) nên chỉ làm việc rẻ: đọc cờ, cắt chữ. Phần ứng dụng mới biết (tên lớp, tên bài
/// nhạc, ô Bảng bấm nhanh đang sáng, Cảnh) đưa vào qua ``Names``.
public enum RemoteStateMapper {
    /// Tên do ứng dụng tra từ thư viện; không bao giờ là đường dẫn tệp.
    public struct Names: Sendable, Hashable {
        public var itemTitle: String?
        public var layers: [LayerKind: String]
        public var audio: String?
        public var timerLabels: [Int: String]
        public var activeQuickSlots: [Int]
        public var look: Int?
        public var warnings: Int

        public init(
            itemTitle: String? = nil, layers: [LayerKind: String] = [:], audio: String? = nil,
            timerLabels: [Int: String] = [:], activeQuickSlots: [Int] = [], look: Int? = nil, warnings: Int = 0
        ) {
            self.itemTitle = itemTitle
            self.layers = layers
            self.audio = audio
            self.timerLabels = timerLabels
            self.activeQuickSlots = activeQuickSlots
            self.look = look
            self.warnings = warnings
        }
    }

    /// Đầu vào `state`. `sequence` là chuỗi trang của nguồn đang lên (`nil` khi không có gì trên màn).
    public static func input(state: ShowState, sequence: SlideSequence?, names: Names, now: Date) -> RemoteStateInput {
        var input = RemoteStateInput(
            itemTitle: names.itemTitle ?? sequence?.title, layers: names.layers, frozen: state.isFrozen,
            locked: state.isLocked, rehearsal: state.isRehearsal,
            activeQuickSlots: names.activeQuickSlots, look: names.look, warnings: names.warnings)
        if let live = state.live {
            if case .planItem(_, let itemID) = live.source {
                input.itemID = itemID
            }
            if let sequence {
                let index = sequence.slides.firstIndex { $0.slide.id == live.slideID } ?? live.slideIndex
                if sequence.slides.indices.contains(index) {
                    input.slideIndex = index
                    input.slideText = plainText(of: sequence.slides[index].slide)
                    let next = sequence.slides.indices.first { $0 > index && sequence.slides[$0].slide.enabled }
                    input.nextText = next.map { plainText(of: sequence.slides[$0].slide) }
                }
                input.slideCount = sequence.slides.count
            }
        }
        if let audio = state.audio {
            input.audio = RemoteAudio(name: names.audio ?? "", paused: audio.isPaused)
        }
        input.timers = state.timers.keys.sorted().compactMap { slot in
            guard let timer = state.timers[slot] else {
                return nil
            }
            let label = names.timerLabels[slot] ?? UIText.s("Đồng hồ %@", "\(slot)")
            // Chỉ đồng hồ đếm ngược đang chạy có giờ đích; trang tự đếm tới đó (không đẩy mỗi giây). Đang dừng thì gửi
            // giây còn lại (không đổi): tính `dueAt` từ `now` khi dừng làm gói đổi mỗi lần dựng (D8).
            guard timer.countsDown else {
                return RemoteTimer(slot: slot, label: label, dueAt: nil, running: timer.isRunning)
            }
            let left = timer.value(at: now)
            if timer.isRunning {
                return RemoteTimer(slot: slot, label: label, dueAt: now.addingTimeInterval(left), running: true)
            }
            let remaining = left.isFinite ? (left * 10).rounded() / 10 : 0
            return RemoteTimer(slot: slot, label: label, dueAt: nil, running: false, remaining: remaining)
        }
        if let auto = state.autoAdvance {
            input.autoAdvancePaused = auto.isPausedByUser
        }
        input.ledCountdown = state.ledCountdown?.slot
        input.zoomRibbon = state.zoomRibbon
        return input
    }

    /// Trang của mục đang lên cho gói `content`: nhãn đoạn và đầu trang.
    public static func slides(_ sequence: SlideSequence?) -> [RemoteSlidePreview] {
        guard let sequence else {
            return []
        }
        return sequence.slides.prefix(RemoteStateBuilder.listLimit).map { item in
            let text = plainText(of: item.slide).replacingOccurrences(of: "\n", with: " / ")
            return RemoteSlidePreview(
                label: item.groupLabel?.displayName ?? "",
                preview: String(text.prefix(RemoteStateBuilder.previewLength)))
        }
    }

    /// Chữ của mọi phần tử chữ trên trang (``Slide/plainText``, chung với trang hội chúng).
    public static func plainText(of slide: Slide) -> String {
        slide.plainText
    }
}
