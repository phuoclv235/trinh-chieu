import AppKit
import SwiftUI

/// Chỗ nhận tệp kéo từ Finder cho cả một khung (khung Media). Phủ trên cùng nhưng chỉ đăng ký tệp và không nhận chuột:
/// kéo thẻ, nút Cảnh (mã chữ) đi thẳng tới thẻ, dòng danh sách nằm dưới.
///
/// Không dùng `.dropDestination(for: URL.self)` ở khung có chỗ nhận khác bên trong: SwiftUI đăng ký nó với `public.data`,
/// tức nhận cả mã chữ, và chỗ nhận bên trong không được gọi khi con trỏ đi từ ngoài vào (Mac Studio 2026-12-27).
struct FileDropCatcher: NSViewRepresentable {
    @Binding var isTargeted: Bool
    /// Trả `false` là không nhận.
    let onDrop: @MainActor ([URL]) -> Bool

    func makeNSView(context: Context) -> FileDropView {
        FileDropView()
    }

    func updateNSView(_ view: FileDropView, context: Context) {
        view.onDrop = onDrop
        view.onTarget = { value in
            if isTargeted != value { isTargeted = value }
        }
    }
}

final class FileDropView: NSView {
    var onDrop: (@MainActor ([URL]) -> Bool)?
    var onTarget: (@MainActor (Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        return nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        onTarget?(true)
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onTarget?(false)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        onTarget?(false)
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        onTarget?(false)
        let objects = sender.draggingPasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        guard let urls = objects as? [URL], !urls.isEmpty else { return false }
        return onDrop?(urls) ?? false
    }
}
