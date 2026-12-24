import CoreModel
import Foundation
import VietText

/// Thứ tự tên tệp kiểu Finder (TN.1): số so theo giá trị (`anh-2` trước `anh-10`), chữ không phân biệt hoa thường
/// và dấu. Thứ tự hệ thống đưa vào khi kéo thả không ổn định nên mọi loạt ảnh đều xếp lại bằng hàm này.
public enum NaturalFileOrder {
    /// `a` đứng trước `b`.
    public static func precedes(_ a: String, _ b: String) -> Bool {
        compare(a, b) == .orderedAscending
    }

    /// So hai tên tệp. Hai tên khác nhau không bao giờ bằng nhau (hoà thì so nguyên văn để thứ tự ổn định).
    public static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let left = tokens(a)
        let right = tokens(b)
        for (l, r) in zip(left, right) {
            let result = compare(l, r)
            if result != .orderedSame { return result }
        }
        if left.count != right.count {
            return left.count < right.count ? .orderedAscending : .orderedDescending
        }
        if a == b { return .orderedSame }
        return a < b ? .orderedAscending : .orderedDescending
    }

    /// Xếp các tệp theo tên (thành phần cuối của đường dẫn).
    public static func sorted(_ urls: [URL]) -> [URL] {
        urls.sorted { precedes($0.lastPathComponent, $1.lastPathComponent) }
    }

    enum Token: Equatable {
        /// Dãy chữ số: giá trị bỏ số 0 đầu (so độ dài rồi so chữ, không tràn số).
        case number(String)
        /// Dãy không phải chữ số, đã bỏ dấu và chữ hoa.
        case text(String)
    }

    static func tokens(_ name: String) -> [Token] {
        var result: [Token] = []
        var current = ""
        var inDigits = false
        func flush() {
            guard !current.isEmpty else { return }
            if inDigits {
                let trimmed = current.drop { $0 == "0" }
                result.append(.number(trimmed.isEmpty ? "0" : String(trimmed)))
            } else {
                result.append(.text(VietText.fold(current)))
            }
            current = ""
        }
        for character in name {
            let isDigit = character.isASCII && character.isNumber
            if isDigit != inDigits {
                flush()
                inDigits = isDigit
            }
            current.append(character)
        }
        flush()
        return result
    }

    private static func compare(_ l: Token, _ r: Token) -> ComparisonResult {
        switch (l, r) {
        case (.number(let a), .number(let b)):
            if a.count != b.count { return a.count < b.count ? .orderedAscending : .orderedDescending }
            if a == b { return .orderedSame }
            return a < b ? .orderedAscending : .orderedDescending
        case (.text(let a), .text(let b)):
            if a == b { return .orderedSame }
            return a < b ? .orderedAscending : .orderedDescending
        case (.number, .text):
            return .orderedAscending
        case (.text, .number):
            return .orderedDescending
        }
    }
}

/// Một loạt ảnh kéo thả hoặc chọn để thành trang chiếu (TN.1 mục 2).
public struct ImageBatch: Sendable, Hashable {
    /// Số ảnh tối đa một lần; thừa thì bỏ phần sau và báo.
    public static let maxImages = 300
    /// Ảnh theo thứ tự tên, tối đa ``maxImages``.
    public var images: [URL]
    /// Tệp không phải ảnh trong loạt thả (lời, PDF, PPTX, video...), giữ thứ tự đưa vào; người gọi tự chuyển tiếp.
    public var others: [URL]
    /// Tên thư mục khi mọi ảnh cùng nằm trong một thư mục được thả vào.
    public var folderName: String?
    /// Số ảnh bị bỏ vì vượt ``maxImages``.
    public var droppedCount: Int

    public init(images: [URL], others: [URL] = [], folderName: String? = nil, droppedCount: Int = 0) {
        self.images = images
        self.others = others
        self.folderName = folderName
        self.droppedCount = droppedCount
    }

    public static func isImage(_ url: URL) -> Bool {
        // Cùng danh sách đuôi ảnh mà thư viện nhận (`MediaKind`).
        MediaKind(fileExtension: url.pathExtension) == .image
    }

    /// Gom loạt tệp thả vào: thư mục lấy ảnh trực tiếp bên trong (không đi sâu, bỏ tệp ẩn), ảnh xếp theo tên kiểu
    /// Finder. Thư mục không đọc được thì bỏ qua. Chỉ liệt kê tên, không mở tệp ảnh.
    public static func collect(_ urls: [URL], fileManager: FileManager = .default) -> ImageBatch {
        var images: [URL] = []
        var others: [URL] = []
        var folders: [String] = []
        var looseImages = false
        for url in urls {
            var isDirectory: ObjCBool = false
            let exists = url.isFileURL && fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
            if exists, isDirectory.boolValue {
                let children =
                    (try? fileManager.contentsOfDirectory(
                        at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                let found = children.filter(isImage)
                if !found.isEmpty {
                    images.append(contentsOf: NaturalFileOrder.sorted(found))
                    folders.append(url.lastPathComponent)
                }
            } else if isImage(url) {
                images.append(url)
                looseImages = true
            } else {
                others.append(url)
            }
        }
        // Ảnh rời xếp theo tên; ảnh từ nhiều thư mục giữ thứ tự thư mục rồi tên.
        if looseImages && folders.isEmpty {
            images = NaturalFileOrder.sorted(images)
        }
        let folderName = (folders.count == 1 && !looseImages) ? folders[0] : nil
        let dropped = max(0, images.count - maxImages)
        return ImageBatch(
            images: Array(images.prefix(maxImages)), others: others, folderName: folderName, droppedCount: dropped)
    }

    /// Tên bộ trình chiếu: một ảnh là tên ảnh; cả loạt từ một thư mục là "<thư mục> (n ảnh)"; còn lại "Ảnh (n)".
    public var presentationTitle: String {
        Self.presentationTitle(imageNames: images.map(\.lastPathComponent), folderName: folderName)
    }

    public static func presentationTitle(imageNames: [String], folderName: String?) -> String {
        if imageNames.count == 1, folderName == nil {
            return imageNames[0].deletingFileExtension
        }
        if let folderName, !folderName.isEmpty {
            return UIText.s("%@ (%@ ảnh)", "\(folderName)", "\(imageNames.count)")
        }
        return UIText.s("Ảnh (%@)", "\(imageNames.count)")
    }

    /// Tên trang của một ảnh: tên tệp bỏ đuôi.
    public static func slideLabel(for url: URL) -> String {
        url.lastPathComponent.deletingFileExtension
    }
}
