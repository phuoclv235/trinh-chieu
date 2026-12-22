import CoreModel
import Foundation

/// Kết quả nhận một ảnh chụp trạng thái.
public enum StandbyStateOutcome: Sendable, Hashable {
    /// Đã thay bản đang giữ. `saved`: đã nằm trên đĩa.
    case kept(saved: Bool)
    /// `seq` cũ hơn, hay nhiệm kỳ thấp hơn: bỏ.
    case stale
    /// Không đọc được (hai máy khác bản, dữ liệu hỏng): giữ bản cũ, báo "khác phiên bản".
    case unreadable
}

/// Ảnh chụp trạng thái buổi nhóm ở máy dự phòng (TM.11 mục 4.2). Actor, đụng đĩa, tầng ứng dụng gọi ở nền.
///
/// Giữ nguyên byte máy chính gửi và ghi đúng byte đó thành `show.json` (bản trước thành `show.prev.json`) trong thư mục sổ
/// của bản sao, cùng tên và cùng cách đọc với `ShowJournal`: nhận quyền xong thì `ShowJournal` của thư mục này mở ra như
/// sau một lần sập. Trước khi thay bản đang giữ thì đọc thử bằng chính ``ShowSnapshot/decode(_:)`` mà `ShowJournal` dùng.
/// Không được để `ShowJournal` và kiểu này cùng ghi một thư mục cùng lúc.
public actor StandbyStateStore {
    /// Trùng `ShowJournal.snapshotName`, `previousName` (test `StandbyReplicaTests` so hai bên).
    public static let snapshotFileName = "show.json"
    public static let previousFileName = "show.prev.json"
    static let maxFileBytes = 8 * 1_024 * 1_024

    public nonisolated let directory: URL
    /// Bản mới nhất nhận từ máy chính trong lần chạy này.
    public private(set) var held: StandbyStateEnvelope?
    /// Bản đọc lại từ đĩa lúc mở (chính máy dự phòng vừa sập hay khởi động lại), dùng tới khi có bản mới.
    private var restored: Data?
    /// Bản mới nhất tới mà không đọc được: vai dự phòng "chưa sẵn sàng". Hết khi có bản đọc được.
    public private(set) var isMismatched = false
    public private(set) var unreadableCount = 0
    public private(set) var staleCount = 0
    public private(set) var writeFailures = 0
    /// Lúc nhận bản đang giữ (giờ máy này), để hiện độ trễ và "Đang giữ bản lúc 09:12".
    public private(set) var receivedAt: Date?
    private var isSaved = true
    private var diskIsGood = false
    private var acceptsNewRun = false

    public init(directory: URL) {
        self.directory = directory
        for (index, name) in [Self.snapshotFileName, Self.previousFileName].enumerated() {
            let path = directory.appendingPathComponent(name).path
            if let data = StandbyDisk.read(path, limit: Self.maxFileBytes), ShowSnapshot.decode(data) != nil {
                restored = data
                diskIsGood = index == 0
                break
            }
        }
    }

    // MARK: - Đọc

    /// Byte của ảnh chụp đang giữ.
    public var snapshot: Data? { held?.snapshot ?? restored }

    /// Có ảnh chụp dùng được và máy chính cùng bản: phần trạng thái của "sẵn sàng".
    public var isReady: Bool { snapshot != nil && !isMismatched }

    /// `seq` cho ``StandbyAck``; 0 khi chưa nhận bản nào.
    public var seq: UInt64 { held?.seq ?? 0 }

    // MARK: - Nhận

    /// Vừa nối (lại) được máy chính (`StandbyClientEffect.connected`): máy chính mở lại thì `seq` đếm lại từ đầu, nên bản kế
    /// tiếp được nhận dù số nhỏ hơn. Nhiệm kỳ thấp hơn thì vẫn bỏ.
    public func masterConnected() {
        acceptsNewRun = true
    }

    @discardableResult
    public func receive(_ envelope: StandbyStateEnvelope, now: Date) -> StandbyStateOutcome {
        let restarts = acceptsNewRun && envelope.term == held?.term
        guard envelope.supersedes(held) || restarts else {
            staleCount += 1
            return .stale
        }
        acceptsNewRun = false
        guard ShowSnapshot.decode(envelope.snapshot) != nil else {
            isMismatched = true
            unreadableCount += 1
            return .unreadable
        }
        held = envelope
        receivedAt = now
        isMismatched = false
        isSaved = false
        return .kept(saved: persist())
    }

    /// Ghi bản đang giữ xuống đĩa nếu chưa ghi được. Bước ``TakeoverStep/saveState`` gọi lại lần cuối; `false` là chưa nằm
    /// trên đĩa.
    @discardableResult
    public func persist() -> Bool {
        guard !isSaved, let data = held?.snapshot else {
            return snapshot != nil
        }
        let current = directory.appendingPathComponent(Self.snapshotFileName).path
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if diskIsGood {
            // Giữ bản trước như `ShowJournal`; bản trên đĩa đã hỏng thì không cho nó đè bản trước còn tốt.
            _ = StandbyDisk.move(current, to: directory.appendingPathComponent(Self.previousFileName).path)
            diskIsGood = false
        }
        guard StandbyDisk.write(data, to: current) else {
            writeFailures += 1
            return false
        }
        diskIsGood = true
        isSaved = true
        return true
    }
}
