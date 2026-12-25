import CoreGraphics
import CoreModel
import Foundation
import Metal
import os

/// Khoá của một khối chữ đã dựng: toàn bộ `TextBlock` cùng kích thước khung theo điểm ảnh đầu ra.
struct TextBlockKey: Hashable, Sendable {
    let string: String
    let style: ResolvedTextStyle
    let autoFit: AutoFit
    let maxLines: Int?
    let pixelWidth: Int
    let pixelHeight: Int
    let scale: Double
    /// Dòng phụ đề (lớp `message`, TP.5 PR 2): nằm trong ngăn riêng có trần, vẽ ở hàng đợi ưu tiên thấp hơn, để
    /// phụ đề đổi vài lần mỗi giây suốt buổi nhóm không đẩy chữ trang chiếu, ảnh ra khỏi đệm.
    let caption: Bool

    init(_ block: TextBlock, pixelWidth: Int, pixelHeight: Int, scale: Double, caption: Bool = false) {
        string = block.string
        style = block.style
        autoFit = block.autoFit
        maxLines = block.maxLines
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.scale = scale
        self.caption = caption
    }

    /// Ô chữ của khoá: mọi thứ trừ nội dung chữ. Đồng hồ, đếm ngược, bộ đếm giờ vẽ chữ mới vào cùng một ô mỗi giây.
    var slot: TextSlot {
        TextSlot(
            style: style, autoFit: autoFit, maxLines: maxLines, pixelWidth: pixelWidth, pixelHeight: pixelHeight,
            scale: scale)
    }

    var block: TextBlock {
        TextBlock(string: string, style: style, autoFit: autoFit, maxLines: maxLines)
    }
}

/// Khoá của một ảnh đã giải mã: mã media và kích thước giải mã (suy từ khung và cách đặt).
struct ImageKey: Hashable, Sendable {
    let media: MediaID
    let pixelWidth: Int
    let pixelHeight: Int
    let fit: ContentFit
}

/// Thứ cần có texture để vẽ.
/// Kiểu chữ và cỡ ô của một khoá chữ, không kể nội dung (``TextBlockKey/slot``).
struct TextSlot: Hashable, Sendable {
    let style: ResolvedTextStyle
    let autoFit: AutoFit
    let maxLines: Int?
    let pixelWidth: Int
    let pixelHeight: Int
    let scale: Double
}

enum TextureKey: Hashable, Sendable {
    case color(RGBA)
    case text(TextBlockKey)
    case image(ImageKey)
}

/// Texture đã sẵn cùng thông tin phụ (ví dụ phần chừa quanh chữ).
struct CachedTexture: @unchecked Sendable {
    let texture: any MTLTexture
    /// Điểm ảnh chừa thêm mỗi phía quanh khung (chỉ chữ dùng).
    let padding: Int
    /// Chữ bị cắt dòng cuối vì vẫn tràn sau khi co.
    let truncated: Bool
    /// Dải hàng của từng dòng chữ trong texture (TE.1), trên xuống; rỗng với màu, ảnh, phụ đề.
    var lineBands: [ClosedRange<Int>] = []

    var cost: Int { texture.width * texture.height * 4 }
}

/// Kết quả hỏi texture.
enum TextureLookup {
    case ready(CachedTexture)
    /// Đang dựng trên hàng đợi nền.
    case pending
    /// Nguồn lỗi (tệp mất, giải mã hỏng). Lớp vẫn hiện, bỏ qua phần tử này.
    case failed
}

/// Đệm texture cho chữ, ảnh và màu. Giới hạn theo dung lượng, bỏ phần dùng lâu nhất trước.
///
/// Vòng vẽ chỉ hỏi và không bao giờ chờ: chưa có thì xếp lịch dựng trên hàng đợi nền và trả `.pending`.
/// Dựng ngoài màn hình (`renderOffscreen`) thì dựng ngay trên luồng gọi.
final class TextureCache: Sendable {
    /// Giới hạn mặc định: 512 MB.
    static let defaultByteLimit = 512 * 1024 * 1024
    /// Nguồn lỗi được thử lại sau khoảng này (tệp có thể được chép lại vào thư viện).
    static let failureRetryInterval: TimeInterval = 5
    /// Trần ngăn dòng phụ đề (TP.5 PR 2): 64 dòng, 48 MB cho mỗi đầu ra, ba đầu ra (Màn LED, Cửa sổ phát, màn nhắc).
    static let captionEntryLimit = 64 * 3
    static let captionByteLimit = 48 * 1024 * 1024 * 3
    /// Trần số chữ khác nhau đã dựng cho cùng một ô (cùng kiểu chữ, cùng cỡ). Đồng hồ `HH:mm:ss`, đếm ngược, bộ đếm giờ
    /// đổi chữ mỗi giây: trước đây mỗi giây giữ thêm một texture (khoảng 80 KB) tới khi chạm trần 512 MB, bộ nhớ đồ hoạ
    /// tăng đều khoảng 5 MB mỗi phút dù không ai bấm gì (đo trên Mac Studio 25/12, B5). Một bài hát dài dùng chung một ô
    /// cho mọi trang vẫn giữ đủ 32 trang gần nhất.
    static let textSlotLimit = 32
    /// Vẽ một dòng phụ đề lâu hơn chừng này là chậm: ghi cảnh báo, tối đa một lần mỗi ``slowCaptionLogInterval``.
    static let slowCaptionLine: TimeInterval = 0.1
    static let slowCaptionLogInterval: TimeInterval = 60

    private enum Entry {
        case ready(CachedTexture, lastUse: UInt64)
        case pending
        case failed(at: Date)
    }

    private struct State: @unchecked Sendable {
        var entries: [TextureKey: Entry] = [:]
        var bytes = 0
        var clock: UInt64 = 0
        /// Số dòng phụ đề đã dựng xong và dung lượng của chúng (một phần của `bytes`).
        var captionCount = 0
        var captionBytes = 0
        /// Lần gần nhất ghi cảnh báo dòng phụ đề vẽ chậm.
        var slowCaptionLoggedAt: Date?
    }

    private let device: UncheckedSendableBox<any MTLDevice>
    private let mediaLocator: any MediaLocator
    private let byteLimit: Int
    private let health: SourceHealth?
    /// Đọc tệp ảnh có thời hạn: ổ treo không giữ luồng của hàng đợi ảnh quá `imageReader.timeout` giây.
    private let imageReader: BoundedFileReader
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let textQueue = DispatchQueue(label: "TrinhChieu.TextureCache.text", qos: .userInitiated)
    /// Dòng phụ đề: hàng riêng, ưu tiên thấp hơn chữ trang chiếu; vòng dựng hình không bao giờ chờ.
    private let captionQueue = DispatchQueue(label: "TrinhChieu.TextureCache.caption", qos: .utility)
    private let imageQueue = DispatchQueue(
        label: "TrinhChieu.TextureCache.image",
        qos: .userInitiated,
        attributes: .concurrent
    )
    private let logger = Logger(.render, "TextureCache")

    init(
        device: any MTLDevice,
        mediaLocator: any MediaLocator,
        byteLimit: Int = TextureCache.defaultByteLimit,
        health: SourceHealth? = nil,
        imageReader: BoundedFileReader = MediaFileAccess.images
    ) {
        self.device = UncheckedSendableBox(device)
        self.mediaLocator = mediaLocator
        self.byteLimit = byteLimit
        self.health = health
        self.imageReader = imageReader
    }

    /// Dung lượng texture đang giữ (byte).
    var byteCount: Int { state.withLock { $0.bytes } }

    /// Hỏi texture cho `key`. `blocking` dựng ngay trên luồng gọi khi chưa có.
    func lookup(_ key: TextureKey, blocking: Bool) -> TextureLookup {
        enum Decision: Sendable {
            case found(UncheckedSendableBox<CachedTexture>)
            case wait
            case fail
            case produceNow
            case schedule
        }
        let now = Date()
        let decision: Decision = state.withLock { state in
            state.clock += 1
            switch state.entries[key] {
            case .ready(let cached, _):
                state.entries[key] = .ready(cached, lastUse: state.clock)
                return .found(UncheckedSendableBox(cached))
            case .pending:
                return blocking ? .produceNow : .wait
            case .failed(let at) where now.timeIntervalSince(at) < Self.failureRetryInterval:
                return .fail
            case .failed, nil:
                if blocking { return .produceNow }
                state.entries[key] = .pending
                return .schedule
            }
        }
        switch decision {
        case .found(let box):
            return .ready(box.value)
        case .wait:
            return .pending
        case .fail:
            return .failed
        case .produceNow:
            let made = produce(key)
            store(key, made)
            return made.map { .ready($0) } ?? .failed
        case .schedule:
            let queue: DispatchQueue
            switch key {
            case .image: queue = imageQueue
            case .text(let text) where text.caption: queue = captionQueue
            case .text, .color: queue = textQueue
            }
            queue.async { [self] in
                store(key, produce(key))
            }
            return .pending
        }
    }

    private func store(_ key: TextureKey, _ made: CachedTexture?) {
        let box = UncheckedSendableBox(made)
        let isCaption = Self.isCaption(key)
        let failedKey = state.withLock { state -> Bool in
            if case .ready(let old, _) = state.entries[key] {
                state.bytes -= old.cost
                if isCaption {
                    state.captionCount -= 1
                    state.captionBytes -= old.cost
                }
            }
            guard let made = box.value else {
                state.entries[key] = .failed(at: Date())
                return true
            }
            state.clock += 1
            state.entries[key] = .ready(made, lastUse: state.clock)
            state.bytes += made.cost
            if isCaption {
                state.captionCount += 1
                state.captionBytes += made.cost
                evictCaptionsIfNeeded(&state, keep: key)
            } else if case .text(let text) = key {
                evictTextSlotIfNeeded(&state, slot: text.slot, keep: key)
            }
            evictIfNeeded(&state, keep: key)
            return false
        }
        if failedKey {
            logger.warning("Không dựng được texture cho \(String(describing: key), privacy: .private)")
        }
    }

    /// Bỏ các texture dùng lâu nhất tới khi dưới giới hạn. Lớp đang hiện tự giữ texture của nó,
    /// nên bỏ khỏi đệm không làm mất hình trên màn.
    private func evictIfNeeded(_ state: inout State, keep: TextureKey) {
        guard state.bytes > byteLimit else { return }
        var candidates: [(key: TextureKey, lastUse: UInt64, cost: Int)] = []
        for (key, entry) in state.entries where key != keep {
            if case .ready(let cached, let lastUse) = entry {
                candidates.append((key, lastUse, cached.cost))
            }
        }
        candidates.sort { $0.lastUse < $1.lastUse }
        for candidate in candidates {
            guard state.bytes > byteLimit else { break }
            state.entries[candidate.key] = nil
            state.bytes -= candidate.cost
            if Self.isCaption(candidate.key) {
                state.captionCount -= 1
                state.captionBytes -= candidate.cost
            }
        }
    }

    /// Ngăn dòng phụ đề vượt trần: bỏ dòng lâu không dùng nhất trước. Dòng đang trên màn nằm trong lớp đang hiện nên
    /// không mất hình; dòng cũ trượt lên vẫn còn trong đệm vì vừa được dùng.
    private func evictCaptionsIfNeeded(_ state: inout State, keep: TextureKey) {
        guard state.captionCount > Self.captionEntryLimit || state.captionBytes > Self.captionByteLimit else { return }
        var candidates: [(key: TextureKey, lastUse: UInt64, cost: Int)] = []
        for (key, entry) in state.entries where key != keep && Self.isCaption(key) {
            if case .ready(let cached, let lastUse) = entry {
                candidates.append((key, lastUse, cached.cost))
            }
        }
        candidates.sort { $0.lastUse < $1.lastUse }
        for candidate in candidates {
            guard state.captionCount > Self.captionEntryLimit || state.captionBytes > Self.captionByteLimit else {
                break
            }
            state.entries[candidate.key] = nil
            state.bytes -= candidate.cost
            state.captionCount -= 1
            state.captionBytes -= candidate.cost
        }
    }

    /// Giữ tối đa ``textSlotLimit`` chữ đã dựng cho mỗi ô; bỏ chữ lâu không dùng nhất trước. Chữ đang trên màn nằm
    /// trong lớp đang hiện nên không mất hình.
    private func evictTextSlotIfNeeded(_ state: inout State, slot: TextSlot, keep: TextureKey) {
        var candidates: [(key: TextureKey, lastUse: UInt64, cost: Int)] = []
        for (key, entry) in state.entries where key != keep {
            guard case .text(let text) = key, !text.caption, text.slot == slot,
                case .ready(let cached, let lastUse) = entry
            else { continue }
            candidates.append((key, lastUse, cached.cost))
        }
        // `keep` cũng ở ô này: còn chỗ cho `textSlotLimit - 1` chữ khác.
        let excess = candidates.count - (Self.textSlotLimit - 1)
        guard excess > 0 else { return }
        candidates.sort { $0.lastUse < $1.lastUse }
        for candidate in candidates.prefix(excess) {
            state.entries[candidate.key] = nil
            state.bytes -= candidate.cost
        }
    }

    /// Số chữ đã dựng đang giữ cho ô của `key` (để test).
    func textCount(inSlotOf key: TextBlockKey) -> Int {
        state.withLock { state in
            state.entries.reduce(0) { count, pair in
                guard case .text(let text) = pair.key, text.slot == key.slot, case .ready = pair.value else {
                    return count
                }
                return count + 1
            }
        }
    }

    /// Xoá sạch ngăn dòng phụ đề (tắt phiên dịch). Dòng đang vẽ dở ở nền về sau vẫn được nhận như dòng mới.
    func purgeCaptions() {
        state.withLock { state in
            for (key, entry) in state.entries where Self.isCaption(key) {
                if case .ready(let cached, _) = entry {
                    state.bytes -= cached.cost
                }
                if case .pending = entry { continue }
                state.entries[key] = nil
            }
            state.captionCount = 0
            state.captionBytes = 0
        }
    }

    private static func isCaption(_ key: TextureKey) -> Bool {
        if case .text(let text) = key { return text.caption }
        return false
    }

    /// Dòng phụ đề vẽ chậm (chữ rất dài, phông dự phòng): vẫn dùng kết quả, cảnh báo tối đa một lần mỗi phút để nhật ký
    /// không dồn khi phụ đề chạy cả giờ.
    private func noteCaptionTime(_ seconds: TimeInterval) {
        guard seconds > Self.slowCaptionLine else { return }
        let now = Date()
        let shouldLog = state.withLock { state -> Bool in
            if let last = state.slowCaptionLoggedAt, now.timeIntervalSince(last) < Self.slowCaptionLogInterval {
                return false
            }
            state.slowCaptionLoggedAt = now
            return true
        }
        if shouldLog {
            let milliseconds = Int((seconds * 1_000).rounded())
            logger.warning("Dòng phụ đề vẽ chậm: \(milliseconds, privacy: .public) ms")
        }
    }

    private func produce(_ key: TextureKey) -> CachedTexture? {
        let device = device.value
        switch key {
        case .color(let color):
            let bitmap = BGRABitmap(width: 1, height: 1, bytesPerRow: 4, pixels: color.premultipliedBGRA)
            return TextRasterizer.makeTexture(bitmap, device: device).map {
                CachedTexture(texture: $0, padding: 0, truncated: false)
            }
        case .text(let textKey):
            let started = Date()
            let result = TextRenderer.render(
                textKey.block,
                frameSize: CGSize(width: textKey.pixelWidth, height: textKey.pixelHeight),
                scale: textKey.scale
            )
            if textKey.caption {
                noteCaptionTime(Date().timeIntervalSince(started))
            }
            if result.truncated {
                logger.warning("Chữ tràn khung sau khi co, đã cắt dòng cuối: \(textKey.string, privacy: .private)")
                health?.report(.textTruncated, message: UIText.t("Chữ tràn khung sau khi co, đã cắt dòng cuối"))
            }
            if result.usedFallbackFont {
                let family = textKey.style.fontFamily
                health?.report(
                    .fontMissing(family), message: UIText.s("Không có phông %@, đã dùng phông hệ thống", "\(family)"))
            }
            // Tách dòng cho hiệu ứng chữ (TE.1): một lượt đọc bitmap ở luồng nền, phụ đề không cần.
            let bands =
                textKey.caption
                ? []
                : TextLineBands.detect(
                    rowInk: result.bitmap.rowMaxAlpha(),
                    lineHeight: textKey.style.fontSize * max(1, textKey.style.lineHeight) * textKey.scale)
            return TextRasterizer.makeTexture(result.bitmap, device: device).map {
                CachedTexture(
                    texture: $0, padding: result.padding, truncated: result.truncated, lineBands: bands)
            }
        case .image(let imageKey):
            guard let url = mediaLocator.url(for: imageKey.media) else {
                health?.report(.imageFailed(imageKey.media), message: UIText.t("Không mở được ảnh"))
                return nil
            }
            // Đọc cả tệp qua bộ đọc có thời hạn rồi giải mã trong bộ nhớ: ổ NAS treo chỉ làm ảnh này hỏng (lớp giữ
            // khung cuối, thử lại sau `failureRetryInterval`), không giữ luồng nền mãi mãi.
            let data: Data
            switch imageReader.readNow(url) {
            case .success(let read):
                data = read
            case .failure(let error):
                health?.report(.imageFailed(imageKey.media), message: MediaFileAccess.imageMessage(for: error))
                return nil
            }
            guard
                let bitmap = ImageLoader.load(
                    data: data,
                    frame: CGSize(width: imageKey.pixelWidth, height: imageKey.pixelHeight),
                    fit: imageKey.fit
                )
            else {
                health?.report(.imageFailed(imageKey.media), message: UIText.t("Không mở được ảnh"))
                return nil
            }
            return TextRasterizer.makeTexture(bitmap, device: device).map {
                CachedTexture(texture: $0, padding: 0, truncated: false)
            }
        }
    }
}
