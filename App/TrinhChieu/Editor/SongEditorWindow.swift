import CoreModel
import SwiftUI

/// Cửa sổ Soạn thảo riêng (Phuoc 2026-12-03): "Sửa bài hát…" ở màn Trực tiếp mở bài trong cửa sổ này, cửa sổ chính
/// vẫn ở màn Trực tiếp. Dùng chung trình soạn với chế độ Soạn thảo; mọi sửa đổi tự lưu.
struct SongEditorWindow: View {
    static let windowID = "song-editor"

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismissWindow) private var dismissWindow
    /// Hộp "Đóng cửa sổ khi còn N thay đổi chưa lên màn?" (T1.14, mẫu `design/editor.html` trạng thái "Hộp đóng cửa
    /// sổ", Phuoc duyệt 2026-12-16).
    @State private var confirmClose = false
    /// Bạn đã chọn trong hộp đóng (Giữ bản nháp, Áp dụng, Bỏ nháp): cho đóng dù còn nháp. Thiếu cờ này thì "Giữ bản
    /// nháp" gọi `dismissWindow`, `WindowCloseGuard` lại thấy còn nháp và mở hộp lần nữa, mãi không đóng được (thử tay
    /// 27/12 trên Mac Studio).
    @State private var closeChosen = false

    /// "‹ Điều khiển" và "Lên màn" đặt chế độ về Trực tiếp: ở cửa sổ riêng thì đóng cửa sổ, về màn Trực tiếp.
    private var mode: Binding<WorkspaceMode> {
        Binding(
            get: { .editor },
            set: { newValue in
                if newValue == .live { dismissWindow(id: Self.windowID) }
            })
    }

    private var undoMenu: UndoMenuTarget {
        let editor = environment.presentationEditing.editor
        return UndoMenuTarget(
            undoName: editor?.undoActionName, redoName: editor?.redoActionName,
            canUndo: editor?.canUndo ?? false, canRedo: editor?.canRedo ?? false
        ) { [environment] redo in
            if redo { environment.redoEditing() } else { environment.undoEditing() }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                EditorToolbarItems(mode: mode)
            }
            .padding(.trailing, 12)
            .frame(height: Metrics.toolbarHeight)
            .background(Palette.bgPanel)
            .overlay(alignment: .bottom) { Hairline() }
            EditorWorkspace()
        }
        .frame(minWidth: 1100, minHeight: 640)
        .background(Palette.bgStage)
        // Menu Sửa (đề xuất 57): cùng việc với nút Hoàn tác, Làm lại trên thanh công cụ.
        .focusedSceneValue(\.undoMenu, undoMenu)
        .background {
            WindowCloseGuard(
                shouldClose: { closeChosen || environment.heldChangeCount == 0 },
                onBlocked: { confirmClose = true })
        }
        .onAppear { closeChosen = false }
        .sheet(isPresented: $confirmClose) {
            EditorCloseDialog(
                changeCount: environment.heldChangeCount,
                discard: {
                    environment.discardHeldChanges()
                    close()
                },
                apply: {
                    environment.applyHeldChanges()
                    close()
                },
                keep: close)
        }
    }

    private func close() {
        closeChosen = true
        confirmClose = false
        dismissWindow(id: Self.windowID)
    }
}

/// Ba nút khi đóng Cửa sổ Soạn thảo còn bản nháp: Bỏ nháp (trái, nhẹ), Áp dụng, Giữ bản nháp (chính). `Esc` là ở lại
/// sửa tiếp. Bản nháp đã nằm trên đĩa nên "Giữ bản nháp" chỉ đóng cửa sổ.
struct EditorCloseDialog: View {
    let changeCount: Int
    let discard: () -> Void
    let apply: () -> Void
    let keep: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: UIText.s("Đóng cửa sổ khi còn %@ thay đổi chưa lên màn?", "\(changeCount)"))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Palette.text)
            Text(
                verbatim:
                    String(
                        localized: """
                            Giữ bản nháp thì lần mở bài này sau, Hệ thống khôi phục đúng chỗ bạn đang sửa. Hội chúng \
                            vẫn thấy \
                            bản đang chiếu.
                            """)
            )
            .font(Typography.body)
            .foregroundStyle(Palette.text2)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button(action: discard) { Text("Bỏ nháp") }
                    .buttonStyle(ControlButtonStyle(kind: .quiet))
                Spacer(minLength: 8)
                // Thử tay PR 562 (27/12): nút này từng ẩn (chỉ giữ Esc) nên người dùng chuột không có lối ở lại sửa.
                Button {
                    dismiss()
                } label: {
                    Text("Ở lại sửa")
                }
                .buttonStyle(ControlButtonStyle(kind: .quiet))
                .keyboardShortcut(.cancelAction)
                Button(action: apply) { Text("Áp dụng") }
                    .buttonStyle(ControlButtonStyle())
                Button(action: keep) { Text("Giữ bản nháp") }
                    .buttonStyle(ControlButtonStyle(kind: .primary))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
        .padding(20)
        .frame(width: 440)
        .background(Palette.bgRaised)
    }
}
