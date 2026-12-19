import Foundation

/// Kệ của thư viện (T1.26): Bài hát là kho lâu dài, Nội dung là thứ soạn cho một buổi (Thông báo, Bài giảng,
/// Trình bày…). Suy từ `Presentation.kind`, không lưu riêng.
public enum LibraryShelf: String, Sendable, Hashable, CaseIterable {
    case songs
    case content

    public init(_ kind: PresentationKind) {
        switch kind {
        case .song: self = .songs
        case .generic: self = .content
        }
    }
}

extension Presentation {
    /// Kệ chứa bộ này.
    public var shelf: LibraryShelf { LibraryShelf(kind) }
}
