import CoreModel
import Foundation

/// Bản nháp của hộp thoại "Tạo Vòng trước giờ nhóm" (TD.6 PR 2): media chọn sẵn khi mở.
struct PreServiceLoopDraft: Identifiable, Equatable {
    let id = UUID()
    var media: [MediaID]
}

/// Vòng trước giờ nhóm trên Mac (TD.6 PR 2, mẫu `design/live.html` trạng thái "Vòng: …", Phuoc duyệt 2026-12-02).
extension AppEnvironment {
    // MARK: - Mở hộp thoại

    /// Mở hộp thoại tạo vòng với các media `media` (ảnh, video; âm thanh bị bỏ khi dựng).
    func beginPreServiceLoop(media: [MediaID] = []) {
        preServiceLoopDraft = PreServiceLoopDraft(media: media)
    }

    /// Ảnh và video dùng được cho vòng, theo thứ tự tên.
    var loopCandidateMedia: [MediaAssetInfo] {
        libraryMedia(.image) + libraryMedia(.video)
    }

    /// Một dòng của vòng ứng với media `id`; media không còn trong thư viện vẫn giữ (trang giữ nền trang trước).
    func loopEntry(_ id: MediaID, holdSeconds: Double? = nil) -> PreServiceLoop.Entry {
        let info = library?.media[id]
        return PreServiceLoop.Entry(
            mediaID: id, kind: info?.kind ?? .image, duration: info?.duration, holdSeconds: holdSeconds)
    }

    // MARK: - Tạo

    /// Dựng vòng, lưu vào thư viện và chèn lên đầu chương trình đang mở (chưa có chương trình thì tạo mới). Trả các
    /// cảnh báo khi dựng; vòng rỗng thì không tạo gì.
    @discardableResult func createPreServiceLoop(
        title: String, entries: [PreServiceLoop.Entry], options: PreServiceLoop.Options,
        atPlannedStart: PlannedStartBehavior, now: Date = Date()
    ) -> [PreServiceLoop.BuildWarning] {
        guard let library else { return [.empty] }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? Self.defaultLoopTitle(now: now) : trimmed
        let canvas = outputCanvas(for: .program) ?? .fullHD
        let built = PreServiceLoop.build(title: name, entries: entries, options: options, canvas: canvas, at: now)
        guard !built.warnings.contains(.empty) else { return built.warnings }
        library.save(built.presentation)
        let item = ServicePlanItem.presentation(
            PlanPresentationItem(presentationID: built.presentation.id, atPlannedStart: atPlannedStart))
        insertIntoPlan([item], at: 0)
        planEditing.selectedItemID = item.id
        return built.warnings
    }

    static func defaultLoopTitle(now: Date) -> String {
        let day = Calendar.current.dateComponents([.day, .month], from: now)
        return UIText.s("Vòng trước giờ nhóm %@/%@", "\(day.day ?? 1)", "\(day.month ?? 1)")
    }

    /// Một vòng mất bao lâu (giây): ảnh theo số giây riêng hoặc chung, video theo thời lượng (không rõ thì `nil`).
    static func loopDuration(_ entries: [PreServiceLoop.Entry], secondsPerImage: Double) -> Double? {
        var total: Double = 0
        for entry in entries where entry.kind != .audio {
            if entry.kind == .video {
                guard let duration = entry.duration, duration.isFinite, duration > 0 else { return nil }
                total += duration
            } else {
                total += clampImageSeconds(entry.holdSeconds ?? secondsPerImage)
            }
        }
        return total
    }

    static func clampImageSeconds(_ value: Double) -> Double {
        let range = PreServiceLoop.imageSecondsRange
        guard value.isFinite else { return 8 }
        return min(max(value, range.lowerBound), range.upperBound)
    }

    // MARK: - Mục vòng trong chương trình

    /// Mục là vòng trước giờ nhóm (nhãn của vòng hoặc bộ trình chiếu tự lặp).
    func isPreServiceLoop(_ item: ServicePlanItem) -> Bool {
        guard case .presentation(let entry) = item,
            let presentation = library?.presentations[entry.presentationID]
        else { return false }
        return presentation.tags.contains(PreServiceLoop.tag) || PreServiceLoop.isLoop(presentation)
    }

    /// Giờ bắt đầu của chương trình đang mở.
    var activePlanStartDate: Date? {
        activePlan.flatMap { SceneResolver.plannedStart(of: $0, calendar: .current) }
    }

    /// Vòng của chương trình đang mở đang lên màn (để hiện thời gian còn lại ở đầu cột chương trình).
    var isPreServiceLoopLive: Bool {
        guard let plan = activePlan, let live = show?.state.live,
            case .planItem(let planID, let itemID) = live.source, planID == plan.id,
            let item = plan.items.first(where: { $0.id == itemID })
        else { return false }
        return isPreServiceLoop(item)
    }

    /// Lần tới giờ nhóm cần báo ở dải cảnh báo nhẹ (không chuông, Phuoc duyệt 2026-12-02); `nil` khi không có hoặc
    /// đã bấm Bỏ qua, hoặc đã sang mục kế.
    var plannedStartNotice: PlannedStartEvent? {
        guard let event = show?.state.plannedStartEvent, event.planID == activePlan?.id,
            event.outcome != .wentNext, dismissedPlannedStart != event.startAt
        else { return nil }
        return event
    }

    /// Câu của dải báo tới giờ nhóm theo kết quả.
    static func plannedStartMessage(_ event: PlannedStartEvent) -> String {
        let clock = LiveClock.shortTime(event.startAt)
        switch event.outcome {
        case .waiting:
            return UIText.s(
                """
                Đã tới giờ nhóm (%@). Vòng trước giờ nhóm vẫn chạy, màn LED chưa đổi. Bấm mục kế khi bạn \
                sẵn sàng.
                """, "\(clock)")
        case .stopped:
            return UIText.s("Đã tới giờ nhóm (%@). Vòng đã dừng ở trang đang chiếu, nhạc mờ dần.", "\(clock)")
        case .deferred:
            return UIText.s("Đã tới giờ nhóm (%@). Đang Đóng băng: bỏ Đóng băng thì sang mục kế.", "\(clock)")
        case .expired:
            return UIText.s("Đã tới giờ nhóm (%@) lúc đang Đóng băng quá lâu nên không tự sang mục kế.", "\(clock)")
        case .missed:
            return UIText.s("Đã qua giờ nhóm (%@) khi máy ngủ. Không có gì tự đổi trên màn LED.", "\(clock)")
        case .noNextItem:
            return UIText.s("Đã tới giờ nhóm (%@) nhưng chương trình không còn mục kế để chiếu.", "\(clock)")
        case .wentNext:
            return UIText.s("Đã tới giờ nhóm (%@): đã sang mục kế.", "\(clock)")
        }
    }

    /// "Sang mục kế" ở dải báo: lên trang bật đầu tiên của mục chiếu được kế tiếp sau mục đang chiếu.
    @discardableResult func goToNextPlanItem() -> Bool {
        guard let plan = activePlan, let live = show?.state.live,
            case .planItem(let planID, let itemID) = live.source, planID == plan.id,
            let position = plan.items.firstIndex(where: { $0.id == itemID })
        else { return false }
        for item in plan.items[(position + 1)...] where item.isLiveable {
            let source = LiveSource.planItem(planID: plan.id, itemID: item.id)
            guard let sequence = sequence(for: source), let first = SlideCards.firstEnabled(in: sequence) else {
                continue
            }
            planEditing.selectedItemID = item.id
            goLive(source, slideIndex: first)
            return true
        }
        return false
    }
}
