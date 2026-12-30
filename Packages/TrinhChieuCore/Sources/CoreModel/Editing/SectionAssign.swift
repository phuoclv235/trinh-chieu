import Foundation

/// Gán nhanh đoạn cho một trang (chuột phải › Đoạn, Phuoc 2026-12-30): trang được chọn mở đầu đoạn mang nhãn mới, các
/// trang sau nó trong cùng đoạn đi theo. Thuần trên `Presentation`; đường lưu do nơi gọi chọn.
extension Presentation {
    /// Danh sách nhãn có sẵn cho trình đơn Đoạn: Câu 1 tới số câu lớn nhất cộng một, Điệp khúc, Tiền điệp khúc, Cầu
    /// nối, Lặp cuối, Dạo đầu, Kết (kèm các bản có số đã có trong bài, như "Điệp khúc 2"), rồi các tên riêng đã có.
    public var sectionChoices: [GroupLabel] {
        let labels = groups.map(\.label)
        let maxVerse = labels.filter { $0.kind == .verse }.compactMap(\.number).max() ?? 0
        var choices = (1...(maxVerse + 1)).map { GroupLabel(kind: .verse, number: $0) }
        if labels.contains(GroupLabel(kind: .verse)) {
            choices.insert(GroupLabel(kind: .verse), at: 0)
        }
        let kinds: [GroupLabelKind] = [.chorus, .prechorus, .bridge, .tag, .intro, .ending]
        for kind in kinds {
            choices.append(GroupLabel(kind: kind))
            let numbered = Set(labels.filter { $0.kind == kind }.compactMap(\.number)).sorted()
            choices += numbered.map { GroupLabel(kind: kind, number: $0) }
        }
        var seen = Set<String>()
        for label in labels where label.kind == .custom {
            let key = label.displayName
            if seen.insert(key).inserted {
                choices.append(GroupLabel(kind: .custom, number: label.number, custom: key))
            }
        }
        return choices
    }

    /// Cho trang `slideID` mở đầu đoạn nhãn `label`, các trang sau nó trong đoạn đi theo:
    /// - trang giữa đoạn: tách đoạn tại trang đó; đoạn mới đứng ngay sau đoạn cũ ở thứ tự gốc và ở mọi lần xuất hiện
    ///   của đoạn cũ trong các thứ tự hát (đoạn mới theo màu của nhãn);
    /// - trang đầu đoạn: đổi nhãn đoạn; trùng nhãn đoạn ngay trước (và hai đoạn luôn đi liền nhau ở mọi thứ tự hát)
    ///   thì gộp lại vào đoạn trước, để chọn lại là sửa được lần tách nhầm.
    /// Trả `false` khi không đổi gì (không có trang, trang giữa đoạn mà nhãn đã đúng).
    @discardableResult
    public mutating func assignSection(_ label: GroupLabel, startingAt slideID: UUID) -> Bool {
        guard let location = location(ofSlide: slideID) else { return false }
        let group = groups[location.group]
        if location.slide > 0 {
            guard !group.label.isSameSection(as: label) else { return false }
            var head = group
            let tail = Array(head.slides[location.slide...])
            head.slides.removeSubrange(location.slide...)
            let added = SlideGroup(label: label, slides: tail)
            groups[location.group] = head
            groups.insert(added, at: location.group + 1)
            for index in arrangements.indices {
                arrangements[index].groupIDs = arrangements[index].groupIDs.flatMap { id in
                    id == group.id ? [id, added.id] : [id]
                }
            }
            return true
        }
        if location.group > 0, groups[location.group - 1].label.isSameSection(as: label),
            canMerge(groups[location.group - 1].id, with: group.id)
        {
            groups[location.group - 1].slides += group.slides
            groups.remove(at: location.group)
            for index in arrangements.indices {
                arrangements[index].groupIDs.removeAll { $0 == group.id }
            }
            return true
        }
        guard group.label != label else { return false }
        groups[location.group].label = label
        return true
    }

    /// Hai đoạn gộp được khi ở mọi thứ tự hát, `second` chỉ đứng ngay sau `first` và `first` chỉ đứng ngay trước
    /// `second`: gộp xong thứ tự hát vẫn hát đúng lời như trước.
    private func canMerge(_ first: UUID, with second: UUID) -> Bool {
        for arrangement in arrangements {
            let ids = arrangement.groupIDs
            for (index, id) in ids.enumerated() {
                if id == second, index == 0 || ids[index - 1] != first { return false }
                if id == first, index + 1 >= ids.count || ids[index + 1] != second { return false }
            }
        }
        return true
    }
}

extension GroupLabel {
    /// Cùng một đoạn theo tên hiện ra (bỏ khác biệt khoảng trắng của tên riêng).
    public func isSameSection(as other: GroupLabel) -> Bool {
        kind == other.kind && number == other.number && displayName == other.displayName
    }
}
