import Foundation

/// Mục trỏ tới bài, media, bản dịch Kinh Thánh không còn (mức Chặn).
public struct MissingContentCheck: PreflightCheck {
    public let name = "content"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var findings: [PreflightFinding] = []
        for entry in content.items {
            let itemID = entry.id
            switch entry.item {
            case .presentation(let item) where entry.sequence == nil:
                findings.append(
                    PreflightFinding(
                        kind: .missingDocument, severity: .blocking, planItemID: itemID,
                        subject: item.presentationID.uuidString))
            case .scripture(let item) where entry.sequence == nil:
                if let translations = content.translations, !translations.contains(item.translation) {
                    findings.append(
                        PreflightFinding(
                            kind: .missingTranslation, severity: .blocking, planItemID: itemID,
                            subject: item.translation))
                } else {
                    findings.append(
                        PreflightFinding(
                            kind: .unresolvedReference, severity: .blocking, planItemID: itemID,
                            subject: item.reference))
                }
            default:
                break
            }
            for use in entry.media where use.url == nil {
                findings.append(
                    PreflightFinding(
                        kind: .missingMedia, severity: .blocking, planItemID: itemID, subject: use.mediaID.rawValue))
            }
        }
        return findings
    }
}

/// Media có trong thư viện mà tệp trên đĩa thiếu hoặc 0 byte (ổ NAS chưa gắn, tệp bị xoá bằng Finder). Đọc đĩa ở nền,
/// dừng khi bị huỷ.
public struct MediaFileCheck: PreflightCheck {
    public let name = "media-files"
    /// Hỏi kích thước tệp ở luồng riêng, mỗi lần tối đa 3 giây. Ổ NAS treo không làm phép kiểm treo theo: lần hỏi đầu
    /// quá hạn, các tệp còn lại trên ổ đó báo thiếu ngay (dò lỗi 25/12, R4).
    private let probe: BoundedFileReader

    public init() {
        self.init(timeout: 3, size: Self.fileSize)
    }

    /// `size` thay được trong test (ổ treo).
    init(timeout: Double, size: @escaping @Sendable (URL) -> Int64) {
        probe = BoundedFileReader(timeout: timeout, maxBytes: 1) { url in
            size(url) > 0 ? Data([1]) : Data()
        }
    }

    /// Có tệp khác rỗng ở `url` không, trả về trong thời hạn.
    func hasContent(_ url: URL) async -> Bool {
        if case .success(let data) = await probe.read(url) {
            return !data.isEmpty
        }
        return false
    }

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var findings: [PreflightFinding] = []
        var present: [URL: Bool] = [:]
        for entry in content.items {
            for use in entry.media {
                try Task.checkCancellation()
                guard let url = use.url else {
                    continue
                }
                let found: Bool
                if let known = present[url] {
                    found = known
                } else {
                    found = await hasContent(url)
                }
                present[url] = found
                if !found {
                    findings.append(
                        PreflightFinding(
                            kind: .missingMediaFile, severity: .blocking, planItemID: entry.id,
                            subject: url.path))
                }
            }
        }
        return findings
    }

    /// Kích thước tệp; thiếu, không đọc được hoặc là thư mục: 0.
    static func fileSize(_ url: URL) -> Int64 {
        // `URL` giữ đệm thuộc tính trên Mac: bỏ đệm để lần kiểm lại thấy tệp vừa xoá hay vừa gắn ổ.
        var fresh = url
        fresh.removeAllCachedResourceValues()
        guard let values = try? fresh.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey]),
            values.isDirectory != true
        else {
            return 0
        }
        return Int64(values.fileSize ?? 0)
    }
}

/// Bài không có trang; trang có ô chữ mà mọi ô đều rỗng (mức Nên sửa).
public struct EmptyContentCheck: PreflightCheck {
    public let name = "empty"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var findings: [PreflightFinding] = []
        for entry in content.items {
            guard case .presentation = entry.item, let sequence = entry.sequence else {
                continue
            }
            if sequence.slides.isEmpty {
                findings.append(
                    PreflightFinding(
                        kind: .emptyPresentation, severity: .shouldFix, planItemID: entry.id, subject: sequence.title))
                continue
            }
            let hasEmptySlide = sequence.slides.contains { Self.hasOnlyEmptyText($0.slide) }
            if hasEmptySlide {
                findings.append(
                    PreflightFinding(
                        kind: .emptyTextBox, severity: .shouldFix, planItemID: entry.id, subject: sequence.title))
            }
        }
        return findings
    }

    /// Trang có ít nhất một ô chữ và mọi ô chữ đều chỉ có khoảng trắng. Trang tắt không tính.
    static func hasOnlyEmptyText(_ slide: Slide) -> Bool {
        guard slide.enabled else {
            return false
        }
        var texts = 0
        for case .text(let text) in slide.elements {
            texts += 1
            if !text.text.allSatisfy(\.isWhitespace) {
                return false
            }
        }
        return texts > 0
    }
}

/// Mẫu trình bày, Cảnh đầu ra không còn (mức Nên sửa: Hệ thống thay bằng mẫu mặc định, bố cục Toàn màn).
public struct ThemeLookCheck: PreflightCheck {
    public let name = "themes-looks"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var findings: [PreflightFinding] = []
        for entry in content.items {
            for themeID in entry.missingThemes {
                findings.append(
                    PreflightFinding(
                        kind: .missingTheme, severity: .shouldFix, planItemID: entry.id, subject: themeID.uuidString))
            }
            if let lookID = entry.missingAttachedLook {
                findings.append(
                    PreflightFinding(
                        kind: .missingAttachedLook, severity: .shouldFix, planItemID: entry.id,
                        subject: lookID.uuidString))
            }
        }
        for target in OutputTarget.allCases {
            guard let lookID = content.missingLooks[target] else {
                continue
            }
            findings.append(
                PreflightFinding(
                    kind: .missingLook, severity: .shouldFix, subject: "\(target.rawValue):\(lookID.uuidString)"))
        }
        return findings
    }
}

/// Hành động khi vào mục (TD.9) trỏ tới Cảnh, nguồn vào, Thao tác nhanh không còn (mức Nên sửa: hành động đó bị bỏ
/// qua, phần còn lại vẫn chạy).
public struct ItemActionCheck: PreflightCheck {
    public let name = "item-actions"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var found = content.items.flatMap { entry in
            entry.brokenActions.map {
                PreflightFinding(kind: .brokenItemAction, severity: .shouldFix, planItemID: entry.id, subject: $0)
            }
        }
        if !content.lightingAvailable, content.lightActionCount > 0 {
            // Điều khiển đèn tắt trên máy này (TL.8 mục 5.5): một dòng Biết thôi cho cả chương trình.
            found.append(
                PreflightFinding(kind: .lightingOff, severity: .info, subject: String(content.lightActionCount)))
        }
        return found
    }
}

/// Bắt đầu ghi hình mà không có Dừng phía sau (TG.2 mục 4, mức Nên sửa): bản ghi chỉ dừng khi chạm trần. Đi theo thứ
/// tự mục, trong mục theo thứ tự chạy; điểm cần xem gắn vào mục có lần Bắt đầu còn mở.
public struct RecordingActionCheck: PreflightCheck {
    public let name = "recording-actions"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        var openAt: UUID?
        for entry in content.items.sorted(by: { $0.index < $1.index }) {
            for mark in entry.recordingMarks {
                // Bắt đầu khi đang mở không mở tệp mới: lần mở đầu tiên vẫn là lần cần Dừng.
                if mark {
                    openAt = openAt ?? entry.id
                } else {
                    openAt = nil
                }
            }
        }
        guard let openAt else {
            return []
        }
        return [
            PreflightFinding(kind: .recordingStartWithoutStop, severity: .shouldFix, planItemID: openAt, subject: "")
        ]
    }
}

/// Cảnh đầu ra đang dùng có vùng Nguồn vào mà máy này không có (mức Nên sửa: vùng đó trống trên màn). `subject` là
/// mã nguồn.
public struct InputSourceCheck: PreflightCheck {
    public let name = "input-sources"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        content.missingInputs.map { PreflightFinding(kind: .missingInput, severity: .shouldFix, subject: $0.rawValue) }
    }
}

/// Giờ bắt đầu cộng thời lượng dự kiến các mục vượt giờ kết thúc dự kiến (mức Biết thôi). `subject` là giờ kết thúc
/// tính được, dạng `HH:mm`.
public struct PlannedTimeCheck: PreflightCheck {
    public let name = "planned-time"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        guard let start = content.plan.plannedStart.flatMap(Self.minutes),
            let end = content.plannedEnd.flatMap(Self.minutes)
        else {
            return []
        }
        let seconds = content.plan.items.compactMap(\.plannedDuration).filter { $0.isFinite && $0 > 0 }.reduce(0, +)
        let finish = min(Double(start) + seconds / 60, 1_000_000)
        // Giờ kết thúc trước giờ bắt đầu: buổi nhóm qua nửa đêm.
        let limit = end >= start ? end : end + 24 * 60
        guard finish > Double(limit) + 0.5 else {
            return []
        }
        let total = Int(finish.rounded()) % (24 * 60)
        let subject = String(format: "%02ld:%02ld", total / 60, total % 60)
        return [PreflightFinding(kind: .overPlannedTime, severity: .info, subject: subject)]
    }

    /// Phút từ nửa đêm của chuỗi `HH:mm`; sai dạng thì `nil`.
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]), (0..<24).contains(hour),
            (0..<60).contains(minute)
        else {
            return nil
        }
        return hour * 60 + minute
    }
}

/// Mục có việc "Khi tới giờ bắt đầu" (Vòng trước giờ nhóm, TD.6) trong chương trình chưa có giờ bắt đầu đọc được:
/// tới giờ không có gì xảy ra, đồng hồ đếm ngược trống (mức Nên sửa). `subject` là tên bài của mục, không tra được
/// thì rỗng. Media thiếu của vòng đã do ``MissingContentCheck`` và ``MediaFileCheck`` báo theo mục.
public struct LoopStartCheck: PreflightCheck {
    public let name = "loop-start"

    public init() {}

    public func run(_ content: PreflightContent) async throws -> [PreflightFinding] {
        guard content.plan.plannedStart.flatMap(PlannedTimeCheck.minutes) == nil else {
            return []
        }
        return content.items.compactMap { entry in
            guard case .presentation(let presentation) = entry.item, presentation.atPlannedStart != nil else {
                return nil
            }
            return PreflightFinding(
                kind: .loopWithoutPlannedStart, severity: .shouldFix, planItemID: entry.id,
                subject: entry.sequence?.title ?? "")
        }
    }
}
