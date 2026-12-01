import Foundation

/// Các mã mà nội dung đang chiếu dựa vào: bộ trình chiếu (nguồn trực tiếp, mục chương trình trỏ tới, mọi trang của
/// chuỗi), và mã khác (trang đang chiếu, chương trình, mục, mẫu, media). `ShowController` dùng để biết một thay đổi
/// nội dung có chạm vào phần đang chiếu không; ``ShowState/presentationsOnAir(provider:)`` dùng phần bộ trình chiếu.
/// Một nơi tính để hai chỗ không lệch nhau.
struct LiveReferences {
    var presentationIDs: Set<UUID> = []
    var otherIDs: Set<UUID> = []

    var all: Set<UUID> {
        presentationIDs.union(otherIDs)
    }

    @MainActor init(live: LivePosition, sequence: SlideSequence?, provider: any ShowContentProvider) {
        otherIDs.insert(live.slideID)
        switch live.source {
        case .planItem(let planID, let itemID):
            otherIDs.formUnion([planID, itemID])
            switch provider.plan(planID)?.items.first(where: { $0.id == itemID }) {
            case .presentation(let entry):
                presentationIDs.insert(entry.presentationID)
            case .media(let entry):
                otherIDs.insert(entry.mediaID.contentUUID)
            default:
                break
            }
        case .presentation(let id, _):
            presentationIDs.insert(id)
        case .media(let mediaID):
            otherIDs.insert(mediaID.contentUUID)
        case .scripture:
            break
        }
        if let sequence {
            if let themeID = sequence.themeID {
                otherIDs.insert(themeID)
            }
            for entry in sequence.slides {
                if let presentationID = entry.presentationID {
                    presentationIDs.insert(presentationID)
                }
            }
        }
    }
}
