/// Phím theo đoạn (Phuoc 2026-12-23): `C` tới Điệp khúc, `V` câu kế tiếp, `B` Cầu nối… của bài đang xem.
extension SlideSequence {
    /// Chỉ số trang đầu của lần kế tiếp đoạn loại `kind` sau vị trí `current`, theo thứ tự hát (chuỗi đã trải thứ tự
    /// hát nên điệp khúc hát lại là một lần xuất hiện mới). Đang ở giữa một lần của đoạn đó thì tới lần sau. Hết lần
    /// phía sau thì quay về lần đầu (ban hát hát lại). `current` là `nil` khi chưa có trang nào của chuỗi lên màn: lấy
    /// lần đầu. Trang tắt bị bỏ qua; `nil` khi bài không có đoạn loại này (hay mọi trang của nó đều tắt).
    public func groupJumpTarget(_ kind: GroupLabelKind, from current: Int?) -> Int? {
        let starts = groupStarts(kind)
        guard !starts.isEmpty else { return nil }
        guard let current else { return starts[0] }
        return starts.first { $0 > current } ?? starts[0]
    }

    /// Trang bật đầu tiên của mỗi lần xuất hiện đoạn loại `kind`.
    func groupStarts(_ kind: GroupLabelKind) -> [Int] {
        var result: [Int] = []
        var index = 0
        while index < slides.count {
            let entry = slides[index]
            guard entry.indexInGroup == 0, entry.groupLabel?.kind == kind else {
                index += 1
                continue
            }
            // Một lần xuất hiện: từ trang đầu tới trước trang đầu đoạn kế; lấy trang bật đầu tiên.
            var end = index + 1
            while end < slides.count, slides[end].indexInGroup != 0 { end += 1 }
            if let first = (index..<end).first(where: { slides[$0].slide.enabled }) {
                result.append(first)
            }
            index = end
        }
        return result
    }
}
