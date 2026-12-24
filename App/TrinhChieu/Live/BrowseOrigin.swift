import CoreModel
import SwiftUI

/// Nguồn của khung trang đang mở ở vùng giữa (Phuoc 2026-12-20: "Làm sao để phân biệt khung slide đang là của khung
/// Chương trình hay là của Thư viện", chọn B "đường nối sáng", mẫu `design/ui-fix-0926.html` mục 5). Viền khung trang,
/// nhãn ở thanh tên bài, dòng nguồn bên trái và ngăn kéo dưới cùng một màu: cam Chương trình, tím Thư viện.
enum BrowseOrigin: Equatable {
    case plan(itemID: UUID)
    case library
    case scripture
    case media

    init(_ source: LiveSource) {
        switch source {
        case .planItem(_, let itemID): self = .plan(itemID: itemID)
        case .presentation: self = .library
        case .scripture: self = .scripture
        case .media: self = .media
        }
    }

    var isPlan: Bool {
        if case .plan = self { return true }
        return false
    }

    var color: Color {
        isPlan ? Palette.accent : Palette.sourceLibrary
    }

    var systemImage: String {
        switch self {
        case .plan: return "list.bullet"
        case .library: return "music.note"
        case .scripture: return "book"
        case .media: return "photo"
        }
    }

    /// Chữ ngắn trên nhãn: "Chương trình · mục 5/7", "Thư viện", "Kinh Thánh", "Media".
    func title(planPosition: (index: Int, count: Int)? = nil) -> String {
        switch self {
        case .plan:
            if let planPosition {
                return UIText.s("Chương trình · mục %@/%@", "\(planPosition.index + 1)", "\(planPosition.count)")
            }
            return String(localized: "Chương trình")
        case .library: return String(localized: "Thư viện")
        case .scripture: return String(localized: "Kinh Thánh")
        case .media: return "Media"
        }
    }
}

extension AppEnvironment {
    /// Nguồn của khung trang đang mở; `nil` khi chưa mở gì.
    var browseOrigin: BrowseOrigin? {
        browsedSource.map(BrowseOrigin.init)
    }

    /// Vị trí mục chương trình đang mở trong chương trình của nó (cho nhãn "mục 5/7").
    func planPosition(of origin: BrowseOrigin?) -> (index: Int, count: Int)? {
        guard case .plan(let itemID) = origin, let plan = planEditing.plan,
            let index = plan.items.firstIndex(where: { $0.id == itemID })
        else { return nil }
        return (index, plan.items.count)
    }
}

/// Nhãn nguồn nhỏ ở thanh tên bài (`.src-chip` của mẫu).
struct BrowseOriginChip: View {
    let origin: BrowseOrigin
    var position: (index: Int, count: Int)?

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: origin.systemImage).font(.system(size: 9.5, weight: .semibold))
            Text(verbatim: origin.title(planPosition: position)).lineLimit(1)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(origin.color)
        .padding(.horizontal, 7)
        .frame(height: 20)
        .background(RoundedRectangle(cornerRadius: 4).fill(origin.color.opacity(0.13)))
        .fixedSize()
        .help(
            Text(
                verbatim: origin.isPlan
                    ? String(localized: "Đang mở từ khung Chương trình")
                    : String(localized: "Đang mở từ khung Thư viện")))
    }
}
