import AppKit
import CoreModel
import os

/// Bản trước của ứng dụng để quay về khi bản mới có lỗi (TU.1). Không cần mạng.
///
/// Ngay trước khi Sparkle cài bản mới, bản đang chạy được chép vào `Application Support/TrinhChieu/Bản trước/`
/// (giữ một bản). Quay về: một tiến trình nhỏ chờ Hệ thống thoát, đổi tên bản hiện tại sang chỗ tạm, chép bản trước
/// vào đúng chỗ cũ rồi mở lại; chép lỗi thì trả bản hiện tại về chỗ cũ.
enum PreviousVersion {
    struct Info: Equatable, Sendable {
        let version: String
        let build: String
        let url: URL
    }

    private static let logger = Logger(.update, "Update")
    static let appName = "TrinhChieu.app"

    /// Thư mục chứa bản trước. Bản thử (mã gói khác) dùng thư mục riêng.
    static var folder: URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let bundle = Bundle.main.bundleIdentifier ?? "app.trinhchieu.TrinhChieu"
        let name = bundle == "app.trinhchieu.TrinhChieu" ? "Bản trước" : "Bản trước-\(bundle)"
        return support.appendingPathComponent("TrinhChieu/\(name)", isDirectory: true)
    }

    /// Bản trước đã lưu, nếu có và đọc được.
    static func saved(in folder: URL = folder) -> Info? {
        let url = folder.appendingPathComponent(appName, isDirectory: true)
        // Đọc thẳng Info.plist: `Bundle(url:)` giữ đệm theo đường dẫn nên không thấy bản vừa thay.
        guard let data = try? Data(contentsOf: url.appendingPathComponent("Contents/Info.plist")),
            let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let version = plist["CFBundleShortVersionString"] as? String,
            let build = plist["CFBundleVersion"] as? String
        else { return nil }
        return Info(version: version, build: build, url: url)
    }

    /// Chép `source` (mặc định bản đang chạy) vào `folder`, thay bản trước cũ. Chép vào tên tạm rồi mới đổi tên, nên
    /// lỗi giữa chừng không làm mất bản trước đang có.
    static func save(from source: URL = Bundle.main.bundleURL, in folder: URL = folder) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let staging = folder.appendingPathComponent("\(appName).dang-chep", isDirectory: true)
        let target = folder.appendingPathComponent(appName, isDirectory: true)
        try? files.removeItem(at: staging)
        try files.copyItem(at: source, to: staging)
        if files.fileExists(atPath: target.path) {
            _ = try files.replaceItemAt(target, withItemAt: staging)
        } else {
            try files.moveItem(at: staging, to: target)
        }
        logger.info("Đã lưu bản trước vào \(target.path, privacy: .public)")
    }

    /// Lệnh shell thay bản đang cài bằng bản trước. Tham số: mã tiến trình của Hệ thống, đường dẫn bản trước, đường
    /// dẫn bản đang cài, tệp đánh dấu thất bại. Chờ Hệ thống thoát tối đa 60 giây; quá hạn thì không làm gì (bạn đã
    /// huỷ thoát). Không thay được thì ghi tệp đánh dấu để lần mở sau báo (dò lỗi 25/12, R20); thiếu tham số đánh dấu hay
    /// không ghi được tệp đó thì bỏ qua, app vẫn được mở lại.
    static let restoreScript = """
        pid="$1"; src="$2"; dst="$3"; mark="$4"
        note() { [ -n "$mark" ] && touch "$mark" 2>/dev/null; return 0; }
        i=0
        while kill -0 "$pid" 2>/dev/null; do
          i=$((i+1)); [ "$i" -gt 200 ] && exit 1
          sleep 0.3
        done
        tmp="${dst%.app}.dang-thay-$$.app"
        mv "$dst" "$tmp" || { note; open "$dst"; exit 1; }
        if ditto "$src" "$dst"; then
          rm -rf "$tmp"
        else
          rm -rf "$dst"; mv "$tmp" "$dst"; note
        fi
        open "$dst"
        """

    /// Tệp đánh dấu lần quay về trước không thay được bản đang cài.
    static var failureMark: URL { folder.appendingPathComponent("quay-ve-that-bai") }

    enum RestoreError: Error {
        /// Tài khoản đang dùng không ghi được vào thư mục cài app (thường là `/Applications` với tài khoản thường).
        case notWritable(folder: String)
    }

    /// Lần quay về trước có thất bại không; đọc xong thì xoá dấu (báo một lần).
    static func takeFailureMark() -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: failureMark.path) else { return false }
        do {
            try files.removeItem(at: failureMark)
        } catch {
            logger.error("Không xoá được dấu quay về thất bại: \(error.localizedDescription, privacy: .public)")
        }
        return true
    }

    /// Chạy tiến trình thay bản rồi thoát Hệ thống. Lỗi (không chạy được tiến trình) thì ném lỗi, Hệ thống không thoát.
    @MainActor static func restore(_ info: Info, installedAt destination: URL = Bundle.main.bundleURL) throws {
        // R20: không ghi được vào chỗ cài thì báo ngay, không thoát rồi mở lại vẫn bản mới trong im lặng.
        let parent = destination.deletingLastPathComponent()
        let files = FileManager.default
        guard files.isWritableFile(atPath: parent.path), files.isWritableFile(atPath: destination.path) else {
            throw RestoreError.notWritable(folder: parent.path)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", restoreScript, "tc-quay-ve",
            String(ProcessInfo.processInfo.processIdentifier), info.url.path, destination.path, failureMark.path,
        ]
        try process.run()
        logger.info("Quay về bản \(info.version, privacy: .public) (\(info.build, privacy: .public))")
        NSApp.terminate(nil)
    }
}
