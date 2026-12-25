import CoreModel
import Foundation

/// Bản nháp của một bộ trình chiếu đang sửa khi đang lên màn (T1.14 PR 3, T1.14a). Không phải tài liệu của thư viện:
/// nằm trong `.cache/drafts/`, dựng lại được, không vào gói mang đi.
public struct EditingDraft: Sendable, Hashable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var presentationID: UUID
    /// Dấu vân tay nội dung (``DraftStore/fingerprint(of:)``) của bản thư viện lúc bắt đầu nháp.
    public var baseFingerprint: String
    public var savedAt: Date
    /// Số thay đổi chưa áp dụng, để hiện "3 thay đổi chưa lên màn".
    public var changeCount: Int
    public var presentation: Presentation

    public init(
        schemaVersion: Int = EditingDraft.currentSchemaVersion, presentationID: UUID, baseFingerprint: String,
        savedAt: Date, changeCount: Int, presentation: Presentation
    ) {
        self.schemaVersion = schemaVersion
        self.presentationID = presentationID
        self.baseFingerprint = baseFingerprint
        self.savedAt = savedAt
        self.changeCount = changeCount
        self.presentation = presentation
    }
}

/// Phần đầu của tệp nháp, đọc được với mọi phiên bản định dạng.
private struct DraftHeader: Decodable {
    var schemaVersion: Int
}

/// Bản nháp so với bản thư viện hiện tại.
public enum DraftStatus: Sendable, Hashable {
    case none
    /// Bản thư viện chưa đổi kể từ lúc nháp.
    case restorable(EditingDraft)
    /// Bản thư viện đã đổi từ ngoài (máy khác, đồng bộ, sửa ở cửa sổ khác).
    case conflicting(EditingDraft)
}

/// Kho bản nháp: `<thư viện>/.cache/drafts/<mã bộ>.json`, mỗi bộ một tệp, ghi nguyên tử.
public struct DraftStore: Sendable {
    /// Thư mục, tương đối với gốc thư viện.
    public static let directoryPath = ".cache/drafts"
    static let logCategory = "drafts"

    public let directory: URL
    private let log: any LogSink

    public init(libraryURL: URL, log: any LogSink = NullLogSink()) {
        directory = libraryURL.standardizedFileURL.appendingPathComponent(Self.directoryPath, isDirectory: true)
        self.log = log
    }

    /// Tệp nháp của bộ `presentationID`.
    public func url(for presentationID: UUID) -> URL {
        directory.appendingPathComponent("\(presentationID.uuidString).json")
    }

    /// Ghi nháp: tệp tạm rồi đổi tên, nên người đọc không bao giờ thấy tệp ghi dở. `changeCount == 0` (bản nháp bằng
    /// đúng bản thư viện) thì xoá nháp thay vì ghi.
    public func save(_ draft: EditingDraft) throws {
        guard draft.changeCount > 0 else {
            remove(draft.presentationID)
            return
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try DocumentCoding.encode(draft)
        let file = url(for: draft.presentationID)
        // Nháp do bản Hệ thống mới hơn ghi: giữ bản `.bak` trước khi ghi đè (quy tắc sao lưu; dò lỗi 25/12, T24).
        if let existing = try? Data(contentsOf: file),
            let header = try? DocumentCoding.decode(DraftHeader.self, from: existing),
            header.schemaVersion > EditingDraft.currentSchemaVersion
        {
            try LibraryLoader.writeBackup(of: existing, for: file, now: draft.savedAt)
            log.log(
                .warning, "Bản nháp \(file.lastPathComponent) định dạng mới hơn: đã giữ bản .bak trước khi ghi.",
                category: Self.logCategory, module: .lib)
        }
        try data.write(to: file, options: .atomic)
    }

    /// Nháp của bộ `presentationID`, hoặc `nil`. Tệp hỏng: ghi cảnh báo, đổi tên thành `<mã>.json.corrupt`, trả `nil`.
    public func load(_ presentationID: UUID) -> EditingDraft? {
        let file = url(for: presentationID)
        guard let data = try? Data(contentsOf: file) else { return nil }
        // Đọc số phiên bản trước: bản mới hơn có thể đổi cấu trúc, không được coi là hỏng.
        if let header = try? DocumentCoding.decode(DraftHeader.self, from: data),
            header.schemaVersion > EditingDraft.currentSchemaVersion
        {
            // Bản mới hơn: để nguyên cho bản Hệ thống mới đọc.
            log.log(
                .warning, "Bỏ qua bản nháp \(file.lastPathComponent): định dạng mới hơn bản này.",
                category: Self.logCategory, module: .lib)
            return nil
        }
        do {
            let draft = try DocumentCoding.decode(EditingDraft.self, from: data)
            guard draft.presentationID == presentationID else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return draft
        } catch {
            let corrupt = file.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: corrupt)
            try? FileManager.default.moveItem(at: file, to: corrupt)
            log.log(
                .warning, "Bản nháp \(file.lastPathComponent) hỏng, đã đổi tên thành \(corrupt.lastPathComponent).",
                category: Self.logCategory, module: .lib)
            return nil
        }
    }

    public func remove(_ presentationID: UUID) {
        try? FileManager.default.removeItem(at: url(for: presentationID))
    }

    /// Mọi bản nháp đọc được, theo mã bộ (cho nhãn "Có bản nháp" ở thư viện và chương trình).
    public func all() -> [EditingDraft] {
        draftIDs().sorted { $0.uuidString < $1.uuidString }.compactMap(load)
    }

    /// Mã các bộ có tệp nháp, chỉ đọc tên tệp (không giải mã): cho dấu bút chì ở dòng thư viện (T1.26). Tệp hỏng đã
    /// đổi tên `.corrupt` và tệp lạ không tính; thiếu thư mục là tập rỗng.
    public func draftIDs() -> Set<UUID> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(
            names.compactMap { name -> UUID? in
                guard name.hasSuffix(".json") else { return nil }
                return UUID(uuidString: String(name.dropLast(".json".count)))
            })
    }

    /// Nháp của bộ so với bản thư viện `presentation` hiện tại.
    public func status(for presentation: Presentation) -> DraftStatus {
        guard let draft = load(presentation.id) else { return .none }
        return draft.baseFingerprint == Self.fingerprint(of: presentation) ? .restorable(draft) : .conflicting(draft)
    }

    /// Dấu vân tay nội dung, tất định trên mọi máy và mọi lần chạy: `"<số byte>-<uuid>"`, với `uuid` là
    /// `UUID(hashing:)` (hai lượt FNV-1a 64 bit) của JSON mã hoá theo quy ước thư viện (`sortedKeys`). Phát hiện thay
    /// đổi, không phải bảo mật. Không dùng `Hasher` (gieo hạt theo từng lần chạy).
    public static func fingerprint(of presentation: Presentation) -> String {
        let data = (try? DocumentCoding.encode(presentation)) ?? Data()
        let text = String(decoding: data, as: UTF8.self)
        return "\(data.count)-\(UUID(hashing: text).uuidString)"
    }
}
