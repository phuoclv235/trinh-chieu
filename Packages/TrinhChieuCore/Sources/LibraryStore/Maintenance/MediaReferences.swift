import CoreModel
import Foundation

/// Một nơi đang dùng media (TS.3), để màn Dọn media hiện "Đang dùng ở: …".
public struct MediaReference: Sendable, Hashable {
    public enum Owner: String, Sendable, Codable, CaseIterable {
        case presentation, theme, plan, planTemplate, look, macro, mediaPlaylist, quickBoard, stagePreset
        /// Nhịp trang (TA.6): bản nhạc của nhịp.
        case pageTiming
        case draft, trashedDocument, conflictFile, liveState, settings
        /// "Phát tiếp" của một media khác (`media/<mã>.json`, trường `endAction`).
        case media
    }

    public var owner: Owner
    public var documentID: UUID?
    /// Tên tài liệu, hoặc mô tả nơi dùng khi không có tên.
    public var title: String

    public init(owner: Owner, documentID: UUID? = nil, title: String) {
        self.owner = owner
        self.documentID = documentID
        self.title = title
    }
}

/// Bộ gom mã media mà một tài liệu nhắc tới (TS.3 mục 3.1).
///
/// Không duyệt từng trường theo kiểu: mã hoá tài liệu thành JSON rồi dò mọi chuỗi có đúng dạng mã media
/// (`LibraryLayout.isValidMediaID`). Cách này không sót khi ai đó thêm trường hoặc loại hành động mới có media, và
/// dùng chung được cho tệp trên đĩa (thùng rác, tệp xung đột, bản nháp, tệp hỏng nửa chừng). Chuỗi chữ tình cờ trông
/// như mã media chỉ làm media đó được coi là đang dùng: lệch về phía an toàn.
public enum MediaReferences {
    /// Mã media có trong một tài liệu bất kỳ mã hoá được. Mã hoá lỗi: tập rỗng.
    public static func ids<T: Encodable>(in value: T) -> Set<MediaID> {
        guard let data = try? JSONEncoder().encode(value) else { return [] }
        return scan(data)
    }

    /// Media đang trên màn: các lớp, lớp Âm thanh, hàng chờ, "Phát tiếp" đổi tại chỗ, cùng mọi thứ ảnh chụp khôi phục
    /// ghi lại.
    public static func ids(in state: ShowState) -> Set<MediaID> {
        var result = ids(in: ShowSnapshot(state: state, savedAt: Date(timeIntervalSince1970: 0), appBuild: ""))
        for layer in state.layers.values {
            switch layer {
            case .media(let id, _):
                result.insert(id)
            case .background(let background, _):
                if let id = background.mediaID { result.insert(id) }
            case .slide, .input:
                break
            }
        }
        if let audio = state.audio { result.insert(audio.mediaID) }
        result.formUnion(state.audioQueue)
        if let id = state.releasedBackgroundOverride { result.insert(id) }
        for action in state.layerEndOverride.values {
            if let id = action.cueTarget { result.insert(id) }
        }
        result.formUnion(state.failedEndCue.values)
        return result
    }

    /// Dò byte JSON (hoặc JSON hỏng nửa chừng): mọi chuỗi trong ngoặc kép có đúng dạng mã media.
    public static func scan(_ data: Data) -> Set<MediaID> {
        var result: Set<MediaID> = []
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            let quote: UInt8 = 0x22
            var index = 0
            while index + 13 < count {
                guard bytes[index] == quote, bytes[index + 13] == quote else {
                    index += 1
                    continue
                }
                if isMediaID(bytes, from: index + 1) {
                    let slice = UnsafeBufferPointer(rebasing: bytes[(index + 1)..<(index + 13)])
                    result.insert(MediaID(String(decoding: slice, as: UTF8.self)))
                    index += 14
                } else {
                    index += 1
                }
            }
        }
        return result
    }

    /// Đầu tệp trông như JSON (`{` hoặc `[` sau khoảng trắng, có thể có BOM). Không phải thì tệp không quét được.
    public static func looksLikeJSON(_ data: Data) -> Bool {
        var iterator = data.makeIterator()
        var position = 0
        while let byte = iterator.next() {
            position += 1
            if position <= 3, byte == 0xEF || byte == 0xBB || byte == 0xBF { continue }
            switch byte {
            case 0x20, 0x09, 0x0A, 0x0D:
                continue
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                return true
            default:
                return false
            }
        }
        return false
    }

    /// 12 ký tự hex thường, hoặc `l-` + 10 ký tự hex thường (cùng quy tắc `LibraryLayout.isValidMediaID`).
    private static func isMediaID(_ bytes: UnsafeBufferPointer<UInt8>, from start: Int) -> Bool {
        func isHex(_ byte: UInt8) -> Bool {
            (byte >= 0x30 && byte <= 0x39) || (byte >= 0x61 && byte <= 0x66)
        }
        if bytes[start] == UInt8(ascii: "l"), bytes[start + 1] == UInt8(ascii: "-") {
            for offset in 2..<12 where !isHex(bytes[start + offset]) { return false }
            return true
        }
        for offset in 0..<12 where !isHex(bytes[start + offset]) { return false }
        return true
    }
}
