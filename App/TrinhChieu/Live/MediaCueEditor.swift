import CoreModel
import LibraryStore
import SwiftUI
import os

/// Yêu cầu mở bảng "Mốc của clip" (N3b.2). `addAt`: thêm sẵn một mốc ở giây này (nút "+ Mốc" trên dải tua).
struct MediaCueEditRequest: Identifiable, Equatable {
    let id = UUID()
    let media: MediaID
    var addAt: Double?
}

/// Chữ của mốc trên dải tua và trong bảng (mẫu `design/clip-seek.html` trạng thái `m-*`).
enum MediaCueText {
    /// "1:23", hay "còn 0:30" với mốc tính lùi.
    static func time(_ cue: MediaCue) -> String {
        switch cue.anchor {
        case .fromStart(let seconds): return ClipTransportStrip.clock(seconds)
        case .fromEnd(let seconds): return UIText.s("còn %@", ClipTransportStrip.clock(seconds))
        }
    }

    static func anchor(_ cue: MediaCue) -> String {
        if case .fromEnd = cue.anchor { return String(localized: "tính lùi") }
        return String(localized: "từ đầu")
    }

    static func systemImage(_ effect: MediaCue.Effect, broken: Bool) -> String {
        if broken { return "exclamationmark.triangle.fill" }
        switch effect {
        case .stageMessage: return "text.bubble"
        case .runMacro: return "play.circle"
        case .nextSlide: return "arrow.right"
        case .nextItem: return "chevron.right.2"
        }
    }

    /// Việc mốc làm. `macroName`: tên Thao tác nhanh, `nil` khi đã bị xoá.
    static func effect(_ effect: MediaCue.Effect, macroName: String?) -> String {
        switch effect {
        case .stageMessage(_, let hold):
            return UIText.s("Lời nhắn lên màn hình nhắc · %@ giây", "\(Int(hold.rounded()))")
        case .runMacro:
            guard let macroName else { return String(localized: "Thao tác nhanh đã bị xoá · bỏ qua") }
            return UIText.s("Thao tác nhanh “%@”", "\(macroName)")
        case .nextSlide:
            return String(localized: "Sang trang kế")
        case .nextItem:
            return String(localized: "Sang mục kế trong chương trình")
        }
    }

    /// Nhãn mặc định khi người trực chưa đặt tên.
    static func label(_ cue: MediaCue) -> String {
        let trimmed = cue.label.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { return trimmed }
        if case .stageMessage(let text, _) = cue.effect, !text.isEmpty { return text }
        return UIText.s("Mốc %@", time(cue))
    }

    /// "m:ss", "mm:ss" hay số giây; `nil` khi không đọc được.
    static func parseClock(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count) else { return nil }
        let values = parts.compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        guard values.count == parts.count, values.allSatisfy({ $0 >= 0 }) else { return nil }
        let seconds = values.count == 2 ? values[0] * 60 + values[1] : values[0]
        return seconds.isFinite && seconds <= 24 * 3600 ? seconds : nil
    }
}

extension AppEnvironment {
    /// Mốc của media `id` trong thư viện.
    func mediaCues(_ id: MediaID) -> [MediaCue] {
        library?.media[id]?.cues ?? []
    }

    /// Mốc trỏ tới Thao tác nhanh không còn.
    func isMediaCueBroken(_ cue: MediaCue) -> Bool {
        guard case .runMacro(let id) = cue.effect else { return false }
        return library?.macros[id] == nil
    }

    /// Sửa mốc được: có thư viện và không Khoá (như "Khi phát hết").
    var canEditMediaCues: Bool {
        library != nil && show?.state.isLocked != true
    }

    /// Mở bảng mốc của `id` (chỉ video).
    func editMediaCues(_ id: MediaID, addAt: Double? = nil) {
        guard library?.media[id]?.kind == .video else { return }
        mediaCueEdit = MediaCueEditRequest(media: id, addAt: addAt)
    }

    /// Nút "+ Mốc" và ⌘K: mở bảng mốc của clip đang tua, thêm sẵn mốc ở vị trí đang chạy.
    func addMediaCueAtTransport() {
        guard let info = activeTransport, info.isVideo else { return }
        editMediaCues(info.mediaID, addAt: info.position(at: .now))
    }

    /// Phím `M` (N3b, G7): như ⌘K "Thêm mốc…". `false` khi không có clip video ở dải tua, để phím đi tiếp.
    func addMediaCueByKey() -> Bool {
        guard let info = activeTransport, info.isVideo else { return false }
        editMediaCues(info.mediaID, addAt: info.position(at: .now))
        return true
    }

    /// ⌘K "Mốc của clip đang chạy…".
    func editTransportMediaCues() {
        guard let info = activeTransport, info.isVideo else { return }
        editMediaCues(info.mediaID)
    }

    /// Lưu mốc cho media `id`, sắp theo thời điểm (mốc tính lùi đứng sau). Đang Khoá thì không lưu.
    func saveMediaCues(_ id: MediaID, _ cues: [MediaCue]) {
        guard canEditMediaCues, let library, var info = library.media[id] else { return }
        let duration = info.duration
        let sorted = cues.enumerated().sorted { lhs, rhs in
            let left = lhs.element.time(duration: duration) ?? .infinity
            let right = rhs.element.time(duration: duration) ?? .infinity
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
        info.cues = sorted.isEmpty ? nil : Array(sorted.prefix(MediaCue.maxCues))
        let updated = info
        Task {
            do {
                try await library.updateMediaInfo(updated)
            } catch {
                Logger(.media, "MediaCue").error(
                    "Không lưu được mốc của clip: \(String(describing: error), privacy: .public)")
            }
        }
    }
}

/// Bảng "Mốc của clip" (N3b.2, mẫu `design/clip-seek.html` trạng thái `m-panel`, `m-empty`, `m-broken`). Danh sách
/// mốc (thời điểm, nhãn, việc làm, bật tắt); chọn một dòng để sửa ở phần dưới. "Xong" lưu vào thư viện, Esc bỏ.
struct MediaCueEditor: View {
    let request: MediaCueEditRequest
    let onClose: () -> Void
    @Environment(AppEnvironment.self) private var environment

    @State private var cues: [MediaCue] = []
    @State private var selection: MediaCue.ID?
    @State private var loaded = false

    private var info: MediaAssetInfo? { environment.library?.media[request.media] }
    private var editable: Bool { environment.canEditMediaCues }

    /// Vị trí đang chạy nếu clip này đang ở dải tua.
    private var playingPosition: Double? {
        guard let transport = environment.transportInfos.first(where: { $0.mediaID == request.media }) else {
            return nil
        }
        return transport.position(at: .now)
    }

    var body: some View {
        VStack(spacing: 0) {
            head
            Hairline()
            if cues.isEmpty {
                empty
            } else {
                list
                if let index = cues.firstIndex(where: { $0.id == selection }) {
                    Hairline()
                    MediaCueDetail(cue: $cues[index], duration: info?.duration, editable: editable) {
                        cues.remove(at: index)
                        selection = nil
                    }
                }
                Hairline()
                foot
            }
        }
        .frame(width: 700)
        .background(Palette.bgOverlay)
        .onAppear(perform: load)
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Mốc của clip").font(Typography.blockTitle).foregroundStyle(Palette.text)
            Text(verbatim: headDetail).font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(1)
            Spacer(minLength: 8)
            if !editable {
                Pill(
                    text: String(localized: "Đang Khoá: chỉ xem"), foreground: Palette.text2,
                    background: Palette.bgRaised)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var headDetail: String {
        guard let info else { return String(localized: "Clip không còn trong thư viện") }
        let duration = info.duration.map { " · " + ClipTransportStrip.clock($0) } ?? ""
        return info.originalName + duration
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Text("Clip này chưa có mốc").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text(
                verbatim:
                    "Mốc làm việc tự động ở một thời điểm: nhắc người trên bục, chạy Thao tác nhanh, sang mục kế.\nĐặt một lần, tuần sau dùng lại clip vẫn còn."
            )
            .font(Typography.small)
            .foregroundStyle(Palette.text2)
            .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                Button {
                    onClose()
                } label: {
                    Text("Đóng")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .keyboardShortcut(.cancelAction)
                addButton(kind: .primary)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 22)
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach($cues) { $cue in
                    MediaCueRow(
                        cue: $cue, selected: selection == cue.id, editable: editable,
                        macroName: macroName(cue.effect), broken: environment.isMediaCueBroken(cue)
                    ) {
                        selection = selection == cue.id ? nil : cue.id
                    }
                }
            }
            .padding(6)
        }
        .frame(maxHeight: 260)
    }

    private var foot: some View {
        HStack(spacing: 8) {
            Text("Tua nhảy qua mốc thì mốc không chạy · tạm dừng thì chờ")
                .font(Typography.caption)
                .foregroundStyle(Palette.text3)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button {
                onClose()
            } label: {
                Text("Huỷ")
            }
            .buttonStyle(ControlButtonStyle(small: true))
            .keyboardShortcut(.cancelAction)
            addButton(kind: .standard)
            Button {
                environment.saveMediaCues(request.media, cues)
                onClose()
            } label: {
                Text(verbatim: "Xong")
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
            .keyboardShortcut(.defaultAction)
            .disabled(!editable)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }

    private func addButton(kind: ControlButtonStyle.Kind) -> some View {
        let at = playingPosition ?? 0
        let title = playingPosition != nil ? UIText.s("Thêm mốc tại %@", "\(ClipTransportStrip.clock(at))") : "Thêm mốc"
        return Button {
            // G31: vị trí lúc bấm, không phải lúc vẽ nút lần gần nhất.
            add(at: playingPosition ?? 0)
        } label: {
            Label(title, systemImage: "plus")
        }
        .buttonStyle(ControlButtonStyle(kind: kind, small: true))
        .disabled(!editable || cues.count >= MediaCue.maxCues)
        .help(
            Text(
                verbatim: cues.count >= MediaCue.maxCues
                    ? UIText.s("Mỗi clip tối đa %@ mốc", "\(MediaCue.maxCues)") : title))
    }

    private func macroName(_ effect: MediaCue.Effect) -> String? {
        guard case .runMacro(let id) = effect else { return nil }
        return environment.library?.macros[id]?.name
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        cues = environment.mediaCues(request.media)
        if let at = request.addAt, editable {
            add(at: at)
        }
    }

    private func add(at seconds: Double) {
        guard cues.count < MediaCue.maxCues else { return }
        let rounded = (max(0, seconds) * 10).rounded() / 10
        let cue = MediaCue(
            anchor: .fromStart(rounded), label: "",
            effect: .stageMessage("", hold: MediaCue.defaultHold))
        cues.append(cue)
        selection = cue.id
    }
}

/// Một dòng của bảng mốc: thời điểm, nhãn, việc làm, công tắc bật.
private struct MediaCueRow: View {
    @Binding var cue: MediaCue
    let selected: Bool
    let editable: Bool
    let macroName: String?
    let broken: Bool
    let onSelect: () -> Void
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: MediaCueText.time(cue)).font(Typography.numberSmall).foregroundStyle(Palette.text)
                Text(verbatim: MediaCueText.anchor(cue)).font(.system(size: 11)).foregroundStyle(Palette.text3)
            }
            .frame(width: 74, alignment: .leading)
            Text(verbatim: MediaCueText.label(cue))
                .font(Typography.small)
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Image(systemName: MediaCueText.systemImage(cue.effect, broken: broken))
                    .font(.system(size: 11))
                    .foregroundStyle(broken ? Palette.late : Palette.text3)
                Text(verbatim: MediaCueText.effect(cue.effect, macroName: macroName))
                    .font(Typography.small)
                    .foregroundStyle(broken ? Palette.late : Palette.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            Toggle(isOn: $cue.enabled) {
                Text("Bật mốc")
            }
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .disabled(!editable)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .opacity(cue.enabled ? 1 : 0.5)
        .background(
            RoundedRectangle(cornerRadius: Metrics.radius)
                .fill(selected ? Palette.bgPressed : hovered ? Palette.bgHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Phần sửa mốc đang chọn: thời điểm (từ đầu hay tính lùi), nhãn, việc làm, chạy mọi vòng, gỡ.
private struct MediaCueDetail: View {
    @Binding var cue: MediaCue
    let duration: Double?
    let editable: Bool
    let onRemove: () -> Void
    @Environment(AppEnvironment.self) private var environment
    @State private var timeText = ""
    @State private var timeInvalid = false

    private enum EffectKind: Hashable {
        case message, macro, nextSlide, nextItem
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                field(String(localized: "Thời điểm")) {
                    TextField(text: $timeText, prompt: Text(verbatim: "m:ss")) {
                        Text("Thời điểm")
                    }
                    .textFieldStyle(.roundedBorder)
                    .font(Typography.numberSmall)
                    .frame(width: 70)
                    .onSubmit(applyTime)
                    .onChange(of: timeText) { _, _ in applyTime() }
                }
                Picker(selection: fromEnd) {
                    Text("Từ đầu").tag(false)
                    Text("Tính lùi từ cuối").tag(true)
                } label: {
                    Text("Tính")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 220)
                if timeInvalid {
                    Text(verbatim: timeHint).font(Typography.caption).foregroundStyle(Palette.late)
                }
                Spacer(minLength: 0)
            }
            field(String(localized: "Nhãn")) {
                TextField(text: label, prompt: Text("Hiện trên dải tua, ví dụ “Nhắc ban hát lên bục”")) {
                    Text("Nhãn")
                }
                .textFieldStyle(.roundedBorder)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                field(String(localized: "Việc làm")) {
                    Picker(selection: effectKind) {
                        Text("Lời nhắn lên màn hình nhắc").tag(EffectKind.message)
                        Text("Chạy Thao tác nhanh").tag(EffectKind.macro)
                        Text("Sang trang kế").tag(EffectKind.nextSlide)
                        Text("Sang mục kế trong chương trình").tag(EffectKind.nextItem)
                    } label: {
                        Text("Việc làm")
                    }
                    .labelsHidden()
                    .frame(width: 250)
                }
                effectOptions
            }
            HStack(spacing: 10) {
                Toggle(isOn: $cue.everyLoop) {
                    Text("Clip lặp: chạy ở mọi vòng").font(Typography.small)
                }
                .toggleStyle(.checkbox)
                Spacer(minLength: 0)
                Button(role: .destructive) {
                    onRemove()
                } label: {
                    Label("Gỡ mốc", systemImage: "trash")
                }
                .buttonStyle(ControlButtonStyle(kind: .danger, small: true))
            }
        }
        .disabled(!editable)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .onAppear(perform: syncTime)
        .onChange(of: cue.id) { _, _ in syncTime() }
    }

    @ViewBuilder private var effectOptions: some View {
        switch cue.effect {
        case .stageMessage(let text, let hold):
            HStack(spacing: 8) {
                TextField(
                    text: Binding(
                        get: { text },
                        set: { cue.effect = .stageMessage(String($0.prefix(MediaCue.maxMessageLength)), hold: hold) }),
                    prompt: Text("Lời nhắn, ví dụ “Còn 30 giây, ban hát chuẩn bị”")
                ) {
                    Text("Lời nhắn")
                }
                .textFieldStyle(.roundedBorder)
                Stepper(
                    value: Binding(
                        get: { hold },
                        set: {
                            let seconds = min(max($0, MediaCue.holdRange.lowerBound), MediaCue.holdRange.upperBound)
                            cue.effect = .stageMessage(text, hold: seconds)
                        }),
                    in: MediaCue.holdRange, step: 1
                ) {
                    Text(verbatim: UIText.s("%@ giây", "\(Int(hold.rounded()))")).font(Typography.numberSmall)
                        .foregroundStyle(Palette.text2)
                }
                .help(Text("Lời nhắn tự xoá sau chừng này giây, nếu màn hình nhắc vẫn đang hiện nó"))
                .fixedSize()
            }
        case .runMacro(let id):
            let macros = (environment.library?.macros.values.map { $0 } ?? [])
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            Picker(
                selection: Binding(get: { Optional(id) }, set: { if let new = $0 { cue.effect = .runMacro(new) } })
            ) {
                if !macros.contains(where: { $0.id == id }) {
                    Text("Thao tác nhanh đã bị xoá").tag(Optional(id))
                }
                ForEach(macros, id: \.id) { macro in
                    Text(verbatim: macro.name).tag(Optional(macro.id))
                }
            } label: {
                Text("Thao tác nhanh")
            }
            .labelsHidden()
        case .nextSlide:
            hint(String(localized: "Như bấm mũi tên phải: trang kế của nguồn đang lên."))
        case .nextItem:
            hint(
                String(
                    localized:
                        "Mục chiếu được kế tiếp của chương trình; không có chương trình hay đã ở mục cuối thì bỏ qua."))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(verbatim: text).font(Typography.caption).foregroundStyle(Palette.text3).lineLimit(2)
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: title).font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                .frame(width: 70, alignment: .leading)
            content()
        }
    }

    private var label: Binding<String> {
        Binding(get: { cue.label }, set: { cue.label = String($0.prefix(MediaCue.maxLabelLength)) })
    }

    private var fromEnd: Binding<Bool> {
        Binding(
            get: {
                if case .fromEnd = cue.anchor { return true }
                return false
            },
            set: { wantsEnd in
                let seconds = anchorSeconds
                // Đổi cách tính mà giữ nguyên thời điểm thật khi biết thời lượng.
                if let duration, duration > 0 {
                    let absolute = cue.time(duration: duration) ?? seconds
                    cue.anchor = wantsEnd ? .fromEnd(max(0, duration - absolute)) : .fromStart(absolute)
                } else {
                    cue.anchor = wantsEnd ? .fromEnd(seconds) : .fromStart(seconds)
                }
                syncTime()
            })
    }

    private var effectKind: Binding<EffectKind> {
        Binding(
            get: {
                switch cue.effect {
                case .stageMessage: return .message
                case .runMacro: return .macro
                case .nextSlide: return .nextSlide
                case .nextItem: return .nextItem
                }
            },
            set: { kind in
                switch kind {
                case .message: cue.effect = .stageMessage("", hold: MediaCue.defaultHold)
                case .macro:
                    let first = environment.library?.macros.values
                        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }.first
                    // Chưa có Thao tác nhanh nào: giữ việc cũ, không tạo mốc hỏng.
                    if let first { cue.effect = .runMacro(first.id) }
                case .nextSlide: cue.effect = .nextSlide
                case .nextItem: cue.effect = .nextItem
                }
            })
    }

    private var anchorSeconds: Double {
        switch cue.anchor {
        case .fromStart(let seconds), .fromEnd(let seconds): return seconds
        }
    }

    private var timeHint: String {
        if let duration { return UIText.s("Nhập m:ss trong 0:00 đến %@", "\(ClipTransportStrip.clock(duration))") }
        return String(localized: "Nhập m:ss, ví dụ 1:30")
    }

    private func syncTime() {
        timeText = ClipTransportStrip.clock(anchorSeconds)
        timeInvalid = false
    }

    private func applyTime() {
        guard let seconds = MediaCueText.parseClock(timeText), duration.map({ seconds <= $0 }) ?? true else {
            timeInvalid = !timeText.isEmpty
            return
        }
        timeInvalid = false
        // G21: ô hiện m:ss (làm tròn giây) của mốc thêm tại vị trí đang phát (lẻ 0,1 giây); chữ trong ô chưa đổi thì
        // không ghi đè thời điểm thật bằng giây chẵn.
        guard seconds != anchorSeconds, timeText != ClipTransportStrip.clock(anchorSeconds) else { return }
        if case .fromEnd = cue.anchor {
            cue.anchor = .fromEnd(seconds)
        } else {
            cue.anchor = .fromStart(seconds)
        }
    }
}
