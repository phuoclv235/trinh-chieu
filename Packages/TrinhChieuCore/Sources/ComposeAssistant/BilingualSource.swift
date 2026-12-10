import CoreModel
import Foundation
import Importers

/// Lời gửi cho lớp AI "Sắp song ngữ bằng AI" (TA.2 mục 8): các dòng lời đã làm sạch theo luật, mỗi dòng tách thành
/// từ theo dấu cách. AI chỉ trả về vị trí từ, nên hệ thống dựng lại chữ từ chính các từ này.
///
/// Lời Việt giữ các đoạn luật đã nhận (tên đoạn là gợi ý cho AI); lời Anh là một dãy dòng theo thứ tự hát.
public struct BilingualSource: Sendable, Hashable {
    public struct Section: Sendable, Hashable {
        public var label: GroupLabel
        /// Mỗi dòng là các từ của nó; không có dòng rỗng.
        public var lines: [[String]]

        public init(label: GroupLabel, lines: [[String]]) {
            self.label = label
            self.lines = lines.filter { !$0.isEmpty }
        }
    }

    public var vietnamese: [Section]
    /// Rỗng khi không có lời Anh.
    public var english: [[String]]

    public init(vietnamese: [Section], english: [[String]]) {
        self.vietnamese = vietnamese.filter { !$0.lines.isEmpty }
        self.english = english.filter { !$0.isEmpty }
    }

    /// Từ bản nháp theo luật (một ô dán, có thể lẫn hai thứ tiếng): lời chính của các trang là lời Việt theo đoạn,
    /// lời dịch (sau dòng `//`) nối theo thứ tự đoạn là lời Anh. Đoạn lặp trong thứ tự hát chỉ gửi một lần.
    public init(draft: LyricsDraft) {
        var sections: [Section] = []
        var english: [[String]] = []
        for section in draft.lyrics.sections {
            var lines: [[String]] = []
            for page in section.slides {
                let unit = PageUnit(text: page)
                lines += unit.main.map(Self.words)
                english += unit.translation.map(Self.words)
            }
            sections.append(Section(label: section.label, lines: lines))
        }
        self.init(vietnamese: sections, english: english)
    }

    /// Từ hai ô dán riêng: lời Việt và lời Anh. Mỗi ô qua đúng các bước làm sạch của luật (hợp âm, dấu lặp, đường dẫn,
    /// nhãn đoạn), không ngắt dòng dài (AI tự ngắt). Ô Việt mà lẫn lời dịch `//` và ô Anh trống thì lấy lời dịch đó.
    public init(vietnamese: String, english: String, options: LyricsComposeOptions = .init()) {
        var settings = options.validated
        settings.breakLongLines = false
        let main = LyricsComposer.compose(vietnamese, options: settings)
        let fromMain = BilingualSource(draft: main)
        guard !english.allSatisfy(\.isWhitespace) else {
            self = fromMain
            return
        }
        let translation = BilingualSource(draft: LyricsComposer.compose(english, options: settings))
        // Ô Anh chỉ có lời Anh: lời chính và lời dịch (nếu có) của nó đều là lời Anh, theo thứ tự đoạn.
        let englishLines = translation.vietnamese.flatMap(\.lines) + translation.english
        self.init(vietnamese: fromMain.vietnamese, english: englishLines)
    }

    /// Có lời Anh để ghép cặp.
    public var hasEnglish: Bool { !english.isEmpty }

    /// Không có từ nào để sắp.
    public var isEmpty: Bool { vietnamese.isEmpty }

    /// Số dòng lời Việt (các dòng đánh số V1, V2… liên tục qua các đoạn).
    public var vietnameseLines: [[String]] { vietnamese.flatMap(\.lines) }

    /// Tổng số từ cả hai thứ tiếng.
    public var wordCount: Int {
        vietnamese.reduce(0) { $0 + $1.lines.reduce(0) { $0 + $1.count } } + english.reduce(0) { $0 + $1.count }
    }

    /// Tách theo dấu cách (dòng đã làm sạch: khoảng trắng lạ đã đổi thành dấu cách).
    static func words(_ line: String) -> [String] {
        line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }
}
