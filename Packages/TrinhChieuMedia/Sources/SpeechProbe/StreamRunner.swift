import Foundation
import SpeechProbeKit

/// Nơi gom sự kiện của lần đo, chuyển chữ chốt sang đường ống dịch.
actor EventRecorder {
    private(set) var events: [ProbeEvent] = []
    private let pipeline: TranslationPipeline?

    init(pipeline: TranslationPipeline?) {
        self.pipeline = pipeline
    }

    func record(_ new: [ProbeEvent]) async {
        events += new
        for event in new {
            if event.kind == .error {
                Console.err("[\(String(format: "%.1f", event.at)) s] \(event.detail ?? "lỗi") \(event.text)")
            }
            await pipeline?.add(event)
        }
    }
}

/// Bộ đọc tin nhắn của một dịch vụ; chỉ tác vụ nhận gọi, tuần tự, nên giữ trạng thái được.
final class MessageParser: @unchecked Sendable {
    private let body: (Data, TimeInterval) throws -> ParseOutput

    init(_ body: @escaping (Data, TimeInterval) throws -> ParseOutput) {
        self.body = body
    }

    func parse(_ data: Data, at time: TimeInterval) throws -> ParseOutput {
        try body(data, time)
    }
}

/// Một khung WebSocket gửi đi.
enum Frame: Sendable {
    case text(String)
    case binary(Data)

    var message: URLSessionWebSocketTask.Message {
        switch self {
        case .text(let value): .string(value)
        case .binary(let value): .data(value)
        }
    }
}

/// Một kết nối WebSocket gửi âm thanh theo nhịp thời gian thật.
struct StreamRunner: Sendable {
    struct Outcome: Sendable {
        /// Số khối đã gửi xong.
        var sentChunks: Int
        /// Kết nối đóng trước khi gửi hết âm thanh.
        var closedEarly: Bool
        var setupComplete: Bool
        var resumptionHandle: String?
    }

    let request: URLRequest
    let start: Frame?
    /// Chờ dịch vụ báo sẵn sàng trước khi gửi âm thanh (Gemini).
    let waitForSetup: Bool
    let encode: @Sendable (Data) -> Frame
    let end: @Sendable (_ sentChunks: Int) -> Frame
    /// Thời gian chờ kết quả còn lại sau khi gửi hết âm thanh.
    let drain: TimeInterval
    let parser: MessageParser
    let clock: ProbeClock
    let recorder: EventRecorder
    let pipeline: TranslationPipeline?

    func run(chunks: [Data], from first: Int) async throws -> Outcome {
        let task = URLSession.shared.webSocketTask(with: request)
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
        defer { task.cancel(with: .normalClosure, reason: nil) }
        if let start {
            try await task.send(start.message)
        }
        let state = ReceiveState()
        let receiver = Task {
            try await receive(task, state: state)
        }
        if waitForSetup {
            let deadline = ContinuousClock.now + .seconds(15)
            while await !state.setupComplete, await !state.closed, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            guard await state.setupComplete else {
                receiver.cancel()
                return Outcome(sentChunks: first, closedEarly: true, setupComplete: false, resumptionHandle: nil)
            }
        }
        var sent = first
        for index in first..<chunks.count {
            if await state.closed {
                break
            }
            let due = clock.instant(at: Double(index) * ProbeAudio.chunkDuration)
            try await Task.sleep(until: due, clock: .continuous)
            do {
                try await task.send(encode(chunks[index]).message)
            } catch {
                break
            }
            sent = index + 1
            await pipeline?.tick(at: Double(sent) * ProbeAudio.chunkDuration)
        }
        let closedEarly = sent < chunks.count
        if !closedEarly {
            await state.markEndSent()
            try? await task.send(end(sent).message)
            let deadline = ContinuousClock.now + .seconds(drain)
            while await !state.finished, await !state.closed, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(50))
                await pipeline?.tick(at: clock.now())
            }
        }
        receiver.cancel()
        if let error = await state.error {
            throw error
        }
        return Outcome(
            sentChunks: sent, closedEarly: closedEarly, setupComplete: await state.setupComplete,
            resumptionHandle: await state.resumptionHandle)
    }

    private func receive(_ task: URLSessionWebSocketTask, state: ReceiveState) async throws {
        while !Task.isCancelled {
            let message: URLSessionWebSocketTask.Message
            do {
                message = try await task.receive()
            } catch {
                let reason = task.closeReason.map { String(decoding: $0, as: UTF8.self) } ?? ""
                if !(await state.finished) {
                    let detail = "kết nối đóng (mã \(task.closeCode.rawValue)): \(error.localizedDescription)"
                    await recorder.record([ProbeEvent(kind: .error, at: clock.now(), text: reason, detail: detail)])
                }
                await state.close()
                return
            }
            let data: Data
            switch message {
            case .data(let value): data = value
            case .string(let value): data = Data(value.utf8)
            @unknown default: continue
            }
            do {
                let output = try parser.parse(data, at: clock.now())
                await recorder.record(output.events)
                await state.update(output)
                if await state.finished {
                    return
                }
            } catch {
                await state.fail(error)
                return
            }
        }
    }
}

/// Trạng thái phía nhận, đọc từ phía gửi.
actor ReceiveState {
    private(set) var setupComplete = false
    private(set) var finished = false
    private(set) var closed = false
    /// Thông báo kết thúc chỉ tính sau khi đã gửi khung kết thúc: Deepgram có thể gửi `Metadata` sớm.
    private var endSent = false
    private(set) var resumptionHandle: String?
    private(set) var error: (any Error)?

    func update(_ output: ParseOutput) {
        setupComplete = setupComplete || output.setupComplete
        finished = finished || (endSent && output.finished)
        resumptionHandle = output.resumptionHandle ?? resumptionHandle
    }

    func close() {
        closed = true
    }

    func markEndSent() {
        endSent = true
    }

    func fail(_ error: any Error) {
        self.error = error
        closed = true
    }
}
