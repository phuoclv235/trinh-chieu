import Foundation
import Synchronization

// Phía thu của máy chủ (TM.15 PR 2), phần không đụng Core Audio: vòng đệm giữa luồng thu thời gian thực và hàng đợi nén,
// dán giờ máy chủ cho mẫu, và luật khi nào phải mở thiết bị, tình trạng nào để báo. Tầng ứng dụng
// (`App/TrinhChieu/Nodes/NodeProgramAudioSender.swift`) chỉ còn mở thiết bị và nén.

/// Vòng đệm stereo một bên ghi (luồng thu thời gian thực), một bên đọc (hàng đợi nén). ``write(left:right:stride:frames:hostTicks:)``
/// không cấp phát, không khoá, không chờ; đầy thì bỏ nguyên khối và đếm (bên đọc thấy giờ nhảy và mở lại bộ nén).
public final class NodeProgramAudioCaptureRing: @unchecked Sendable {
    /// Một khối đúng như thiết bị giao.
    public struct Block: Sendable, Equatable {
        public var left: [Float]
        public var right: [Float]
        /// Nhịp đồng hồ máy (`mach_absolute_time`) lúc mẫu đầu được thu.
        public var hostTicks: UInt64

        public var frames: Int { left.count }

        public init(left: [Float], right: [Float], hostTicks: UInt64) {
            self.left = left
            self.right = right
            self.hostTicks = hostTicks
        }
    }

    private struct Mark {
        var start = 0
        var frames = 0
        var hostTicks: UInt64 = 0
    }

    static let markCapacity = 1024

    public let capacity: Int
    private let left: UnsafeMutablePointer<Float>
    private let right: UnsafeMutablePointer<Float>
    private let marks: UnsafeMutablePointer<Mark>
    // Số đếm chỉ tăng: khung đã ghi (chỉ bên ghi dùng), khung đã đọc, khối đã ghi, khối đã đọc, khối đã bỏ.
    private let framesWritten: UnsafeMutablePointer<Int>
    private let framesRead = Atomic<Int>(0)
    private let blocksWritten = Atomic<Int>(0)
    private let blocksRead = Atomic<Int>(0)
    private let blocksDropped = Atomic<Int>(0)

    /// `capacity`: số khung giữ được (mặc định 2 giây ở 48 kHz).
    public init(capacity: Int = 96_000) {
        let size = max(capacity, 1)
        self.capacity = size
        left = .allocate(capacity: size)
        right = .allocate(capacity: size)
        marks = .allocate(capacity: Self.markCapacity)
        framesWritten = .allocate(capacity: 1)
        left.initialize(repeating: 0, count: size)
        right.initialize(repeating: 0, count: size)
        marks.initialize(repeating: Mark(), count: Self.markCapacity)
        framesWritten.initialize(to: 0)
    }

    deinit {
        left.deallocate()
        right.deallocate()
        marks.deallocate()
        framesWritten.deallocate()
    }

    /// Số khối đã bỏ vì bên đọc không kịp.
    public var droppedBlocks: Int { blocksDropped.load(ordering: .relaxed) }

    /// Luồng thu. `stride`: khoảng cách giữa hai mẫu liền nhau của một kênh (1 khi tách kênh). `false` khi đã bỏ khối.
    @discardableResult
    public func write(
        left source: UnsafePointer<Float>, right other: UnsafePointer<Float>, stride: Int, frames: Int,
        hostTicks: UInt64
    ) -> Bool {
        guard frames > 0, stride > 0 else {
            return true
        }
        let start = framesWritten.pointee
        let block = blocksWritten.load(ordering: .relaxed)
        guard start + frames - framesRead.load(ordering: .acquiring) <= capacity,
            block - blocksRead.load(ordering: .acquiring) < Self.markCapacity
        else {
            blocksDropped.wrappingAdd(1, ordering: .relaxed)
            return false
        }
        var index = start % capacity
        for frame in 0..<frames {
            left[index] = source[frame * stride]
            right[index] = other[frame * stride]
            index += 1
            if index == capacity {
                index = 0
            }
        }
        marks[block % Self.markCapacity] = Mark(start: start, frames: frames, hostTicks: hostTicks)
        framesWritten.pointee = start + frames
        blocksWritten.store(block + 1, ordering: .releasing)
        return true
    }

    /// Hàng đợi nén: khối kế tiếp; `nil` khi chưa có.
    public func read() -> Block? {
        let block = blocksRead.load(ordering: .relaxed)
        guard block < blocksWritten.load(ordering: .acquiring) else {
            return nil
        }
        let mark = marks[block % Self.markCapacity]
        var result = Block(left: [], right: [], hostTicks: mark.hostTicks)
        result.left.reserveCapacity(mark.frames)
        result.right.reserveCapacity(mark.frames)
        var index = mark.start % capacity
        for _ in 0..<mark.frames {
            result.left.append(left[index])
            result.right.append(right[index])
            index += 1
            if index == capacity {
                index = 0
            }
        }
        framesRead.store(mark.start + mark.frames, ordering: .releasing)
        blocksRead.store(block + 1, ordering: .releasing)
        return result
    }
}

/// Giờ máy chủ của từng mẫu đưa vào bộ nén (thuần). Mỗi khối thu có giờ riêng, nên card tiếng trôi so với đồng hồ máy
/// thì `pts` vẫn đúng. Khối lệch quá ``maxJump`` so với chỗ khối trước kết thúc (mất khối, máy vừa ngủ, giờ máy bị chỉnh)
/// là đứt: bên gọi mở lại bộ nén.
public struct NodeProgramAudioStamper: Sendable {
    public static let maxJump: TimeInterval = 0.05
    static let maxMarks = 512

    public let sourceRate: Double
    public let outputRate: Double
    private var marks: [(index: Double, at: Double)] = []
    private var sourceFrames = 0
    private var expected: Double?

    public init(sourceRate: Double, outputRate: Double = 48_000) {
        self.sourceRate = sourceRate
        self.outputRate = outputRate
    }

    /// Khối `frames` khung (ở ``sourceRate``) thu từ lúc `masterTime` (giây từ 1970). `false`: đứt, khối này chưa được
    /// ghi nhận; dựng bộ dán giờ mới rồi thêm lại.
    public mutating func add(frames: Int, masterTime: Double) -> Bool {
        if let expected, abs(masterTime - expected) > Self.maxJump {
            return false
        }
        marks.append((Double(sourceFrames) * outputRate / sourceRate, masterTime))
        if marks.count > Self.maxMarks {
            marks.removeFirst(marks.count - Self.maxMarks)
        }
        sourceFrames += frames
        expected = masterTime + Double(frames) / sourceRate
        return true
    }

    /// Giờ thu (mili giây từ 1970) của mẫu `index` ở ``outputRate``; `nil` khi chưa có khối nào.
    public func pts(ofSample index: Int64) -> UInt64? {
        let position = Double(index)
        guard let mark = marks.last(where: { $0.index <= position }) ?? marks.first else {
            return nil
        }
        let milliseconds = (mark.at + (position - mark.index) / outputRate) * 1000
        guard milliseconds.isFinite, milliseconds >= 0, milliseconds < 1e15 else {
            return nil
        }
        return UInt64(milliseconds.rounded())
    }
}

/// Tình trạng gửi tiếng chương trình ở máy chủ (mục 2).
public enum NodeProgramAudioHostStatus: Sendable, Hashable {
    /// Công tắc tắt.
    case off
    /// Bật mà chưa máy con nào nhận: thiết bị không bị giữ.
    case waiting
    /// Đang mở thiết bị.
    case starting
    /// Thiết bị không cắm hay chưa chọn thiết bị nào.
    case noDevice
    /// Đang gửi nhưng tín hiệu im quá ``NodeProgramAudioHostState/quietLimit`` giây.
    case noSignal(nodes: Int)
    case sending(nodes: Int)
}

/// Luật chạy của bộ gửi (thuần): khi nào phải giữ thiết bị, khi nào coi là không có tín hiệu.
public struct NodeProgramAudioHostState: Sendable {
    /// Máy con cuối cùng đi rồi thì giữ thiết bị thêm chừng này giây (máy con nối lại ngay thì không mở lại).
    public static let closeDelay: TimeInterval = 2
    public static let quietLimit: TimeInterval = 10
    /// −70 dBFS.
    public static let quietPeak: Float = 0.000_316

    public enum Source: Sendable, Hashable {
        case closed
        case opening
        case missing
        case running
    }

    public private(set) var isOn = false
    public private(set) var nodes = 0
    private var neededUntil: TimeInterval?
    private var heardAt: TimeInterval?

    public init() {}

    /// Cập nhật rồi trả: có phải giữ thiết bị thu lúc này không.
    public mutating func update(isOn next: Bool, nodes count: Int, now: TimeInterval) -> Bool {
        isOn = next
        nodes = count
        guard next else {
            neededUntil = nil
            return false
        }
        if count > 0 {
            neededUntil = now + Self.closeDelay
            return true
        }
        guard let neededUntil, now < neededUntil else {
            self.neededUntil = nil
            return false
        }
        return true
    }

    /// Bộ thu vừa mở: đếm im lặng lại từ đầu.
    public mutating func started(now: TimeInterval) {
        heardAt = now
    }

    /// Đỉnh (0…1) của một khối vừa thu.
    public mutating func heard(peak: Float, now: TimeInterval) {
        if peak >= Self.quietPeak {
            heardAt = now
        }
    }

    public func status(source: Source, now: TimeInterval) -> NodeProgramAudioHostStatus {
        guard isOn else {
            return .off
        }
        switch source {
        case .missing:
            return .noDevice
        case .closed:
            return nodes > 0 ? .starting : .waiting
        case .opening:
            return .starting
        case .running:
            guard nodes > 0 else {
                return .waiting
            }
            if let heardAt, now - heardAt > Self.quietLimit {
                return .noSignal(nodes: nodes)
            }
            return .sending(nodes: nodes)
        }
    }
}
