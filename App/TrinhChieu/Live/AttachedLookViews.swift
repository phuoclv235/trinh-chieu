import AppKit
import CoreModel
import SwiftUI
import os

private let dropLog = Logger(.lib, "LookDrop")

/// Dấu Cảnh đi kèm (T1.31, mẫu `design/look-attach.html`, dấu A Phuoc chọn): sơ đồ Cảnh thu nhỏ, kèm tên ở thẻ media;
/// dòng Thư viện chỉ có sơ đồ. Cảnh đã xoá: chữ màu cảnh báo.
struct AttachedLookBadge: View {
    let lookID: UUID
    var showsName = true
    @Environment(AppEnvironment.self) private var environment

    static let diagramSize = CGSize(width: 24, height: 13.5)

    var body: some View {
        // Cảnh đổi tên, sửa vùng, xoá thì vẽ lại.
        let _ = environment.contentRevision
        let look = environment.lookForDisplay(lookID)
        let name = look?.name ?? String(localized: "Cảnh đã xoá")
        HStack(spacing: 5) {
            if let look {
                LookThumbnailView(shapes: LookThumbnail.shapes(for: look))
                    .frame(width: Self.diagramSize.width, height: Self.diagramSize.height)
            } else {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Palette.late)
                    .frame(width: Self.diagramSize.width, height: Self.diagramSize.height)
            }
            if showsName {
                Text(verbatim: name)
                    .font(Typography.small)
                    .foregroundStyle(look == nil ? Palette.late : Palette.text2)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .help(Text(verbatim: UIText.s("Cảnh đi kèm: %@", "\(name)")))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: UIText.s("Cảnh đi kèm: %@", "\(name)")))
    }
}

/// Sơ đồ Cảnh đi kèm ở cuối dòng bài hát, bộ trình chiếu trong Thư viện.
struct LibraryRowLookMark: View {
    let presentationID: UUID?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let _ = environment.contentRevision
        if let id = presentationID, let lookID = environment.attachedLookID(of: .presentation(id)) {
            AttachedLookBadge(lookID: lookID, showsName: false)
        }
    }
}

/// Chuột phải thẻ media, dòng bài › "Cảnh đi kèm": các Cảnh theo thứ tự dải Cảnh, có dấu chọn; gỡ; "Chiếu lần này, giữ
/// Cảnh đang có" (chỉ ở màn Trực tiếp). Đang Khoá thì mờ phần gắn, gỡ.
struct AttachedLookMenu: View {
    let subject: AttachedLookSubject
    /// Đưa thứ này lên màn, bỏ qua Cảnh đi kèm; `nil` thì không có mục đó.
    var onSendKeeping: (() -> Void)?
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let current = environment.attachedLookID(of: subject)
        let name = current.map { environment.lookForDisplay($0)?.name ?? String(localized: "Cảnh đã xoá") }
        Menu {
            Group {
                ForEach(environment.availableLooks(for: .program)) { look in
                    Toggle(isOn: Binding(get: { current == look.id }, set: { _ in attach(look.id) })) {
                        Label {
                            Text(verbatim: look.name)
                        } icon: {
                            LookMenuIcon.image(for: look).map { Image(nsImage: $0) }
                        }
                    }
                }
                Divider()
                Toggle(isOn: Binding(get: { current == nil }, set: { _ in attach(nil) })) {
                    Text("Không có Cảnh đi kèm")
                }
            }
            .disabled(environment.isShowLocked)
            if let onSendKeeping {
                Divider()
                Button {
                    onSendKeeping()
                } label: {
                    Text("Chiếu lần này, giữ Cảnh đang có")
                }
                .disabled(current == nil)
            }
        } label: {
            Text(verbatim: name.map { UIText.s("Cảnh đi kèm: %@", "\($0)") } ?? String(localized: "Cảnh đi kèm"))
        }
    }

    private func attach(_ lookID: UUID?) {
        environment.attachLook(lookID, to: [subject])
    }
}

/// Sơ đồ Cảnh dạng ảnh cho trình đơn (trình đơn của macOS không vẽ được `Canvas`). Nhớ theo Cảnh, vẽ lại khi vùng đổi.
@MainActor enum LookMenuIcon {
    private static var cache: [UUID: (shapes: [LookThumbnail.Shape], image: NSImage)] = [:]

    static func image(for look: OutputLook) -> NSImage? {
        let shapes = LookThumbnail.shapes(for: look)
        if let hit = cache[look.id], hit.shapes == shapes { return hit.image }
        let size = AttachedLookBadge.diagramSize
        let renderer = ImageRenderer(
            content: LookThumbnailView(shapes: shapes).frame(width: size.width, height: size.height)
                .environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.nsImage else { return nil }
        cache[look.id] = (shapes, image)
        return image
    }
}

/// Thứ đang kéo theo con trỏ khi kéo nút Cảnh: sơ đồ và tên.
struct LookDragPreview: View {
    let look: OutputLook

    var body: some View {
        HStack(spacing: 6) {
            LookThumbnailView(shapes: LookThumbnail.shapes(for: look)).frame(width: 40, height: 22.5)
            Text(verbatim: look.name).font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.text)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgRaised))
    }
}

// MARK: - Nhận thả

/// Chỗ nhận chuỗi kéo, nói trước việc sắp xảy ra. Làm bằng AppKit như thẻ trang (`SlideCardView`): chỗ nhận của SwiftUI
/// đặt trên thẻ media không được gọi khi con trỏ vào (Mac Studio 2026-12-27), còn AppKit tìm chỗ nhận theo khung hình.
/// Nằm dưới nội dung và không nhận chuột, nên bấm, kéo, trỏ và chuột phải của thẻ như cũ.
private struct TextDropCatcher: NSViewRepresentable {
    let hint: @MainActor ([String]) -> String?
    /// Nhận thêm mà không có nhãn (sắp lại thứ tự trong danh sách phát).
    let acceptsSilently: @MainActor ([String]) -> Bool
    let onDrop: @MainActor ([String]) -> Bool
    @Binding var text: String?

    func makeNSView(context: Context) -> TextDropView {
        TextDropView()
    }

    func updateNSView(_ view: TextDropView, context: Context) {
        view.hint = hint
        view.acceptsSilently = acceptsSilently
        view.onDrop = onDrop
        view.onText = { value in
            if text != value { text = value }
        }
    }
}

private final class TextDropView: NSView {
    var hint: (@MainActor ([String]) -> String?)?
    var acceptsSilently: (@MainActor ([String]) -> Bool)?
    var onDrop: (@MainActor ([String]) -> Bool)?
    var onText: (@MainActor (String?) -> Void)?

    /// Thứ mình không nhận (tệp từ Finder) thì chuyển cho chỗ nhận bao ngoài: AppKit chỉ hỏi chỗ nhận trong cùng.
    private weak var outer: NSView?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.string])
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let values = Self.payloads(sender)
        let label = hint?(values)
        if label != nil || acceptsSilently?(values) == true {
            outer = nil
            onText?(label)
            return .copy
        }
        onText?(nil)
        // Chữ kéo từ ứng dụng khác thì chỉ ghi độ dài.
        let codes = values.map { $0.hasPrefix(LibraryDrag.prefix) ? $0 : "(\($0.count) ký tự)" }
        dropLog.info("Không nhận mã kéo: \(codes.joined(separator: ", "), privacy: .public)")
        outer = outerDestination()
        return outer?.draggingEntered(sender) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        if let outer { return outer.draggingUpdated(sender) }
        return accepts(sender) ? .copy : []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onText?(nil)
        outer?.draggingExited(sender)
        outer = nil
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        outer?.prepareForDragOperation(sender) ?? accepts(sender)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onText?(nil)
        if let outer { return outer.performDragOperation(sender) }
        return onDrop?(Self.payloads(sender)) ?? false
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        outer?.concludeDragOperation(sender)
        outer = nil
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onText?(nil)
        outer = nil
    }

    private func accepts(_ sender: any NSDraggingInfo) -> Bool {
        let values = Self.payloads(sender)
        return hint?(values) != nil || acceptsSilently?(values) == true
    }

    private func outerDestination() -> NSView? {
        var view = superview
        while let current = view {
            if !current.registeredDraggedTypes.isEmpty { return current }
            view = current.superview
        }
        return nil
    }

    private static func payloads(_ sender: any NSDraggingInfo) -> [String] {
        (sender.draggingPasteboard.pasteboardItems ?? []).compactMap { $0.string(forType: .string) }
            .filter { !$0.isEmpty }
    }
}

private struct HintedDrop: ViewModifier {
    let hint: @MainActor ([String]) -> String?
    var acceptsSilently: @MainActor ([String]) -> Bool = { _ in false }
    let onDrop: @MainActor ([String]) -> Bool
    let labelAlignment: Alignment
    @State private var text: String?

    func body(content: Content) -> some View {
        content
            .overlay {
                if text != nil {
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: labelAlignment) {
                if let text {
                    Text(verbatim: text)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.onAccent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .minimumScaleFactor(0.85)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Palette.accent))
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .background {
                TextDropCatcher(hint: hint, acceptsSilently: acceptsSilently, onDrop: onDrop, text: $text)
            }
    }
}

extension View {
    /// Kéo một mã chữ. Dùng thay `.draggable(String)` ở mọi thứ thả được lên thẻ media, dòng bài, nút Cảnh, thẻ trang:
    /// các chỗ đó đọc bảng kéo ngay khi con trỏ vào, mà `.draggable` nhiều khả năng không để sẵn chữ
    /// ở đó (Mac Studio 2026-12-27: dòng Thư viện dùng `onDrag` thả được, nút Cảnh dùng `.draggable` thì không).
    func textDrag(_ payload: String) -> some View {
        onDrag { NSItemProvider(object: payload as NSString) }
    }

    /// Như trên, kèm hình đi theo con trỏ.
    func textDrag(_ payload: String, @ViewBuilder preview: () -> some View) -> some View {
        onDrag({ NSItemProvider(object: payload as NSString) }, preview: preview)
    }

    /// Thẻ media, dòng bài nhận nút Cảnh. `reorder`: thẻ ở danh sách phát còn nhận thẻ media khác để đổi thứ tự.
    func attachedLookDrop(
        on subject: AttachedLookSubject, environment: AppEnvironment, label: Alignment = .top,
        reorder: (@MainActor ([MediaID]) -> Bool)? = nil
    ) -> some View {
        modifier(
            HintedDrop(
                hint: { environment.attachedLookHint(on: subject, payloads: $0) },
                acceptsSilently: { reorder != nil && !LibraryDrag.mediaIDs(in: $0).isEmpty },
                onDrop: { payloads in
                    if let reorder, case let media = LibraryDrag.mediaIDs(in: payloads), !media.isEmpty {
                        return reorder(media)
                    }
                    return environment.dropLook(on: subject, payloads: payloads)
                },
                labelAlignment: label))
    }

    /// Nút Cảnh nhận thẻ media, dòng bài, thẻ trang.
    func lookTileDrop(_ look: OutputLook, environment: AppEnvironment) -> some View {
        modifier(
            HintedDrop(
                hint: { environment.lookTileHint(look, payloads: $0) },
                onDrop: { environment.dropOnLookTile(look, payloads: $0) }, labelAlignment: .center))
    }

    /// Dòng Thư viện của bài hát, bộ trình chiếu nhận nút Cảnh; dòng khác giữ nguyên.
    @ViewBuilder func libraryLookDrop(_ row: LibraryRow, environment: AppEnvironment) -> some View {
        if let id = row.presentationID {
            attachedLookDrop(on: .presentation(id), environment: environment, label: .trailing)
        } else {
            self
        }
    }
}
