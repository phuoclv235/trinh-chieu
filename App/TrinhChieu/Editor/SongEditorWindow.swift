import SwiftUI

/// Cửa sổ Soạn thảo riêng (Phuoc 2026-12-03): "Sửa bài hát…" ở màn Trực tiếp mở bài trong cửa sổ này, cửa sổ chính
/// vẫn ở màn Trực tiếp. Dùng chung trình soạn với chế độ Soạn thảo; mọi sửa đổi tự lưu.
struct SongEditorWindow: View {
    static let windowID = "song-editor"

    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismissWindow) private var dismissWindow

    /// "‹ Điều khiển" và "Lên màn" đặt chế độ về Trực tiếp: ở cửa sổ riêng thì đóng cửa sổ, về màn Trực tiếp.
    private var mode: Binding<WorkspaceMode> {
        Binding(
            get: { .editor },
            set: { newValue in
                if newValue == .live { dismissWindow(id: Self.windowID) }
            })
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
    }
}
