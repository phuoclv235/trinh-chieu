import Foundation

/// Một điều cần báo khi đọc ghi `lighting/` (tệp hỏng, tệp của bản mới hơn, ghi lỗi). Lời tiếng Việt.
public struct LightingStoreNote: Sendable, Hashable, CustomStringConvertible {
    /// Đường dẫn tương đối trong thư viện, ví dụ `lighting/scenes/<uuid>.json`.
    public var file: String
    public var message: String

    public init(file: String, message: String) {
        self.file = file
        self.message = message
    }

    public var description: String { "\(file): \(message)" }
}

/// Những gì đọc được từ `lighting/`.
public struct LightingLibrary: Sendable {
    /// `nil` khi chưa có `lighting/rig.json` hoặc tệp không đọc được.
    public var rig: LightRig?
    /// Loại đèn người dùng (không gồm loại dựng sẵn).
    public var profiles: [UUID: FixtureProfile]
    public var scenes: [LightScene]
    public var notes: [LightingStoreNote]

    public init(
        rig: LightRig? = nil, profiles: [UUID: FixtureProfile] = [:], scenes: [LightScene] = [],
        notes: [LightingStoreNote] = []
    ) {
        self.rig = rig
        self.profiles = profiles
        self.scenes = scenes
        self.notes = notes
    }

    /// Loại dựng sẵn cộng loại người dùng.
    public var allProfiles: RigValidator.ProfileLookup {
        BuiltInProfiles.byID.merging(profiles) { builtIn, _ in builtIn }
    }
}

/// Đọc ghi `lighting/` cho bộ điều phối (TL.3 mục 7.1). Lỗi trả về dạng ghi chú, không ném.
public protocol LightingStoring: Sendable {
    func load() async -> LightingLibrary
    func save(scene: LightScene) async -> LightingStoreNote?
    func deleteScene(id: UUID) async -> LightingStoreNote?
    func save(rig: LightRig) async -> LightingStoreNote?
}

/// Thư mục `lighting/` của thư viện (TL.3 mục 7.1). Ghi nguyên tử; tệp cảnh hỏng chỉ mất đúng cảnh đó (giữ `.bak`);
/// tệp của bản mới hơn không nạp và không bị ghi đè; xoá cảnh là chuyển vào `scenes/.trash/` (giữ 20 tệp mới nhất).
public actor LightingStore: LightingStoring {
    public static let trashLimit = 20

    private let root: URL
    private let fileManager = FileManager()
    /// Tệp của bản mới hơn: không được ghi đè.
    private var lockedScenes: Set<UUID> = []
    private var rigLocked = false

    /// - Parameter libraryRoot: thư mục thư viện; tệp đèn nằm ở `<libraryRoot>/lighting/`.
    public init(libraryRoot: URL) {
        root = libraryRoot.appendingPathComponent("lighting", isDirectory: true)
    }

    private var scenesDirectory: URL { root.appendingPathComponent("scenes", isDirectory: true) }
    private var profilesDirectory: URL { root.appendingPathComponent("profiles", isDirectory: true) }
    private var trashDirectory: URL { scenesDirectory.appendingPathComponent(".trash", isDirectory: true) }
    private var rigFile: URL { root.appendingPathComponent("rig.json") }

    private func relative(_ url: URL) -> String {
        "lighting/" + url.path.dropFirst(root.path.count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    public func load() async -> LightingLibrary {
        var library = LightingLibrary()
        lockedScenes = []
        rigLocked = false
        if let data = fileManager.contents(atPath: rigFile.path) {
            do {
                library.rig = try LightingCodec.decodeRig(data).value
            } catch let error as LightingCodecError {
                if case .newerSchema = error { rigLocked = true } else { keepBackup(rigFile) }
                library.notes.append(note(rigFile, error))
            } catch {
                library.notes.append(
                    LightingStoreNote(file: relative(rigFile), message: LightingUIText.t("không đọc được")))
            }
        }
        for url in jsonFiles(in: profilesDirectory) {
            guard let data = fileManager.contents(atPath: url.path) else { continue }
            do {
                let profile = try LightingCodec.decodeProfile(data).value
                library.profiles[profile.id] = profile
            } catch let error as LightingCodecError {
                library.notes.append(note(url, error))
            } catch {
                library.notes.append(
                    LightingStoreNote(file: relative(url), message: LightingUIText.t("không đọc được")))
            }
        }
        for url in jsonFiles(in: scenesDirectory) {
            guard let data = fileManager.contents(atPath: url.path) else { continue }
            do {
                library.scenes.append(try LightingCodec.decodeScene(data).value)
            } catch let error as LightingCodecError {
                if case .newerSchema = error {
                    if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) {
                        lockedScenes.insert(id)
                    }
                } else {
                    keepBackup(url)
                }
                library.notes.append(note(url, error))
            } catch {
                library.notes.append(
                    LightingStoreNote(file: relative(url), message: LightingUIText.t("không đọc được")))
            }
        }
        library.scenes = SceneEditing.sortedForDisplay(library.scenes)
        return library
    }

    public func save(scene: LightScene) async -> LightingStoreNote? {
        let url = sceneFile(scene.id)
        guard !lockedScenes.contains(scene.id) else {
            return LightingStoreNote(
                file: relative(url),
                message: LightingUIText.t("tệp do bản Hệ thống mới hơn tạo, không ghi đè. Hãy cập nhật Hệ thống."))
        }
        do {
            try write(LightingCodec.encode(scene), to: url)
            return nil
        } catch {
            return LightingStoreNote(
                file: relative(url), message: LightingUIText.s("không lưu được: %@", "\(error.localizedDescription)"))
        }
    }

    public func save(rig: LightRig) async -> LightingStoreNote? {
        guard !rigLocked else {
            return LightingStoreNote(
                file: relative(rigFile),
                message: LightingUIText.t("tệp do bản Hệ thống mới hơn tạo, không ghi đè. Hãy cập nhật Hệ thống."))
        }
        do {
            try write(LightingCodec.encode(rig), to: rigFile)
            return nil
        } catch {
            return LightingStoreNote(
                file: relative(rigFile),
                message: LightingUIText.s("không lưu được: %@", "\(error.localizedDescription)"))
        }
    }

    public func deleteScene(id: UUID) async -> LightingStoreNote? {
        let url = sceneFile(id)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        do {
            try fileManager.createDirectory(at: trashDirectory, withIntermediateDirectories: true)
            let stamp = Int(Date().timeIntervalSince1970 * 1_000)
            let target = trashDirectory.appendingPathComponent("\(id.uuidString)-\(stamp).json")
            try fileManager.moveItem(at: url, to: target)
            pruneTrash()
            return nil
        } catch {
            return LightingStoreNote(
                file: relative(url), message: LightingUIText.s("không xoá được: %@", "\(error.localizedDescription)"))
        }
    }

    // MARK: Phụ

    private func sceneFile(_ id: UUID) -> URL { scenesDirectory.appendingPathComponent("\(id.uuidString).json") }

    private func jsonFiles(in directory: URL) -> [URL] {
        let names = (try? fileManager.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.sorted().map {
            directory.appendingPathComponent($0)
        }
    }

    private func note(_ url: URL, _ error: LightingCodecError) -> LightingStoreNote {
        LightingStoreNote(file: relative(url), message: error.errorDescription ?? LightingUIText.t("không đọc được"))
    }

    /// Tệp hỏng: chép sang `<tên>.bak` (không đè bản `.bak` cũ hơn nếu đã có).
    private func keepBackup(_ url: URL) {
        let backup = url.deletingPathExtension().appendingPathExtension("bak")
        guard !fileManager.fileExists(atPath: backup.path) else { return }
        try? fileManager.copyItem(at: url, to: backup)
    }

    /// Ghi nguyên tử: tệp tạm cùng thư mục rồi đổi tên.
    private func write(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func pruneTrash() {
        let files = jsonFiles(in: trashDirectory)
        guard files.count > Self.trashLimit else { return }
        let dated = files.map { url -> (URL, Date) in
            let date = (try? fileManager.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? .distantPast
            return (url, date)
        }.sorted { ($0.1, $0.0.path) > ($1.1, $1.0.path) }
        for (url, _) in dated.dropFirst(Self.trashLimit) { try? fileManager.removeItem(at: url) }
    }
}
