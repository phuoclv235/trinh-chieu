import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

/// Vài lời gọi đĩa dùng chung của máy dự phòng: không bao giờ theo liên kết mềm, không ném lỗi.
enum StandbyDisk {
    enum Kind: Sendable, Hashable {
        case missing
        case file
        case directory
        case link
        /// Ống, thiết bị, hay không hỏi được (mất quyền, ổ rớt).
        case other
    }

    struct Facts: Sendable, Hashable {
        var kind: Kind
        var byteCount = 0
        /// Mốc sửa, nano giây từ 1970.
        var modifiedNanos: Int64 = 0

        var modifiedAt: Date {
            let (seconds, rest) = modifiedNanos.quotientAndRemainder(dividingBy: 1_000_000_000)
            return Date(timeIntervalSince1970: Double(seconds) + Double(rest) / 1_000_000_000)
        }
    }

    static func facts(_ path: String) -> Facts {
        var info = stat()
        guard lstat(path, &info) == 0 else {
            return Facts(kind: errno == ENOENT || errno == ENOTDIR ? .missing : .other)
        }
        #if canImport(Darwin)
            let time = info.st_mtimespec
        #else
            let time = info.st_mtim
        #endif
        let (whole, overflow) = Int64(time.tv_sec).multipliedReportingOverflow(by: 1_000_000_000)
        let kind: Kind
        switch info.st_mode & S_IFMT {
        case S_IFREG: kind = .file
        case S_IFDIR: kind = .directory
        case S_IFLNK: kind = .link
        default: kind = .other
        }
        return Facts(
            kind: kind, byteCount: Int(info.st_size), modifiedNanos: overflow ? 0 : whole + Int64(time.tv_nsec))
    }

    /// Đặt mốc sửa (mili giây từ 1970).
    @discardableResult
    static func setModified(_ path: String, millis: Int64) -> Bool {
        var seconds = millis / 1_000
        var rest = millis % 1_000
        if rest < 0 {
            seconds -= 1
            rest += 1_000
        }
        let time = timespec(tv_sec: time_t(seconds), tv_nsec: Int(rest) * 1_000_000)
        return utimensat(AT_FDCWD, path, [time, time], AT_SYMLINK_NOFOLLOW) == 0
    }

    /// Đổi tên nguyên tử, đè tệp đích nếu có.
    static func move(_ source: String, to destination: String) -> Bool {
        rename(source, destination) == 0
    }

    /// Đưa byte của tệp xuống đĩa trước khi đổi tên, để mất điện không để lại tệp rỗng đúng tên.
    static func sync(_ path: String) -> Bool {
        guard let handle = FileHandle(forWritingAtPath: path) else {
            return false
        }
        defer { try? handle.close() }
        return (try? handle.synchronize()) != nil
    }

    /// Ghi nguyên tử: `<tên>.tmp`, xuống đĩa (`durable`), rồi đổi tên. Sổ dựng lại được thì khỏi chờ đĩa.
    static func write(_ data: Data, to path: String, durable: Bool = true) -> Bool {
        let temporary = path + ".tmp"
        unlink(temporary)
        guard FileManager.default.createFile(atPath: temporary, contents: data),
            !durable || sync(temporary),
            move(temporary, to: path)
        else {
            unlink(temporary)
            return false
        }
        return true
    }

    /// Đọc một tệp thường không quá `limit` byte.
    static func read(_ path: String, limit: Int) -> Data? {
        let facts = facts(path)
        guard facts.kind == .file, facts.byteCount <= limit else {
            return nil
        }
        return FileManager.default.contents(atPath: path)
    }

    /// Tên trong một thư mục; `nil` khi không đọc được.
    static func names(in directory: String) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: directory)
    }
}

/// Mốc giờ trong tên thư mục thùng rác: `yyyyMMdd'T'HHmmss'Z'` theo UTC, cùng dạng với thùng rác của thư viện.
enum StandbyTimestamp {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        return calendar
    }

    static func string(from date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func pad(_ value: Int?, _ width: Int = 2) -> String {
            let text = String(max(value ?? 0, 0))
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return pad(parts.year, 4) + pad(parts.month) + pad(parts.day) + "T" + pad(parts.hour) + pad(parts.minute)
            + pad(parts.second) + "Z"
    }

    /// Mốc giờ ở đầu tên (`<mốc>` hay `<mốc>-<n>`); `nil` khi không đúng dạng.
    static func date(fromName name: String) -> Date? {
        let text = Array((name.split(separator: "-", omittingEmptySubsequences: false).first ?? "").utf8)
        guard text.count == 16, text[8] == UInt8(ascii: "T"), text[15] == UInt8(ascii: "Z") else {
            return nil
        }
        func number(_ range: Range<Int>) -> Int? {
            text[range].allSatisfy { (48...57).contains($0) } ? Int(String(decoding: text[range], as: UTF8.self)) : nil
        }
        guard let year = number(0..<4), let month = number(4..<6), let day = number(6..<8), let hour = number(9..<11),
            let minute = number(11..<13), let second = number(13..<15)
        else {
            return nil
        }
        return calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))
    }
}
