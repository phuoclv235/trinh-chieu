import AppKit
import CoreModel
import SwiftUI

/// "Chèn giá trị" (TD.5 PR 2, mẫu `design/service-flow.html` phần "Đồng hồ và chữ động"): danh sách thẻ chữ động theo
/// tên trên giao diện, chèn vào ô chữ đang sửa tại con trỏ; thẻ trong ô đang sửa được tô nền như viên thuốc và xoá
/// bằng một lần Backspace.
@MainActor enum DynamicTagMenu {
    struct Entry: Hashable {
        let title: String
        let tag: String
    }

    /// Ba nhóm như mẫu: giờ; đồng hồ; media và vị trí.
    static func sections() -> [[Entry]] {
        let time = [
            Entry(title: "Giờ hiện tại", tag: "clock"),
            Entry(title: "Giờ hiện tại có giây", tag: "clock:HH:mm:ss"),
            Entry(title: "Ngày", tag: "date"),
            Entry(title: "Đếm ngược tới giờ nhóm", tag: "countdown"),
        ]
        let timers = TimerState.slots.map { Entry(title: TimerNames.title($0), tag: "timer:\($0)") }
        let live = [
            Entry(title: "Video còn lại", tag: "video"),
            Entry(title: "Nhạc còn lại", tag: "audio"),
            Entry(title: "Mục đang chiếu", tag: "item"),
            Entry(title: "Mục kế tiếp", tag: "next"),
            Entry(title: "Địa chỉ câu đang chiếu", tag: "ref"),
            Entry(title: "Trang trên tổng số", tag: "slide"),
        ]
        return [time, timers, live]
    }

    static func token(_ tag: String) -> String { "{{\(tag)}}" }

    /// Các thẻ hợp lệ trong chuỗi (vị trí theo UTF-16, như `NSTextView`). Thẻ lạ và `\{{` không tính.
    static func tagRanges(in text: String) -> [NSRange] {
        guard DynamicText.mayContainTags(text), let regex = pattern else { return [] }
        let string = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: string.length)).compactMap { match in
            let range = match.range
            if range.location > 0, string.character(at: range.location - 1) == 0x5C {  // dấu "\"
                return nil
            }
            let candidate = string.substring(with: range)
            guard case .tag? = DynamicText.parse(candidate).first, DynamicText.parse(candidate).count == 1 else {
                return nil
            }
            return range
        }
    }

    /// Thẻ hợp lệ kết thúc đúng tại `location`, để Backspace xoá cả thẻ.
    static func tagRange(endingAt location: Int, in text: String) -> NSRange? {
        tagRanges(in: text).first { $0.location + $0.length == location }
    }

    private static let pattern = try? NSRegularExpression(pattern: "\\{\\{[^{}\\n]{1,32}\\}\\}")
}

/// Nút "Chèn giá trị" ở thẻ Chữ của bảng thuộc tính: đang sửa ô chữ thì chèn tại con trỏ, không thì thêm vào cuối.
struct InsertDynamicValueButton: View {
    let append: (String) -> Void

    var body: some View {
        Menu {
            ForEach(Array(DynamicTagMenu.sections().enumerated()), id: \.offset) { index, section in
                if index > 0 {
                    Divider()
                }
                ForEach(section, id: \.self) { entry in
                    Button {
                        insert(DynamicTagMenu.token(entry.tag))
                    } label: {
                        Text(verbatim: entry.title)
                    }
                }
            }
        } label: {
            Label {
                Text(verbatim: "Chèn giá trị")
            } icon: {
                Image(systemName: "clock.badge")
            }
        }
        .menuStyle(.button)
        .fixedSize()
        .help(Text(verbatim: "Chèn giờ, đếm ngược, đồng hồ, video còn lại… vào ô chữ"))
    }

    private func insert(_ token: String) {
        if EditorCanvasView.insertIntoActiveText(token) {
            return
        }
        append(token)
    }
}
