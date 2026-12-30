import CoreModel
import Foundation
import LibraryStore
import SwiftUI
import os

private let slideLog = Logger(.lib, "SlideAttach")

/// Lời báo sau khi gắn vào trang (T1.29), hiện ở đáy lưới trang vài giây, có nút Hoàn tác khi hoàn tác được.
struct SlideAttachNotice: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var canUndo: Bool
    /// Lời báo của Cảnh đi kèm (T1.31): "Hoàn tác" trả Cảnh đi kèm cũ, không đụng lần sửa trang trước đó.
    var undoesAttachedLook = false
    /// Thứ vừa gắn đang trên màn: hiện nút "Đổi Cảnh ngay" cho Cảnh này.
    var applyLookID: UUID?
}

/// Gắn thẻ media, Cảnh, Cảnh đèn vào một trang từ màn Trực tiếp (T1.29, đặc tả mục 4): thả lên thẻ trang, hoặc chuột
/// phải thẻ › "Gắn vào trang đang chiếu", "Gắn vào trang kế". Đường lưu theo ``DraftPolicy`` và ``LiveEditImpact``: bài
/// đang mở ở Soạn thảo thì sửa trong phiên soạn; đã có bản nháp thì sửa bản nháp; thay đổi làm đổi hình đang chiếu ở
/// chế độ nháp thì giữ ở bản nháp; còn lại lưu thư viện, `⌘Z` hoàn tác.
extension AppEnvironment {
    /// Một trang đích: bài và trang trong bài, nhãn để ghi trên menu và lời báo.
    struct SlideAttachTarget: Equatable {
        var presentationID: UUID
        var slideID: UUID
        var label: String
    }

    /// Trang thứ `index` của `sequence`, nếu là trang của bài hát hay bộ trình chiếu (Kinh Thánh, media: `nil`).
    func slideAttachTarget(_ sequence: SlideSequence, index: Int) -> SlideAttachTarget? {
        guard sequence.slides.indices.contains(index), let presentationID = sequence.slides[index].presentationID,
            library?.presentations[presentationID] != nil
        else { return nil }
        let card = cards(for: sequence).first { $0.index == index }
        let number = String(format: "%02d", index + 1)
        let label = card.map { $0.label.isEmpty ? number : "\(number) · \($0.label)" } ?? number
        return SlideAttachTarget(presentationID: presentationID, slideID: sequence.slides[index].slide.id, label: label)
    }

    /// Trang đang chiếu và trang kế của nó (trang bật kế tiếp), khi đang chiếu một bài hát hay bộ trình chiếu.
    var liveSlideTargets: (current: SlideAttachTarget?, next: SlideAttachTarget?) {
        guard let live = show?.state.live, let sequence = sequence(for: live.source),
            let index = sequence.index(of: live)
        else { return (nil, nil) }
        let next = sequence.slides.indices.first { $0 > index && sequence.slides[$0].slide.enabled }
        return (slideAttachTarget(sequence, index: index), next.flatMap { slideAttachTarget(sequence, index: $0) })
    }

    /// Thứ gắn lên trang từ một mã kéo (`⌥` khi thả thẻ Nền: hành động ghim nền). Thẻ Clip, Nguồn vào, dòng thư viện:
    /// `nil`.
    func slideAttachment(fromDrag payload: String, holdsOption: Bool) -> SlideAttachment? {
        guard let attachment = itemAttachment(fromDrag: payload) else { return nil }
        return slideAttachment(attachment, holdsOption: holdsOption)
    }

    func slideAttachment(_ attachment: ItemActionsEditing.Attachment, holdsOption: Bool) -> SlideAttachment {
        var kind = MediaKind.image
        if case .layerMedia(_, let id) = attachment, let info = library?.media[id] {
            kind = info.kind
        }
        return SlideAttachment.from(attachment, mediaKind: kind, holdsOption: holdsOption)
    }

    /// Dòng gợi ý dưới con trỏ khi kéo thẻ lên trang; `nil` là trang không nhận (đang Khoá, thẻ không gắn được).
    func slideDropHint(_ sequence: SlideSequence, index: Int, payload: String, holdsOption: Bool) -> String? {
        guard !isShowLocked, slideAttachTarget(sequence, index: index) != nil,
            let attachment = slideAttachment(fromDrag: payload, holdsOption: holdsOption)
        else { return nil }
        return Self.slideAttachTitle(attachment)
    }

    /// Thả thẻ lên trang thứ `index`.
    @discardableResult
    func dropOnSlide(_ sequence: SlideSequence, index: Int, payload: String, holdsOption: Bool) -> Bool {
        guard let target = slideAttachTarget(sequence, index: index),
            let attachment = slideAttachment(fromDrag: payload, holdsOption: holdsOption)
        else { return false }
        return attachToSlide(attachment, target: target)
    }

    /// Gắn vào trang `target`. Đang Khoá: bị chặn, nút khoá rung như khi sửa mục.
    ///
    /// Thả thẻ là lệnh chủ ý một bước nên lưu và đổi màn ngay (Phuoc 2026-12-30 "Bây giờ lại không gán nền vào slide
    /// bằng kéo thả được", "Cho kéo thả, cho gỡ ra"): trước đây ở chế độ nháp, thả nền lên trang đang chiếu chỉ vào bản
    /// nháp, và từ đó mọi lần thả lên bài đó đều vào nháp, lưới và LED không đổi.
    @discardableResult
    func attachToSlide(_ attachment: SlideAttachment, target: SlideAttachTarget) -> Bool {
        guard let content else { return false }
        let lights = lighting.sceneDirectory
        return editSlide(
            target, actionName: String(localized: "Gắn vào trang"), verb: String(localized: "gắn"), appliesNow: true,
            changesScreen: attachment.isOwnBackground
        ) { slide in
            SlideAttachEditing.attach(attachment, to: &slide, lights: lights, provider: content)
        }
    }

    /// Gỡ nền riêng của trang. Lệnh chủ ý một bước nên trang đang chiếu cũng đổi màn ngay, không giữ ở bản nháp như
    /// khi gõ dở (Phuoc 2026-12-29: "chưa có gỡ nền riêng được", vì trước đây gỡ ở trang đang chiếu chỉ vào nháp).
    @discardableResult
    func detachSlideBackground(_ target: SlideAttachTarget) -> Bool {
        editSlide(
            target, actionName: String(localized: "Gỡ nền riêng"), verb: String(localized: "gỡ"), appliesNow: true
        ) {
            SlideAttachEditing.detachBackground(from: &$0)
        }
    }

    /// Lệnh ⌘K "Gỡ nền riêng của trang đang chiếu". Không chiếu trang nào của bài, hay trang không có nền riêng: báo ở
    /// đáy lưới trang, không làm gì.
    func detachLiveSlideBackground() {
        guard let target = liveSlideTargets.current, let library,
            let presentation = library.presentations[target.presentationID],
            let slide = presentation.groups.lazy.flatMap(\.slides).first(where: { $0.id == target.slideID }),
            slide.background.kind != .none
        else {
            slideAttachNotice = SlideAttachNotice(
                text: String(localized: "Trang đang chiếu không có nền riêng để gỡ"), canUndo: false)
            return
        }
        detachSlideBackground(target)
    }

    /// Gỡ hành động thứ `index` của trang.
    func detachSlideAction(_ target: SlideAttachTarget, at index: Int) {
        editSlide(target, actionName: String(localized: "Gỡ hành động của trang"), verb: String(localized: "gỡ")) {
            SlideAttachEditing.detach(actionAt: index, from: &$0)
        }
    }

    /// Sửa một trang theo đường ``DraftPolicy``. `false` khi không đổi gì hoặc bị chặn.
    @discardableResult
    private func editSlide(
        _ target: SlideAttachTarget, actionName: String, verb: String, appliesNow: Bool = false,
        changesScreen: Bool = true, _ body: @escaping (inout Slide) -> Bool
    ) -> Bool {
        editPresentationFromLive(
            target, actionName: actionName, verb: verb, appliesNow: appliesNow, changesScreen: changesScreen
        ) {
            SlideAttachEditing.edit(slide: target.slideID, in: &$0, body)
        }
    }

    /// Sửa bài chứa trang `target` theo đường ``DraftPolicy`` (chung cho sửa trang và gán đoạn). `false` khi không
    /// đổi gì hoặc bị chặn.
    @discardableResult
    func editPresentationFromLive(
        _ target: SlideAttachTarget, actionName: String, verb: String, appliesNow: Bool = false,
        changesScreen: Bool = true, notice: ((SlideEditOutcome) -> String?)? = nil,
        _ edit: @escaping (inout Presentation) -> Bool
    ) -> Bool {
        guard !isShowLocked else {
            lockFeedback.noteBlocked()
            return false
        }
        guard let library, let show else { return false }
        // Bài đang mở ở Soạn thảo: sửa trong phiên soạn (một bước hoàn tác ở đó), theo luật nháp của trình soạn.
        if let editor = presentationEditing.editor, editor.document.id == target.presentationID {
            var probe = editor.document
            guard edit(&probe), probe != editor.document else { return false }
            editor.apply({ _ = edit(&$0) }, actionName: actionName)
            slideAttachNotice = SlideAttachNotice(text: UIText.s("Đã %@ trong Soạn thảo", "\(verb)"), canUndo: false)
            return true
        }
        guard let current = library.presentations[target.presentationID], let content else { return false }
        var changed = current
        guard edit(&changed), changed != current else { return false }
        let drafts = DraftStore(libraryURL: library.root, log: OSLogSink())
        let isOnAir = show.state.presentationsOnAir(provider: content).contains(target.presentationID)
        let route = DraftPolicy.route(
            mode: presentationEditing.holdsLive ? .manualApply : .immediate, isOnAir: isOnAir,
            hasDraft: drafts.draftIDs().contains(target.presentationID),
            changesLiveOutput: LiveEditImpact.changesLiveOutput(old: current, new: changed, state: show.state),
            appliesNow: appliesNow)
        do {
            let outcome = try library.applySlideEdit(
                presentationID: target.presentationID, route: route, drafts: drafts, edit: edit)
            // Bước hoàn tác gần nhất là sửa trang: các hoàn tác xoá trước đó thôi.
            presentationUndo = nil
            templateUndo = nil
            planUndo = nil
            playlistUndo = nil
            mediaRoleUndo = nil
            mediaDeleteUndo = nil
            slideEditUndo = outcome
            slideAttachNotice = SlideAttachNotice(
                text: notice?(outcome)
                    ?? Self.slideEditNotice(
                        outcome, target: target, verb: verb, isLive: isLiveSlide(target), appliesNow: appliesNow,
                        changesScreen: changesScreen),
                canUndo: true)
            return true
        } catch {
            slideLog.error("Không sửa được trang: \(String(describing: error), privacy: .public)")
            if case .draftWriteFailed = error {
                slideAttachNotice = SlideAttachNotice(
                    text: String(localized: "Chưa ghi được bản nháp, trang chưa đổi"), canUndo: false)
            }
            return false
        }
    }

    private func isLiveSlide(_ target: SlideAttachTarget) -> Bool {
        show?.state.live?.slideID == target.slideID
    }

    /// `⌘Z` ngay sau khi gắn, gỡ ở trang. Bài đã đổi từ chỗ khác thì không hoàn tác (không ghi đè).
    func undoSlideAttach() -> Bool {
        guard let outcome = slideEditUndo, let library else { return false }
        slideEditUndo = nil
        slideAttachNotice = nil
        do {
            try library.undoSlideEdit(outcome, drafts: DraftStore(libraryURL: library.root, log: OSLogSink()))
            return true
        } catch {
            slideLog.error(
                "Không hoàn tác được sửa trang: \(String(describing: error), privacy: .public)")
            if case .changedElsewhere = error {
                slideAttachNotice = SlideAttachNotice(
                    text: String(localized: "Bài vừa đổi ở chỗ khác nên Hệ thống không hoàn tác"), canUndo: false)
            }
            return true
        }
    }

    /// Mục "Hành động của trang", "Gỡ nền riêng", "Mở trong Soạn thảo" trên thẻ trang (chuột phải).
    func slideCardMenu(_ sequence: SlideSequence, index: Int) -> [SlideCardMenuEntry] {
        guard let target = slideAttachTarget(sequence, index: index) else { return [] }
        let slide = sequence.slides[index].slide
        var entries: [SlideCardMenuEntry] = []
        let locked = isShowLocked
        if let section = sectionMenu(target, current: sequence.slides[index].groupLabel, locked: locked) {
            entries.append(section)
        }
        if slide.background.kind != .none {
            var detach: (@MainActor () -> Void)?
            if !locked {
                detach = { [weak self] in
                    self?.detachSlideBackground(target)
                }
            }
            entries.append(SlideCardMenuEntry(title: String(localized: "Gỡ nền riêng"), action: detach))
        }
        if !slide.actions.isEmpty {
            var children: [SlideCardMenuEntry] = []
            for (offset, action) in slide.actions.enumerated() {
                var detach: (@MainActor () -> Void)?
                if !locked {
                    detach = { [weak self] in
                        self?.detachSlideAction(target, at: offset)
                    }
                }
                children.append(
                    SlideCardMenuEntry(title: String(localized: "Gỡ: ") + slideActionTitle(action), action: detach))
            }
            entries.append(
                SlideCardMenuEntry(title: String(localized: "Hành động của trang"), action: nil, children: children))
        }
        let openEditor: @MainActor () -> Void = { [weak self] in
            self?.requestEdit(target.presentationID)
        }
        // T1.31: đường chuột phải cho việc kéo thẻ trang lên nút Cảnh.
        let currentLook = slide.actions.lazy.compactMap { action -> UUID? in
            if case .setLook(.program, let lookID) = action { return lookID }
            return nil
        }.first
        var looks: [SlideCardMenuEntry] = []
        for look in availableLooks(for: .program) {
            var attach: (@MainActor () -> Void)?
            if !locked, look.id != currentLook {
                attach = { [weak self] in
                    self?.attachToSlide(.action(.setLook(.program, lookID: look.id)), target: target)
                }
            }
            looks.append(SlideCardMenuEntry(title: look.name, action: attach))
        }
        entries.append(
            SlideCardMenuEntry(title: String(localized: "Đổi Cảnh khi vào trang"), action: nil, children: looks))
        entries.append(SlideCardMenuEntry(title: String(localized: "Mở trong Soạn thảo"), action: openEditor))
        return entries
    }

    /// Mục "Đoạn ›" (chuột phải thẻ trang, Phuoc 2026-12-30): danh sách nhãn có sẵn của bài, ✓ ở đoạn hiện tại, chấm
    /// màu đoạn. Chọn một nhãn là trang này mở đầu đoạn đó tới hết đoạn cũ (``Presentation/assignSection(_:startingAt:)``).
    /// Bài không còn trong thư viện: không có mục.
    private func sectionMenu(_ target: SlideAttachTarget, current: GroupLabel?, locked: Bool) -> SlideCardMenuEntry? {
        guard let presentation = sectionSource(target.presentationID) else { return nil }
        var children: [SlideCardMenuEntry] = []
        for label in presentation.sectionChoices {
            var assign: (@MainActor () -> Void)?
            if !locked {
                assign = { [weak self] in
                    self?.assignSection(label, target: target)
                }
            }
            children.append(
                SlideCardMenuEntry(
                    title: label.displayName, action: assign,
                    isChecked: current.map { $0.isSameSection(as: label) } ?? false,
                    dot: SlideCard.sectionColor(label.kind, number: label.number),
                    separatorBefore: label == GroupLabel(kind: .chorus)))
        }
        children.append(
            SlideCardMenuEntry(
                title: String(localized: "Áp từ trang này đến hết đoạn"), action: nil, isCaption: true,
                separatorBefore: true))
        return SlideCardMenuEntry(title: String(localized: "Đoạn"), action: nil, children: children)
    }

    /// Bản bài để dựng danh sách đoạn: phiên soạn đang mở bài, bản nháp, không thì bản thư viện.
    private func sectionSource(_ presentationID: UUID) -> Presentation? {
        if let editor = presentationEditing.editor, editor.document.id == presentationID {
            return editor.document
        }
        guard let library, let stored = library.presentations[presentationID] else { return nil }
        return DraftStore(libraryURL: library.root, log: OSLogSink()).load(presentationID)?.presentation ?? stored
    }

    /// Cho trang `target` mở đầu đoạn `label`. Hình trên màn không đổi (chỉ đổi cách chia đoạn), nên lưu thẳng thư viện
    /// khi được; `⌘Z` hoàn tác.
    @discardableResult
    func assignSection(_ label: GroupLabel, target: SlideAttachTarget) -> Bool {
        let name = label.displayName
        let number = target.label.components(separatedBy: " · ").first ?? target.label
        let notice: (SlideEditOutcome) -> String? = { outcome in
            outcome.destination == .library ? UIText.s("Trang %@ mở đầu đoạn %@", "\(number)", "\(name)") : nil
        }
        return editPresentationFromLive(
            target, actionName: String(localized: "Đổi đoạn"), verb: String(localized: "đổi đoạn"),
            changesScreen: false, notice: notice
        ) {
            $0.assignSection(label, startingAt: target.slideID)
        }
    }

    /// Câu một hành động của trang trong menu gỡ.
    private func slideActionTitle(_ action: SlideAction) -> String {
        func name(_ id: MediaID?) -> String {
            id.flatMap { library?.media[$0]?.originalName } ?? String(localized: "media đã xoá")
        }
        switch action {
        case .setLayerMedia(.background, let id): return UIText.s("ghim nền %@", "\(name(id))")
        case .setLayerMedia(.overlay, let id): return UIText.s("lớp phủ %@", "\(name(id))")
        case .setLayerMedia(_, let id): return UIText.s("lớp %@", "\(name(id))")
        case .playAudio(let id, _): return UIText.s("phát nhạc %@", "\(name(id))")
        case .setLook(_, let lookID):
            return UIText.s("Cảnh %@", "\(lookForDisplay(lookID)?.name ?? String(localized: "đã xoá"))")
        case .runLightScene(let id, _):
            return UIText.s("Cảnh đèn %@", "\(lighting.sceneDirectory.scene(id)?.name ?? String(localized: "đã xoá"))")
        // G9: các hành động khác đọc bằng câu như dấu trên thẻ trang, không in mã Swift ("autoAdvance(after: 8.0…)").
        default: return SlideActionText.line(action, environment: self).text
        }
    }

    /// Dòng gợi ý khi kéo, theo thứ sẽ gắn.
    static func slideAttachTitle(_ attachment: SlideAttachment) -> String {
        switch attachment {
        case .ownBackground: return String(localized: "Nền riêng của trang")
        case .action(.setLayerMedia(.background, _)): return String(localized: "Hành động: ghim nền")
        case .action(.setLayerMedia(.overlay, _)): return String(localized: "Hành động: lớp phủ")
        case .action(.playAudio): return String(localized: "Hành động: phát nhạc")
        case .action(.setLook): return String(localized: "Hành động: đổi Cảnh")
        case .action(.runLightScene): return String(localized: "Hành động: Cảnh đèn")
        case .action: return String(localized: "Hành động của trang")
        }
    }

    /// Lời báo theo đường đã đi (bảng mục 4.2 của đặc tả).
    /// - Parameter changesScreen: thay đổi đổi hình của trang (nền riêng); `false` là hành động theo trang, chỉ chạy từ
    ///   lần trang lên màn kế tiếp.
    static func slideEditNotice(
        _ outcome: SlideEditOutcome, target: SlideAttachTarget, verb: String, isLive: Bool, appliesNow: Bool = false,
        changesScreen: Bool = true
    ) -> String {
        switch outcome.destination {
        case .draft where appliesNow:
            return String(localized: "Bài đang có bản nháp: đã gỡ trong bản nháp. Mở Soạn thảo để Áp dụng")
        case .library where appliesNow && isLive && changesScreen && verb == "gắn":
            return UIText.s("Đã gắn nền riêng vào trang %@, màn đổi ngay", "\(target.label)")
        case .library where appliesNow && isLive && changesScreen:
            return UIText.s("Đã gỡ nền riêng ở trang %@, màn về nền mẫu", "\(target.label)")
        case .draft:
            return isLive
                ? String(localized: "Trang đang trên màn: đã giữ ở bản nháp")
                : UIText.s("Đã %@ vào bản nháp. Mở Soạn thảo để Áp dụng", "\(verb)")
        case .library:
            let base =
                verb == "gắn"
                ? UIText.s("Đã gắn vào trang %@", "\(target.label)")
                : UIText.s("Đã %@ ở trang %@", "\(verb)", "\(target.label)")
            return isLive ? base + ". Chạy từ lần trang lên màn kế tiếp" : base
        }
    }
}

/// Chuột phải thẻ media, thẻ Cảnh, nút Cảnh đèn › "Gắn vào trang đang chiếu: ‹nhãn›", "Gắn vào trang kế: ‹nhãn›"
/// (T1.29). Thẻ Nền có mục con "Làm nền riêng" và "Ghim nền từ trang này". Không chiếu bài hát hay bộ trình chiếu, hoặc
/// thẻ không gắn được (Clip): không hiện.
struct AttachToSlideMenuItems: View {
    let attachment: ItemActionsEditing.Attachment?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let targets = environment.liveSlideTargets
        if let attachment, targets.current != nil || targets.next != nil {
            if let current = targets.current {
                entry(UIText.s("Gắn vào trang đang chiếu: %@", "\(current.label)"), attachment, current)
            }
            if let next = targets.next {
                entry(UIText.s("Gắn vào trang kế: %@", "\(next.label)"), attachment, next)
            }
            Divider()
        }
    }

    @ViewBuilder
    private func entry(
        _ title: String, _ attachment: ItemActionsEditing.Attachment, _ target: AppEnvironment.SlideAttachTarget
    ) -> some View {
        if case .layerMedia(.background, _) = attachment {
            Menu(title) {
                Button("Làm nền riêng") {
                    environment.attachToSlide(
                        environment.slideAttachment(attachment, holdsOption: false), target: target)
                }
                Button("Ghim nền từ trang này") {
                    environment.attachToSlide(
                        environment.slideAttachment(attachment, holdsOption: true), target: target)
                }
            }
            .disabled(environment.isShowLocked)
        } else {
            Button(title) {
                environment.attachToSlide(environment.slideAttachment(attachment, holdsOption: false), target: target)
            }
            .disabled(environment.isShowLocked)
        }
    }
}

/// Lời báo ở đáy lưới trang sau khi gắn (T1.29), tự ẩn sau 6 giây. Khung Thư viện trong trình soạn dùng lại cho Cảnh đi
/// kèm (T1.31), nút xuống dòng dưới vì khung hẹp (`stacked`).
struct SlideAttachNoticeBar: View {
    let notice: SlideAttachNotice
    var stacked = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let layout =
            stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text(verbatim: notice.text).font(Typography.control).foregroundStyle(Palette.text)
                .lineLimit(stacked ? 4 : 2)
            HStack(spacing: 10) {
                if let lookID = notice.applyLookID {
                    Button("Đổi Cảnh ngay") { environment.applyNoticeLook(lookID) }
                        .buttonStyle(ControlButtonStyle(kind: .standard, small: true))
                        .help(Text("Màn LED đổi sang Cảnh này ngay bây giờ"))
                }
                if notice.canUndo {
                    Button("Hoàn tác") {
                        _ = notice.undoesAttachedLook ? environment.undoAttachedLook() : environment.undoSlideAttach()
                    }
                    .buttonStyle(.link)
                    .help(Text("Hoàn tác (⌘Z)"))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.lineStrong, lineWidth: 1))
        .padding(.bottom, 12)
        .task(id: notice.id) {
            try? await Task.sleep(for: .seconds(6))
            if environment.slideAttachNotice?.id == notice.id {
                environment.slideAttachNotice = nil
            }
        }
    }
}
