import AgentLink
import CoreModel
import Foundation

/// Công cụ trình chiếu của Kết nối Claude (TY.1 PR 2): tình trạng, đưa lên Xem trước, lên Màn LED, sang trang.
///
/// Đi cùng đường với phím bấm (``AppEnvironment/send(_:)`` và ``AppEnvironment/perform(_:origin:)``), nên Khoá, Tập
/// dượt, Đóng băng áp y như bấm tay. Xem trước chỉ đổi nguồn đang xem (`ShowCommand.selectItem`), Màn LED không đổi.
/// Quyền "Lên Màn LED" do phiên kiểm trước khi tới đây (tắt sẵn).
@MainActor
enum AgentShowTools {
    /// Bản dịch Kinh Thánh khi chưa chọn bản mặc định.
    static let fallbackTranslation = "vi1925"

    /// Nội dung Claude vừa đưa lên Xem trước. `go_live` chỉ đưa lên Màn LED đúng nội dung này: người trực đổi Xem
    /// trước sau đó (chọn bài khác, bấm thẻ) thì Claude không đẩy nhầm thứ người trực đang xem thử lên cho hội chúng (K18).
    private(set) static var lastPreview: LiveSource?

    static func run(_ call: AgentCall, environment: AppEnvironment) -> AgentToolOutcome {
        guard environment.show != nil else { return .ignored("unavailable", "Thư viện chưa mở.") }
        switch call {
        case .getStatus:
            return status(environment)
        case .preview(let target):
            return preview(target, environment: environment)
        case .goLive(let slideIndex):
            return goLive(slideIndex, environment: environment)
        case .nextSlide:
            return action(.next, done: String(localized: "Đã sang trang kế."), environment: environment)
        case .previousSlide:
            return action(.previous, done: String(localized: "Đã lùi một trang."), environment: environment)
        default:
            return .ignored("unavailable", String(localized: "Việc này thuộc thư viện."))
        }
    }

    // MARK: - Tình trạng

    private static func status(_ environment: AppEnvironment) -> AgentToolOutcome {
        guard let state = environment.show?.state else {
            return .ignored("unavailable", String(localized: "Thư viện chưa mở."))
        }
        var object: [String: AgentJSON] = [
            "locked": .bool(state.isLocked), "rehearsal": .bool(state.isRehearsal),
            "showingOnLED": .bool(environment.isShowingOnProgram),
        ]
        if let plan = environment.activePlan {
            object["plan"] = [
                "id": .string(plan.id.uuidString), "title": .string(plan.title), "date": .string(plan.date),
            ]
        }
        if let live = state.live {
            object["live"] = describe(live.source, slideIndex: live.slideIndex, environment: environment)
        }
        if let selected = state.selected {
            object["preview"] = describe(selected, slideIndex: nil, environment: environment)
        }
        var text =
            state.isLocked ? String(localized: "Đang Khoá trình chiếu.") : String(localized: "Trình chiếu đang mở.")
        if let title = object["live"]?["title"]?.stringValue { text += UIText.s(" Trên Màn LED: %@.", "\(title)") }
        if let title = object["preview"]?["title"]?.stringValue { text += UIText.s(" Đang xem trước: %@.", "\(title)") }
        return .done(text, .object(object))
    }

    private static func describe(_ source: LiveSource, slideIndex: Int?, environment: AppEnvironment) -> AgentJSON {
        let sequence = environment.sequence(for: source)
        var object: [String: AgentJSON] = ["title": .string(sequence?.title ?? "Không rõ")]
        if let count = sequence?.slides.count { object["slides"] = .integer(Int64(count)) }
        if let slideIndex { object["slideIndex"] = .integer(Int64(slideIndex)) }
        return .object(object)
    }

    // MARK: - Xem trước, lên màn

    static func source(for target: AgentPreviewTarget, environment: AppEnvironment) -> LiveSource? {
        switch target {
        case .planItem(let planID, let itemID):
            return .planItem(planID: planID, itemID: itemID)
        case .song(let id):
            return .presentation(id: id, arrangementID: nil)
        case .scripture(let reference, let translation):
            let code = translation ?? environment.settings.value.defaultTranslation ?? fallbackTranslation
            return .scripture(translation: code, reference: reference)
        case .media(let id):
            return .media(MediaID(id))
        }
    }

    private static func preview(_ target: AgentPreviewTarget, environment: AppEnvironment) -> AgentToolOutcome {
        if case .planItem(let planID, _) = target, environment.activePlan?.id != planID {
            return .ignored(
                "not-found", String(localized: "Chương trình này chưa mở trên máy. Bạn mở chương trình trước."))
        }
        guard let source = source(for: target, environment: environment),
            let sequence = environment.sequence(for: source), !sequence.slides.isEmpty
        else {
            return .ignored(
                "not-found", String(localized: "Không tìm thấy nội dung này, hoặc nó chưa có trang chiếu được."))
        }
        guard environment.send(.selectItem(source)) == .applied else { return refused(environment) }
        lastPreview = source
        return .done(
            UIText.s(
                "Đã đưa \"%@\" lên Xem trước (%@ trang). Màn LED không đổi.", "\(sequence.title)",
                "\(sequence.slides.count)"),
            ["title": .string(sequence.title), "slides": .integer(Int64(sequence.slides.count))])
    }

    private static func goLive(_ slideIndex: Int, environment: AppEnvironment) -> AgentToolOutcome {
        guard let source = environment.show?.state.selected,
            let sequence = environment.sequence(for: source)
        else {
            return .ignored(
                "unavailable", String(localized: "Chưa có gì trên Xem trước. Bạn đưa nội dung lên Xem trước trước."))
        }
        guard source == lastPreview else {
            return .ignored(
                "preview-changed",
                String(
                    localized:
                        "Xem trước đang là nội dung người trực chọn, không phải nội dung Claude vừa đưa lên. Gọi preview trước rồi mới lên Màn LED."
                ))
        }
        guard sequence.slides.indices.contains(slideIndex), sequence.slides[slideIndex].slide.enabled else {
            return .ignored("bad-arguments", UIText.s("Trang %@ không có hoặc đang tắt.", "\(slideIndex + 1)"))
        }
        guard environment.send(.goLive(source, slideIndex: slideIndex)) == .applied else { return refused(environment) }
        return .done(UIText.s("Đã lên Màn LED trang %@ của \"%@\".", "\(slideIndex + 1)", "\(sequence.title)"))
    }

    private static func action(_ action: ControlAction, done: String, environment: AppEnvironment)
        -> AgentToolOutcome
    {
        switch environment.perform(action, origin: .agent) {
        case .applied: return .done(done)
        case .ignored(let reason):
            return reason == "locked"
                ? .ignored("locked", AgentLinkText.locked)
                : .ignored(reason, String(localized: "Không làm được lúc này."))
        }
    }

    private static func refused(_ environment: AppEnvironment) -> AgentToolOutcome {
        environment.show?.state.isLocked == true
            ? .ignored("locked", AgentLinkText.locked)
            : .ignored("unavailable", String(localized: "Hệ thống không nhận lệnh này lúc này."))
    }
}
