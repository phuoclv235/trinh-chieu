import AVFoundation
import Foundation
import LiveCaption
import Security
import SpeechProbeKit

/// Ghi ra terminal.
enum Console {
    static func out(_ text: String) {
        FileHandle.standardOutput.write(Data((text + "\n").utf8))
    }

    static func err(_ text: String) {
        FileHandle.standardError.write(Data((text + "\n").utf8))
    }
}

/// Khoá API trong Keychain: dịch vụ `trinhchieu-probe`, tài khoản là tên dịch vụ. Không ghi khoá ra tệp hay nhật ký.
enum Keychain {
    static let service = "trinhchieu-probe"

    static func key(for account: String) throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
            let key = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !key.isEmpty
        else {
            throw ProbeError.invalidArgument(
                "Chưa có khoá \(account) trong Keychain (mã \(status)). "
                    + "Chạy: security add-generic-password -s \(service) -a \(account) -w")
        }
        return key
    }
}

/// Đọc tệp âm thanh bất kỳ AVFoundation đọc được, đổi về 16 kHz, một kênh, Int16.
enum AudioLoader {
    static func load(_ url: URL) throws -> ProbeAudio {
        let file = try AVAudioFile(forReading: url)
        let input = file.processingFormat
        guard
            let output = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: Double(ProbeAudio.sampleRate), channels: 1,
                interleaved: true),
            let converter = AVAudioConverter(from: input, to: output),
            let source = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: AVAudioFrameCount(file.length))
        else {
            throw ProbeError.invalidArgument("Không đổi được định dạng âm thanh của \(url.lastPathComponent).")
        }
        try file.read(into: source)
        let ratio = Double(ProbeAudio.sampleRate) / input.sampleRate
        let capacity = AVAudioFrameCount(Double(source.frameLength) * ratio) + 4_096
        guard let target = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
            throw ProbeError.invalidArgument("Không cấp được bộ đệm âm thanh.")
        }
        let feeder = Feeder(source)
        var error: NSError?
        let status = converter.convert(to: target, error: &error) { _, inputStatus in
            feeder.next(inputStatus)
        }
        if status == .error {
            throw error ?? ProbeError.invalidArgument("Đổi âm thanh lỗi.")
        }
        guard let channel = target.int16ChannelData?[0] else {
            throw ProbeError.invalidArgument("Âm thanh sau khi đổi rỗng.")
        }
        return ProbeAudio(samples: Array(UnsafeBufferPointer(start: channel, count: Int(target.frameLength))))
    }

    /// Đưa cả tệp vào bộ đổi một lần, rồi báo hết dữ liệu. Bộ đổi gọi lại đồng bộ trong `convert`.
    private final class Feeder: @unchecked Sendable {
        private let buffer: AVAudioPCMBuffer
        private var fed = false

        init(_ buffer: AVAudioPCMBuffer) {
            self.buffer = buffer
        }

        func next(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
            if fed {
                status.pointee = .endOfStream
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
    }
}

/// Đồng hồ đơn điệu của lần đo: giây từ lúc gửi khối âm thanh đầu tiên.
struct ProbeClock: Sendable {
    let origin: ContinuousClock.Instant

    init() {
        origin = .now
    }

    func now() -> TimeInterval {
        seconds(ContinuousClock.now - origin)
    }

    func instant(at offset: TimeInterval) -> ContinuousClock.Instant {
        origin + .nanoseconds(Int64(offset * 1_000_000_000))
    }

    private func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

/// Gọi Claude Messages API để dịch.
struct ClaudeTranslator: ProbeTranslator {
    let key: String
    let mode: TranslationMode
    let fallbacks: Bool

    func translate(_ prompt: TranslationPrompt) async throws -> TranslatorReply {
        var request = URLRequest(url: ClaudeMessages.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.httpBody = try ClaudeMessages.body(prompt, mode: mode, fallbacks: fallbacks)
        for (name, value) in ClaudeMessages.headers(mode: mode, fallbacks: fallbacks) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        let (data, _) = try await URLSession.shared.data(for: request)
        return try ClaudeMessages.parse(data)
    }
}
