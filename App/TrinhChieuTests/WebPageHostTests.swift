import CoreAudio
import CoreModel
import Foundation
import Testing
import WebKit

@testable import TrinhChieu

/// TH.1 PR 2: cửa sổ trang của Nguồn trang web.
@Suite("Cửa sổ trang của Nguồn trang web")
@MainActor
struct WebPageHostTests {
    @Test("Cỡ cửa sổ bằng điểm cho khung chụp đúng số điểm ảnh của trang")
    func pointSize() {
        let size = WebPageHost.pointSize(PixelSize(width: 1920, height: 1080), scale: 2)
        #expect(size == NSSize(width: 960, height: 540))
        // Màn tỉ lệ 1 (hay giá trị lạ) không làm cửa sổ to gấp đôi.
        #expect(
            WebPageHost.pointSize(PixelSize(width: 1280, height: 720), scale: 0) == NSSize(width: 1280, height: 720))
    }

    @Test("CSS riêng chèn bằng chuỗi JSON, không phá được mã chèn")
    func customCSS() {
        #expect(WebPageHost.userContent(css: "").userScripts.isEmpty)
        let scripts = WebPageHost.userContent(css: "body{color:red}</style><script>alert(1)</script>\"'").userScripts
        #expect(scripts.count == 1)
        let source = scripts.first?.source ?? ""
        #expect(source.contains("s.textContent=\"body{color:red}<\\/style><script>alert(1)<\\/script>\\\"'\""))
        #expect(scripts.first?.isForMainFrameOnly == true)
    }

    @Test("Lỗi tải ra câu báo không trách người dùng, có cách xử lý")
    func messages() {
        for code in [
            NSURLErrorNotConnectedToInternet, NSURLErrorCannotFindHost, NSURLErrorTimedOut,
            NSURLErrorServerCertificateUntrusted, 999_999,
        ] {
            let text = WebPageHost.message(code)
            #expect(!text.isEmpty)
            #expect(!text.contains("bạn sai"))
        }
        #expect(WebPageHost.message(NSURLErrorTimedOut).contains("Tải lại"))
    }

    @Test("Địa chỉ không hợp lệ thì báo lỗi, không tải")
    func badAddress() {
        let host = WebPageHost(id: InputSourceID("web-test"), page: WebPageRef(url: "file:///etc/hosts"), scale: 2)
        defer { host.close() }
        host.load()
        if case .failed = host.phase {} else { Issue.record("Địa chỉ file: phải bị từ chối") }
        #expect(host.webView.url == nil)
    }

    @Test("Cửa sổ trang không bị macOS kéo về trong màn")
    func unconstrained() {
        let window = WebPageWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered,
            defer: true)
        let far = NSRect(x: -50_000, y: -50_000, width: 100, height: 100)
        #expect(window.constrainFrameRect(far, to: NSScreen.main) == far)
        #expect(window.canBecomeKey)
    }
}

/// TH.1 PR 3: dòng trạng thái thẻ Nguồn trang web.
@Suite("Thẻ Nguồn trang web")
@MainActor
struct WebPageCardTests {
    let source = InputSource(
        id: InputSource.newWebPageID(), name: "Đố vui", kind: .webPage(WebPageRef(url: "https://kahoot.it")))

    @Test("Quá ngân sách, Giữ hình, lỗi tải, chế độ chậm: câu báo đúng, lỗi thì chờ")
    func states() {
        let denied = CaptureSourceCard.webState(
            source, status: .running, denied: true, liveLayer: nil, held: false, slow: false)
        #expect(denied.text == String(localized: "Đã có 2 trang web đang chạy"))
        #expect(denied.isWaiting)
        let held = CaptureSourceCard.webState(
            source, status: .running, denied: false, liveLayer: .zoom, held: true, slow: false)
        #expect(held.text == String(localized: "Đang giữ hình · LED đứng ở khung trước"))
        let heldLong = CaptureSourceCard.webState(
            source, status: .running, denied: false, liveLayer: .zoom, held: true, slow: false, heldLong: true)
        #expect(heldLong.text == String(localized: "Đang giữ hình quá 2 phút · bấm Thả hình khi xong"))
        let failed = CaptureSourceCard.webState(
            source, status: .failed("Máy chưa có mạng."), denied: false, liveLayer: nil, held: false, slow: false)
        #expect(failed.isWaiting && failed.hint == "Máy chưa có mạng.")
        let slow = CaptureSourceCard.webState(
            source, status: .running, denied: false, liveLayer: nil, held: false, slow: true)
        #expect(slow.text.contains("kahoot.it") && slow.hint != nil)
        let idle = CaptureSourceCard.webState(
            source, status: nil, denied: false, liveLayer: nil, held: false, slow: false)
        #expect(!idle.isWaiting)
    }
}

/// TH.1 PR 3b: phần chạy trên luồng tiếng của tiếng trang web.
@Suite("Tiếng trang web vào cặp kênh của tiếng clip")
struct TapMixerTests {
    /// Bộ đệm xen kẽ `channels` kênh, `frames` khung.
    final class Buffers {
        let storage: UnsafeMutablePointer<Float>
        let list: UnsafeMutableAudioBufferListPointer
        let frames: Int
        init(channels: Int, frames: Int, fill: (Int, Int) -> Float = { _, _ in 0 }) {
            self.frames = frames
            storage = .allocate(capacity: channels * frames)
            for frame in 0..<frames {
                for channel in 0..<channels { storage[frame * channels + channel] = fill(frame, channel) }
            }
            list = AudioBufferList.allocate(maximumBuffers: 1)
            list[0] = AudioBuffer(
                mNumberChannels: UInt32(channels), mDataByteSize: UInt32(channels * frames * 4),
                mData: UnsafeMutableRawPointer(storage))
        }
        func sample(_ frame: Int, _ channel: Int, channels: Int) -> Float { storage[frame * channels + channel] }
        deinit {
            storage.deallocate()
            list.unsafeMutablePointer.deallocate()
        }
    }

    @Test("Hai kênh cuối của đầu vào vào đúng cặp kênh ra, kênh khác im; tắt thì mờ dần chứ không cắt")
    func render() {
        // Đầu vào: 4 kênh của thiết bị (giá trị 9, không được lọt ra) rồi 2 kênh tap (0,5 và -0,5).
        let input = Buffers(channels: 6, frames: 480) { _, channel in channel < 4 ? 9 : (channel == 4 ? 0.5 : -0.5) }
        let output = Buffers(channels: 8, frames: 480)
        let mixer = TapMixer(pairFirst: 4, sampleRate: 1_600)  // 0,3 giây = 480 khung.
        mixer.setTarget(1)
        mixer.render(input: UnsafePointer(input.list.unsafePointer), output: output.list.unsafeMutablePointer)
        #expect(abs(output.sample(479, 4, channels: 8) - 0.5) < 0.001)
        #expect(abs(output.sample(479, 5, channels: 8) + 0.5) < 0.001)
        #expect(output.sample(0, 4, channels: 8) < 0.01)
        for channel in [0, 1, 2, 3, 6, 7] { #expect(output.sample(479, channel, channels: 8) == 0) }
        mixer.setTarget(0)
        mixer.render(input: UnsafePointer(input.list.unsafePointer), output: output.list.unsafeMutablePointer)
        #expect(output.sample(0, 4, channels: 8) > 0.49)
        #expect(abs(output.sample(479, 4, channels: 8)) < 0.001)
    }

    @Test("Cặp kênh vượt số kênh của thiết bị, đầu vào trống: không ghi gì, không sập")
    func outOfRange() {
        let input = Buffers(channels: 2, frames: 16) { _, _ in 0.3 }
        let output = Buffers(channels: 2, frames: 16)
        let mixer = TapMixer(pairFirst: 24, sampleRate: 48_000)
        mixer.setTarget(1)
        mixer.render(input: UnsafePointer(input.list.unsafePointer), output: output.list.unsafeMutablePointer)
        #expect(output.sample(15, 0, channels: 2) == 0)
        let empty = Buffers(channels: 0, frames: 0)
        mixer.render(input: UnsafePointer(empty.list.unsafePointer), output: output.list.unsafeMutablePointer)
    }
}

@MainActor
@Suite("Cảnh báo Nguồn trang web (TH.1)")
struct WebPageWarningTests {
    @Test("Chỉ trang đang lên màn mới lên thanh cảnh báo; ngốn bộ nhớ thì báo kể cả trang chạy sẵn; ổn thì nil")
    func problemText() {
        let air = InputSourceID("air")
        let ready = InputSourceID("ready")
        let names = [air: "Kahoot", ready: "Bảng điểm"]
        #expect(
            WebPageSources.problemText(statuses: [air: .running], onAir: [air], memoryHeavy: [], names: names) == nil)
        let failedReady = WebPageSources.problemText(
            statuses: [ready: .failed("mất mạng")], onAir: [air], memoryHeavy: [], names: names)
        #expect(failedReady == nil)
        let crashed = WebPageSources.problemText(statuses: [air: .crashed], onAir: [air], memoryHeavy: [], names: names)
        #expect(crashed?.contains("Kahoot") == true)
        let heavy = WebPageSources.problemText(
            statuses: [ready: .running], onAir: [], memoryHeavy: [ready], names: names)
        #expect(heavy?.contains("Bảng điểm") == true)
    }

    @Test("Trang chưa có tiến trình thì không đọc bộ nhớ, không sập")
    func footprintWithoutProcess() {
        let host = WebPageHost(id: InputSourceID("mem"), page: WebPageRef(url: "about:blank"), scale: 2)
        _ = host.memoryFootprint
        host.close()
    }
}

/// Bộ thu giả: đếm số lần đóng.
private final class FakeWebAudioSession: WebAudioSession, @unchecked Sendable {
    private let lock = NSLock()
    private var closedCount = 0
    var closed: Int { lock.withLock { closedCount } }
    func setTarget(_ gain: Float) {}
    func close() { lock.withLock { closedCount += 1 } }
}

/// Bản giả Core Audio: dò tiến trình luôn thấy một tiến trình, dựng bộ thu mất `delay` giây (như khi `coreaudiod` chờ
/// hộp quyền thu âm thanh hệ thống).
private final class SlowAudioBackendProbe: @unchecked Sendable {
    let lock = NSLock()
    var made: [FakeWebAudioSession] = []

    func backend(delay: Double) -> WebAudioBackend {
        WebAudioBackend(
            queue: DispatchQueue(label: "test.web-audio"), scan: { _ in [42] },
            make: { [self] _ in
                Thread.sleep(forTimeInterval: delay)
                let session = FakeWebAudioSession()
                lock.withLock { made.append(session) }
                return .success(session)
            })
    }
}

@MainActor
@Suite("Tiếng trang web: dựng bộ thu không chặn luồng chính (thử tay 25/12, đứng 4,25 giây)")
struct WebPageAudioBackendTests {
    private func waitUntil(_ seconds: Double, _ condition: () -> Bool) async {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try? await Task.sleep(for: .milliseconds(20)) }
    }

    @Test("Dựng chậm 1,5 giây: update trả về ngay, trang tắt tiếng trong lúc dựng, xong thì có bộ thu")
    func slowBuildDoesNotBlock() async {
        let probe = SlowAudioBackendProbe()
        let audio = WebPageAudio(backend: probe.backend(delay: 1.5))
        let host = WebPageHost(id: InputSourceID("audio"), page: WebPageRef(url: "about:blank"), scale: 2)
        defer {
            audio.stop()
            host.close()
        }
        audio.apply(device: nil, pair: nil)
        let start = Date()
        audio.update(hosts: [host], audible: [host.id])
        #expect(Date().timeIntervalSince(start) < 0.2)
        await waitUntil(1) { audio.building }
        #expect(audio.building)
        #expect(!audio.hasSession)
        await waitUntil(4) { audio.hasSession }
        #expect(audio.hasSession)
        #expect(!audio.building)
    }

    @Test("Gỡ nguồn trong lúc dựng: bộ thu về muộn bị đóng, không giữ lại")
    func lateResultIsClosed() async {
        let probe = SlowAudioBackendProbe()
        let audio = WebPageAudio(backend: probe.backend(delay: 0.8))
        let host = WebPageHost(id: InputSourceID("late"), page: WebPageRef(url: "about:blank"), scale: 2)
        defer { host.close() }
        audio.update(hosts: [host], audible: [host.id])
        await waitUntil(1) { audio.building }
        audio.stop()
        await waitUntil(3) { probe.lock.withLock { probe.made.first?.closed == 1 } }
        #expect(probe.lock.withLock { probe.made.first?.closed } == 1)
        #expect(!audio.hasSession)
    }
}
