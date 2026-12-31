import CoreModel
import LibraryStore
import SwiftUI

/// Cửa sổ Thư viện (giai đoạn 7, mẫu `design/service-log.html`, `design/library-care.html`): thanh bên các mục quản
/// lý thư viện, bên phải là mục đang chọn. Mở từ menu Cửa sổ › "Nhật ký buổi nhóm…". Chỉ đọc và quản lý tệp, không
/// đổi gì trên màn.
struct LibraryWindow: View {
    static let windowID = "library"
    /// Mục đang mở; menu đặt khoá này rồi mở cửa sổ.
    static let sectionKey = "libraryWindow.section"

    enum Section: String, CaseIterable, Identifiable {
        case serviceLog
        case mediaCleanup
        case conflicts

        var id: String { rawValue }

        var title: String {
            switch self {
            case .serviceLog: String(localized: "Nhật ký buổi nhóm")
            case .mediaCleanup: String(localized: "Dọn media")
            case .conflicts: String(localized: "Xử lý xung đột")
            }
        }

        var systemImage: String {
            switch self {
            case .serviceLog: "clock.arrow.circlepath"
            case .mediaCleanup: "sparkles"
            case .conflicts: "arrow.triangle.branch"
            }
        }
    }

    @Environment(AppEnvironment.self) private var environment
    @AppStorage(LibraryWindow.sectionKey) private var sectionRaw = Section.serviceLog.rawValue
    @State private var serviceLog = ServiceLogBrowser()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 232)
                .background(Palette.bgPanel)
            Hairline(vertical: true)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Palette.bgWindow)
        .preferredColorScheme(.dark)
        .frame(minWidth: 1040, minHeight: 600)
    }

    private var section: Section { Section(rawValue: sectionRaw) ?? .serviceLog }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Thư viện")
                .font(Typography.columnTitle)
                .foregroundStyle(Palette.text)
                .padding(.horizontal, 12)
                .padding(.top, 40)
                .padding(.bottom, 12)
            ForEach(Section.allCases) { item in
                let selected = item == section
                Button {
                    sectionRaw = item.rawValue
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: item.systemImage).frame(width: 16).accessibilityHidden(true)
                        Text(verbatim: item.title).lineLimit(1)
                        Spacer(minLength: 4)
                        if item == .serviceLog, serviceLog.hasScanned {
                            Text(verbatim: "\(serviceLog.summaries.count)")
                                .font(Typography.numberSmall)
                                .foregroundStyle(Palette.text3)
                        }
                    }
                    .font(selected ? Typography.controlStrong : Typography.control)
                    .foregroundStyle(selected ? Palette.text : Palette.text2)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: Metrics.radius).fill(selected ? Palette.bgPressed : .clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.hoverPlain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer()
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder private var content: some View {
        if let library = environment.library {
            switch section {
            case .serviceLog:
                ServiceLogPane(browser: serviceLog, library: library) { id in
                    environment.requestEdit(id)
                }
            case .mediaCleanup:
                MediaCleanupPane(library: library)
            case .conflicts:
                ConflictPane(library: library)
            }
        } else {
            EmptyStateView(
                systemImage: "books.vertical", title: "Thư viện chưa mở",
                message: "Hệ thống đang mở thư viện. Bạn đợi một chút rồi mở lại cửa sổ này.")
        }
    }
}

/// Mục menu Cửa sổ › "Nhật ký buổi nhóm…".
struct LibraryWindowCommands: Commands {
    var body: some Commands {
        CommandGroup(before: .windowList) {
            OpenButton()
        }
    }

    private struct OpenButton: View {
        @Environment(\.openWindow) private var openWindow
        @AppStorage(LibraryWindow.sectionKey) private var sectionRaw = LibraryWindow.Section.serviceLog.rawValue

        var body: some View {
            Button {
                sectionRaw = LibraryWindow.Section.serviceLog.rawValue
                openWindow(id: LibraryWindow.windowID)
            } label: {
                Text("Nhật ký buổi nhóm…")
            }
        }
    }
}
