import Foundation

extension ShowState {
    /// Các bộ trình chiếu đang lên màn: nguồn của `live` (trực tiếp hoặc qua mục chương trình, cùng mọi bộ trong
    /// chuỗi đang chiếu), và bộ chứa trang hay nền mà một lớp đang lấy, kể cả nền nằm dưới nguồn vào đang ghim.
    ///
    /// Đóng băng và Tập dượt không đổi kết quả: bộ vẫn được coi là đang lên màn (an toàn hơn cho bản nháp, T1.14).
    /// Phần của `live` tính như `ShowController` khi xét một thay đổi nội dung có chạm phần đang chiếu không.
    @MainActor public func presentationsOnAir(provider: any ShowContentProvider) -> Set<UUID> {
        var result: Set<UUID> = []
        /// Trang của chuỗi đang chiếu tra thẳng trong chuỗi, không cần hỏi nguồn nội dung.
        var owners: [UUID: UUID] = [:]
        if let live {
            let sequence = provider.sequence(for: live.source)
            result = LiveReferences(live: live, sequence: sequence, provider: provider).presentationIDs
            for entry in sequence?.slides ?? [] {
                if let presentationID = entry.presentationID {
                    owners[entry.slide.id] = presentationID
                }
            }
        }
        var origins: [UUID] = []
        for layer in Array(layers.values) + [backgroundUnderInput].compactMap({ $0 }) {
            switch layer {
            case .slide(let slideID):
                origins.append(slideID)
            case .background(_, let origin):
                origins.append(origin)
            case .input, .media:
                break
            }
        }
        for origin in origins {
            if let presentationID = owners[origin] ?? provider.presentationID(containingSlide: origin) {
                result.insert(presentationID)
            }
        }
        return result
    }
}
