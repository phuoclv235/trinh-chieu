import CoreModel
import Foundation

/// Một thư mục tệp JSON theo dòng, mỗi ngày một tệp `yyyy-MM-dd.jsonl` (Sổ sự kiện, số đo sức khoẻ của TR.9).
///
/// Chỉ dùng trên hàng đợi nền của bên sở hữu. Mọi lỗi đĩa bị nuốt và đếm vào ``failures``: mất dòng đó là hết, không
/// ném, không sập (quy tắc độ bền 7: lỗi được đếm, bên sở hữu báo lên).
struct DailyJSONLFiles {
    let directory: URL
    let keepDays: Int
    let maxTotalBytes: Int64
    let timeZone: TimeZone
    private(set) var failures = 0
    private var currentName: String?
    private var lastPrune: Date?

    init(directory: URL, keepDays: Int, maxTotalBytes: Int64, timeZone: TimeZone) {
        self.directory = directory
        self.keepDays = keepDays
        self.maxTotalBytes = maxTotalBytes
        self.timeZone = timeZone
    }

    /// Thêm các dòng (đã kết thúc bằng `\n`) vào tệp của ngày `now`; sang ngày mới thì dọn tệp cũ.
    mutating func append(_ data: Data, now: Date) {
        guard !data.isEmpty else { return }
        let name = EventJournalFiles.fileName(for: now, timeZone: timeZone)
        if name != currentName {
            currentName = name
            prune(now: now)
        }
        var data = data
        do {
            let manager = FileManager.default
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent(name)
            if !manager.fileExists(atPath: file.path) {
                guard manager.createFile(atPath: file.path, contents: nil) else {
                    throw CocoaError(.fileWriteUnknown)
                }
            }
            let handle = try FileHandle(forUpdating: file)
            defer { try? handle.close() }  // im-lang: đóng tệp sau khi đã ghi, lỗi đóng không mất dữ liệu đã ghi
            let end = try handle.seekToEnd()
            if end > 0 {
                // Dòng cuối bị cắt dở (mất điện): xuống dòng trước để dòng mới không dính vào dòng hỏng.
                try handle.seek(toOffset: end - 1)
                let last = try handle.read(upToCount: 1)
                try handle.seekToEnd()
                if last != Data([0x0A]) { data.insert(0x0A, at: data.startIndex) }
            }
            try handle.write(contentsOf: data)
        } catch {
            failures += 1
        }
    }

    /// Xoá tệp quá hạn hay vượt trần dung lượng (theo ``EventJournalFiles/filesToDelete(_:now:timeZone:keepDays:maxTotalBytes:)``).
    mutating func prune(now: Date) {
        lastPrune = now
        let manager = FileManager.default
        let names: [String]
        do {
            names = try manager.contentsOfDirectory(atPath: directory.path)
        } catch {
            return  // Thư mục chưa có: chưa có gì để dọn.
        }
        let entries = names.map { name in
            let size = (try? manager.attributesOfItem(atPath: directory.appendingPathComponent(name).path))?[.size]
            return EventJournalFiles.Entry(name: name, bytes: (size as? NSNumber)?.int64Value ?? 0)
        }
        let delete = EventJournalFiles.filesToDelete(
            entries, now: now, timeZone: timeZone, keepDays: keepDays, maxTotalBytes: maxTotalBytes)
        for name in delete {
            do {
                try manager.removeItem(at: directory.appendingPathComponent(name))
            } catch {
                failures += 1
            }
        }
    }

    /// Nội dung các tệp của những ngày từ `start` tới nay, cũ trước; tên lạ bị bỏ qua.
    func read(since start: Date) -> [(name: String, data: Data)] {
        let manager = FileManager.default
        guard let names = try? manager.contentsOfDirectory(atPath: directory.path) else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let firstDay = calendar.startOfDay(for: start)
        return names.compactMap { name -> (String, Date)? in
            guard let day = EventJournalFiles.day(of: name, timeZone: timeZone), day >= firstDay else { return nil }
            return (name, day)
        }
        .sorted { $0.1 < $1.1 }
        .compactMap { name, _ in
            (try? Data(contentsOf: directory.appendingPathComponent(name))).map { (name: name, data: $0) }
        }
    }
}
