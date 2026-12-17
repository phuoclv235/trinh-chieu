import CoreModel
import Foundation

/// Một lần Bật phiên dịch, từ tiếng vào tới khung phụ đề (TP.2, TP.4): bộ nhận dạng cho lời gốc, ``CaptionSession``
/// (lớp chốt sớm, Kinh Thánh, dịch máy) cho khung phụ đề; nhịp 4 lần mỗi giây đẩy khung mới ra `onFrame`.
///
/// Không bao giờ ném lỗi ra ngoài: bộ nhận dạng tự nối lại, bộ dịch lỗi chỉ mất dòng của câu đó. `onFrame` và
/// `onHealth` được gọi ngoài luồng chính; người gọi tự chuyển về luồng chính nếu cần.
public actor InterpretationEngine {
    public let session: CaptionSession
    private let transcriber: any SpeechTranscribing
    private let clock: any CaptionClock
    private let onFrame: @Sendable (CaptionFrameSnapshot) -> Void
    private let onSegment: @Sendable (TranscriptSegment) -> Void
    private let onCaptionFrame: @Sendable (CaptionFrame) -> Void
    private var pump: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var health: Task<Void, Never>?
    private var lastFrame: CaptionFrameSnapshot?
    private var running = false

    /// Nhịp đẩy khung, giây.
    public static let tickInterval: TimeInterval = 0.25

    /// - Parameters:
    ///   - origin: mốc giây 0, trùng mốc của bộ nhận dạng.
    ///   - onHealth: tình trạng đường dịch (chậm, lỗi liên tiếp).
    ///   - onSegment: mọi đoạn bộ nhận dạng gửi (nháp và chốt), trước lớp chốt sớm; để ghi nhật ký chẩn đoán.
    ///   - onCaptionFrame: khung đầy đủ (mỗi dòng có id, nguồn gốc) cùng lúc với `onFrame`, cho trang phụ đề trên
    ///     điện thoại (TP.7) và phụ đề gốc của Zoom (TP.6): cả hai cần id để gửi mỗi dòng đúng một lần.
    public init(
        configuration: CaptionSessionConfiguration, transcriber: any SpeechTranscribing,
        translator: any TextTranslating, scripture: any ScriptureTextProviding, glossary: Glossary,
        clock: any CaptionClock = SystemCaptionClock(), origin: Date,
        onFrame: @escaping @Sendable (CaptionFrameSnapshot) -> Void,
        onHealth: @escaping @Sendable (CaptionSessionHealth) -> Void = { _ in },
        onUnit: @escaping @Sendable (SourceUnit) -> Void = { _ in },
        onSegment: @escaping @Sendable (TranscriptSegment) -> Void = { _ in },
        onCaptionFrame: @escaping @Sendable (CaptionFrame) -> Void = { _ in }
    ) {
        self.transcriber = transcriber
        self.clock = clock
        self.onFrame = onFrame
        self.onSegment = onSegment
        self.onCaptionFrame = onCaptionFrame
        session = CaptionSession(
            configuration: configuration, translator: translator, scripture: scripture, glossary: glossary,
            clock: clock, origin: origin)
        let events = session.events
        health = Task {
            for await event in events {
                switch event {
                case .health(let value): onHealth(value)
                case .unit(let unit): onUnit(unit)
                default: break
                }
            }
        }
    }

    public var isRunning: Bool { running }

    /// Bắt đầu nghe `languages`. Gọi lại khi đang chạy thì bỏ qua.
    public func start(languages: [CaptionLanguage], hints: [String] = []) async {
        guard !running else { return }
        running = true
        let stream: AsyncThrowingStream<TranscriptSegment, any Error>
        do {
            stream = try await transcriber.start(languages: languages, hints: hints)
        } catch {
            // Bộ nhận dạng không mở được dòng: giữ trạng thái chạy để người trực Tắt rồi Bật lại.
            return
        }
        let session = self.session
        let onSegment = self.onSegment
        pump = Task {
            do {
                for try await segment in stream {
                    onSegment(segment)
                    await session.ingest(segment)
                }
            } catch {
                // Dòng kết thúc vì lỗi: phần còn lại vẫn chạy, khung giữ chữ cuối tới khi tự xoá.
            }
        }
        let interval = Self.tickInterval
        let clock = self.clock
        ticker = Task {
            while !Task.isCancelled {
                try? await clock.sleep(for: interval)
                guard !Task.isCancelled else { return }
                await self.tick()
            }
        }
    }

    /// Âm thanh PCM 16 kHz một kênh.
    public func append(_ samples: [Int16]) async {
        guard running else { return }
        await transcriber.append(samples)
    }

    /// Một nhịp: cắt câu khi lặng, hết giờ dịch, đẩy khung nếu đổi.
    func tick() async {
        await session.tick()
        let full = await session.frame()
        let frame = full.snapshot
        guard frame != lastFrame else { return }
        lastFrame = frame
        onFrame(frame)
        onCaptionFrame(full)
    }

    /// Đang chiếu bài hát: nghỉ, không dịch.
    public func setResting(_ resting: Bool) async {
        await session.setResting(resting)
    }

    public func update(_ configuration: CaptionSessionConfiguration) async {
        await session.update(configuration)
    }

    /// Tắt: dừng nghe, huỷ việc dịch, đẩy một khung trống.
    public func stop() async {
        guard running else { return }
        running = false
        ticker?.cancel()
        ticker = nil
        await transcriber.finish()
        pump?.cancel()
        pump = nil
        await session.reset()
        lastFrame = CaptionFrameSnapshot(lines: [:])
        onFrame(CaptionFrameSnapshot(lines: [:]))
        onCaptionFrame(CaptionFrame())
    }

    /// Dừng hẳn, đóng dòng sự kiện.
    public func shutdown() async {
        await stop()
        await session.finish()
        health?.cancel()
        health = nil
    }
}
