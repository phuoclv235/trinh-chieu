import Foundation

/// Tạo, nhân bản, đổi loại bộ ở kệ Nội dung (T1.26 mục 3.2). Hàm thuần; hoàn tác do `DocumentEditor` lo.
extension Presentation {
    /// Tên mặc định của bộ Nội dung mới: "Thông báo Chúa Nhật 20/12". "Khác" thì "Nội dung Chúa Nhật 20/12".
    public static func defaultContentTitle(
        category: PresentationCategory?, now: Date = Date(), calendar: Calendar = .current
    ) -> String {
        let name: String
        switch category {
        case .announcement: name = UIText.t("Thông báo")
        case .sermon: name = UIText.t("Bài giảng")
        case .talk: name = UIText.t("Trình bày")
        case nil: name = UIText.t("Nội dung")
        }
        return UIText.s("%@ Chúa Nhật %@", "\(name)", "\(sundayLabel(now: now, calendar: calendar))")
    }

    /// Bộ Nội dung trống loại `category` (như `newGeneric`); `title` `nil` thì dùng ``defaultContentTitle``.
    public static func newContent(
        category: PresentationCategory?, title: String? = nil, now: Date = Date(), calendar: Calendar = .current
    ) -> Presentation {
        var presentation = newGeneric(
            title: title ?? defaultContentTitle(category: category, now: now, calendar: calendar), now: now)
        presentation.category = category
        return presentation
    }

    /// Đổi loại nội dung. Bài hát thì không làm gì.
    public mutating func setCategory(_ category: PresentationCategory?) {
        guard kind == .generic else { return }
        self.category = category
    }

    /// "Chuyển thành Bài hát…": bỏ loại và Giữ lâu dài, thêm thông tin bài hát và thứ tự hát "Mặc định" khi chưa có.
    public mutating func convertToSong() {
        guard kind == .generic else { return }
        kind = .song
        category = nil
        pinned = false
        if song == nil { song = SongInfo() }
        if arrangements.isEmpty {
            let arrangement = Arrangement(name: UIText.t("Mặc định"), groupIDs: groups.map(\.id))
            arrangements = [arrangement]
            activeArrangementID = arrangement.id
        }
    }

    /// "Nhân bản cho tuần này": bản sao mã mới (bộ, đoạn, trang, thứ tự hát), tên mang ngày Chúa Nhật sắp tới,
    /// không Giữ lâu dài, giữ loại.
    public func duplicatedForThisWeek(
        id: UUID = UUID(), now: Date = Date(), calendar: Calendar = .current
    ) -> Presentation {
        var copy = self
        copy.id = id
        copy.createdAt = now
        copy.modifiedAt = now
        copy.pinned = false
        copy.title = Self.retitled(title, sunday: Self.sundayLabel(now: now, calendar: calendar))
        var groupMap: [UUID: UUID] = [:]
        copy.groups = groups.map { group in
            var newGroup = group
            newGroup.id = UUID()
            newGroup.slides = group.slides.map { $0.copyWithNewIDs() }
            groupMap[group.id] = newGroup.id
            return newGroup
        }
        var arrangementMap: [UUID: UUID] = [:]
        copy.arrangements = arrangements.map { arrangement in
            var newArrangement = arrangement
            newArrangement.id = UUID()
            newArrangement.groupIDs = arrangement.groupIDs.compactMap { groupMap[$0] }
            arrangementMap[arrangement.id] = newArrangement.id
            return newArrangement
        }
        copy.activeArrangementID = activeArrangementID.flatMap { arrangementMap[$0] }
        return copy
    }

    /// "20/12" của Chúa Nhật sắp tới.
    static func sundayLabel(now: Date, calendar: Calendar) -> String {
        let sunday = ContentShelf.upcomingSunday(now: now, calendar: calendar)
        let day = calendar.component(.day, from: sunday)
        let month = calendar.component(.month, from: sunday)
        return twoDigits(day) + "/" + twoDigits(month)
    }

    /// Thay ngày `dd/MM` cuối cùng trong tên bằng `sunday`; không có thì thêm " · Chúa Nhật dd/MM".
    static func retitled(_ title: String, sunday: String) -> String {
        let chars = Array(title)
        var index = chars.count - 1
        while index >= 0 {
            if chars[index] == "/", let range = dateRange(in: chars, slash: index) {
                return String(chars[..<range.lowerBound]) + sunday + String(chars[range.upperBound...])
            }
            index -= 1
        }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty
            ? UIText.s("Chúa Nhật %@", "\(sunday)") : UIText.s("%@ · Chúa Nhật %@", "\(trimmed)", "\(sunday)")
    }

    /// Khoảng `d{1,2}/d{1,2}` quanh dấu `/` ở `slash`, không dính chữ số hay `/` khác hai bên.
    private static func dateRange(in chars: [Character], slash: Int) -> Range<Int>? {
        func isDigit(_ i: Int) -> Bool { i >= 0 && i < chars.count && chars[i].isASCII && chars[i].isNumber }
        var start = slash
        while start - 1 >= 0, isDigit(start - 1), slash - start < 2 { start -= 1 }
        var end = slash + 1
        while isDigit(end), end - slash - 1 < 2 { end += 1 }
        let before = slash - start
        let after = end - slash - 1
        guard (1...2).contains(before), (1...2).contains(after) else { return nil }
        if isDigit(start - 1) || isDigit(end) { return nil }
        if start - 1 >= 0, chars[start - 1] == "/" { return nil }
        if end < chars.count, chars[end] == "/" { return nil }
        return start..<end
    }

    private static func twoDigits(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
