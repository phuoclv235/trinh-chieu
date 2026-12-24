// TH.1 PR 0: bản thử Nguồn trang web. Không vào sản phẩm.
//
// Trả lời năm câu ở `plans/giai-doan-8/TH.1-nguon-trang-web.md` mục 3:
//   1. Cách A: `WKWebView` trong cửa sổ của app, chụp cửa sổ bằng ScreenCaptureKit. Cửa sổ bị che, thu nhỏ, đẩy
//      ra ngoài màn, ẩn đi thì khung còn chạy không, bao nhiêu khung mỗi giây; so khi phát hiện che của WebKit bật
//      (mặc định) và tắt (lệnh nội bộ `_setWindowOcclusionDetectionEnabled:`). Ba trang: chữ tĩnh, canvas động,
//      video HTML5 (canvas qua `captureStream`, hoặc tệp `--video`).
//   2. Cách B: `takeSnapshot` theo nhịp ở 1280 × 720 và 1920 × 1080: số khung mỗi giây, CPU.
//   3. Nền trong suốt (`drawsBackground` tắt) có giữ được alpha qua hai đường không.
//   4. Tiếng: tiến trình nào của WebKit phát tiếng, ra thiết bị nào; tắt tiếng bằng lệnh công khai được không;
//      thu tiếng riêng của trang bằng process tap (tắt đường ra gốc) và bằng ScreenCaptureKit, độ trễ.
//   5. Bộ nhớ, CPU của tiến trình WebKit với một và hai trang.
//
// Dựng: `Tools/web-probe/build.sh`. Chạy: `Tools/web-probe/web-probe [--only a,b,alpha,audio,mem] [--seconds 5]
// [--video tệp.mp4] [--watch 60]`. `--watch N` mở trang canvas, tắt phát hiện che và in số khung mỗi giây trong N
// giây để thử tay chuyển Space hoặc khoá màn. Cần quyền Ghi màn hình (câu 1, 3, 4b) và Thu âm thanh hệ thống (4a)
// cho ứng dụng chạy lệnh này.

import AppKit
import AudioToolbox
import CoreAudio
import CoreMedia
import Darwin
import ScreenCaptureKit
import WebKit

setvbuf(stdout, nil, _IONBF, 0)

let arguments = CommandLine.arguments
func option(_ name: String) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    return arguments[index + 1]
}
let only: Set<String> = Set((option("--only") ?? "a,b,alpha,audio,mem").split(separator: ",").map(String.init))
let seconds = Double(option("--seconds") ?? "5") ?? 5
let videoPath = option("--video")
let watchSeconds = Double(option("--watch") ?? "0") ?? 0
let parkSeconds = Double(option("--park") ?? "600") ?? 600

func log(_ text: String) { print(text) }
func pad(_ text: String, _ width: Int) -> String {
    text.count >= width ? text : text + String(repeating: " ", count: width - text.count)
}

// MARK: - Trang mẫu

func pageHTML(_ mode: String) -> String {
    let videoTag: String
    if let videoPath {
        videoTag =
            "<video src=\"\(URL(fileURLWithPath: videoPath).lastPathComponent)\" muted autoplay loop playsinline></video>"
    } else {
        videoTag = ""
    }
    return """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html,body{margin:0;height:100%;overflow:hidden;font-family:-apple-system,sans-serif;color:#f2efe9;
          background:linear-gradient(135deg,#14161a,#3a2a24)}
        body.transparent{background:transparent}
        .box{position:absolute;width:200px;height:200px;background:#c8553d;left:50%;top:50%;margin:-100px}
        canvas,video{position:absolute;left:0;top:0;width:100%;height:100%}
        h1{font-size:64px;margin:80px}
        </style></head><body>\(mode == "file" ? videoTag : "")<script>
        const mode='\(mode)';
        document.body.className=mode;
        window.f=0;
        function wavURL(){const sr=48000,n=sr*2,buf=new ArrayBuffer(44+n*2),v=new DataView(buf);
          const w=(o,s)=>{for(let i=0;i<s.length;i++)v.setUint8(o+i,s.charCodeAt(i))};
          w(0,'RIFF');v.setUint32(4,36+n*2,true);w(8,'WAVE');w(12,'fmt ');v.setUint32(16,16,true);v.setUint16(20,1,true);
          v.setUint16(22,1,true);v.setUint32(24,sr,true);v.setUint32(28,sr*2,true);v.setUint16(32,2,true);
          v.setUint16(34,16,true);w(36,'data');v.setUint32(40,n*2,true);
          for(let i=0;i<n;i++)v.setInt16(44+i*2,Math.sin(2*Math.PI*440*i/sr)*12000,true);
          return URL.createObjectURL(new Blob([buf],{type:'audio/wav'}));}
        if(mode==='static'){document.body.innerHTML+='<h1>Trang tĩnh: Chúa Nhật 27/12</h1>';}
        if(mode==='transparent'){document.body.innerHTML='<div class="box"></div>';}
        if(mode==='canvas'||mode==='video'){
          const c=document.createElement('canvas');c.width=1280;c.height=720;const g=c.getContext('2d');
          function draw(){window.f++;g.fillStyle='#14161a';g.fillRect(0,0,1280,720);g.fillStyle='#c8553d';
            g.fillRect((window.f*8)%1280,300,120,120);g.fillStyle='#f2efe9';g.font='48px sans-serif';
            g.fillText('khung '+window.f,40,80);requestAnimationFrame(draw);}
          draw();
          if(mode==='canvas'){document.body.appendChild(c);}
          else{const vd=document.createElement('video');vd.muted=true;vd.autoplay=true;vd.playsInline=true;
            vd.srcObject=c.captureStream(60);document.body.appendChild(vd);vd.play();}
        }
        if(mode==='file'){const vd=document.querySelector('video');
          function tick(){window.f=Math.round((vd.currentTime||0)*30);requestAnimationFrame(tick);}tick();}
        if(mode==='audio'){document.body.innerHTML+='<h1>Trang có tiếng</h1>';window.tone=new Audio(wavURL());
          window.tone.loop=true;}
        window.startTone=()=>{window.tone.currentTime=0;return window.tone.play().then(()=>'ok').catch(e=>'lỗi '+e)};
        window.stopTone=()=>{window.tone.pause();return 'ok'};
        </script></body></html>
        """
}

// MARK: - Tiện ích chờ

final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        done = true
        return true
    }
}

/// Chạy `operation`, quá `limit` giây thì trả `nil` (không chờ tác vụ treo, ví dụ hộp hỏi quyền).
@MainActor
func withTimeout<T>(_ limit: Double, _ operation: @escaping @MainActor () async -> T) async -> T? {
    await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
        let once = Once()
        Task { @MainActor in
            let value = await operation()
            if once.claim() { continuation.resume(returning: value) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) {
            if once.claim() { continuation.resume(returning: nil) }
        }
    }
}

@MainActor
func pause(_ value: Double) async {
    try? await Task.sleep(nanoseconds: UInt64(value * 1_000_000_000))
}

// MARK: - Đo tiến trình

let timebase: mach_timebase_info_data_t = {
    var info = mach_timebase_info_data_t()
    mach_timebase_info(&info)
    return info
}()

struct ProcessSample {
    var cpuNanoseconds: UInt64
    var footprint: UInt64
}

func sample(_ pid: pid_t) -> ProcessSample? {
    var info = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &info) { pointer in
        pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
    }
    guard result == 0 else { return nil }
    let ticks = info.ri_user_time + info.ri_system_time
    return ProcessSample(
        cpuNanoseconds: ticks * UInt64(timebase.numer) / UInt64(timebase.denom), footprint: info.ri_phys_footprint)
}

func processName(_ pid: pid_t) -> String {
    var buffer = [CChar](repeating: 0, count: 256)
    proc_name(pid, &buffer, UInt32(buffer.count))
    return String(cString: buffer)
}

/// Mọi tiến trình WebKit (WebContent, GPU, Networking) đang chạy: số hiệu và tên.
func webKitProcesses() -> [pid_t] {
    let count = proc_listallpids(nil, 0)
    guard count > 0 else { return [] }
    var pids = [pid_t](repeating: 0, count: Int(count) * 2)
    let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    return pids.prefix(Int(max(filled, 0))).filter { $0 > 0 && processName($0).hasPrefix("com.apple.WebKit") }
}

/// Đo CPU (% một lõi) và bộ nhớ của các tiến trình trong `seconds` giây.
@MainActor
func measure(_ pids: [pid_t], over value: Double) async -> [(pid_t, Double, UInt64)] {
    let start = pids.map { sample($0) }
    let startTime = DispatchTime.now().uptimeNanoseconds
    await pause(value)
    let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startTime)
    return zip(pids, start).compactMap { pid, first in
        guard let first, let last = sample(pid) else { return nil }
        let cpu = Double(last.cpuNanoseconds &- first.cpuNanoseconds) / elapsed * 100
        return (pid, cpu, last.footprint)
    }
}

func megabytes(_ bytes: UInt64) -> String { String(format: "%.0f MB", Double(bytes) / 1_048_576) }

// MARK: - Khung hình

/// Chữ ký 32 × 18 điểm của khung, khung có đồng màu hoàn toàn không (trống, đen), alpha ở góc và ở giữa.
func signature(_ buffer: CVPixelBuffer) -> (hash: UInt64, blank: Bool, alphaCorner: Int, alphaCenter: Int) {
    CVPixelBufferLockBaseAddress(buffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return (0, true, -1, -1) }
    let width = CVPixelBufferGetWidth(buffer)
    let height = CVPixelBufferGetHeight(buffer)
    let stride = CVPixelBufferGetBytesPerRow(buffer)
    let pixels = base.assumingMemoryBound(to: UInt8.self)
    var hash: UInt64 = 1_469_598_103_934_665_603
    var first: UInt32?
    var same = true
    for gy in 0..<18 {
        for gx in 0..<32 {
            let x = (gx * 2 + 1) * width / 64
            let y = (gy * 2 + 1) * height / 36
            let offset = y * stride + x * 4
            let value =
                UInt32(pixels[offset]) | UInt32(pixels[offset + 1]) << 8 | UInt32(pixels[offset + 2]) << 16
                | UInt32(pixels[offset + 3]) << 24
            hash = (hash ^ UInt64(value)) &* 1_099_511_628_211
            if let first { if first != value { same = false } } else { first = value }
        }
    }
    let corner = Int(pixels[(height / 20) * stride + (width / 20) * 4 + 3])
    let center = Int(pixels[(height / 2) * stride + (width / 2) * 4 + 3])
    return (hash, same, corner, center)
}

func peak(_ list: UnsafeMutableAudioBufferListPointer) -> Float {
    var value: Float = 0
    for buffer in list {
        guard let data = buffer.mData else { continue }
        let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        let samples = data.assumingMemoryBound(to: Float.self)
        for index in 0..<count { value = max(value, abs(samples[index])) }
    }
    return value
}

final class CaptureStats: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var complete = 0
    private(set) var blank = 0
    private(set) var distinct = 0
    private(set) var alphaCorner = -1
    private(set) var alphaCenter = -1
    private(set) var audioBuffers = 0
    private(set) var loudBuffers = 0
    private(set) var stopError: String?
    private var lastHash: UInt64 = 0

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        complete = 0
        blank = 0
        distinct = 0
        audioBuffers = 0
        loudBuffers = 0
    }

    func read() -> (complete: Int, blank: Int, distinct: Int, alphaCorner: Int, alphaCenter: Int, audio: Int, loud: Int)
    {
        lock.lock()
        defer { lock.unlock() }
        return (complete, blank, distinct, alphaCorner, alphaCenter, audioBuffers, loudBuffers)
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        if type == .audio {
            var level: Float = 0
            try? sampleBuffer.withAudioBufferList { list, _ in level = peak(list) }
            lock.lock()
            audioBuffers += 1
            if level > 0.05 { loudBuffers += 1 }
            lock.unlock()
            return
        }
        guard type == .screen,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
            let buffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }
        let result = signature(buffer)
        lock.lock()
        complete += 1
        if result.blank { blank += 1 }
        if result.hash != lastHash {
            distinct += 1
            lastHash = result.hash
        }
        alphaCorner = result.alphaCorner
        alphaCenter = result.alphaCenter
        lock.unlock()
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) {
        lock.lock()
        stopError = "\(error)"
        lock.unlock()
    }
}

let captureQueue = DispatchQueue(label: "web-probe.capture")

@MainActor
func startCapture(_ window: NSWindow, stats: CaptureStats, audio: Bool, wholeApp: Bool = false) async -> SCStream? {
    let content = await withTimeout(15) {
        try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
    }
    guard let content = content ?? nil else {
        log("  ! Không lấy được danh sách cửa sổ: cần quyền Ghi màn hình cho ứng dụng chạy lệnh này")
        return nil
    }
    guard let target = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
        log("  ! ScreenCaptureKit không thấy cửa sổ thử")
        return nil
    }
    let filter: SCContentFilter
    if wholeApp, let display = content.displays.first,
        let app = content.applications.first(where: { $0.processID == getpid() })
    {
        filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
    } else {
        filter = SCContentFilter(desktopIndependentWindow: target)
    }
    let configuration = SCStreamConfiguration()
    configuration.width = 1920
    configuration.height = 1080
    configuration.minimumFrameInterval = CMTime(value: 1, timescale: 60)
    configuration.pixelFormat = kCVPixelFormatType_32BGRA
    configuration.showsCursor = false
    configuration.queueDepth = 5
    configuration.ignoreShadowsSingleWindow = true
    if audio {
        configuration.capturesAudio = true
        configuration.sampleRate = 48_000
        configuration.channelCount = 2
        configuration.excludesCurrentProcessAudio = false
    }
    let stream = SCStream(filter: filter, configuration: configuration, delegate: stats)
    do {
        try stream.addStreamOutput(stats, type: .screen, sampleHandlerQueue: captureQueue)
        if audio { try stream.addStreamOutput(stats, type: .audio, sampleHandlerQueue: captureQueue) }
        let started = await withTimeout(10) { () -> String? in
            do {
                try await stream.startCapture()
                return nil
            } catch { return "\(error)" }
        }
        switch started {
        case .none:
            log("  ! Bắt đầu chụp quá 10 giây")
            return nil
        case .some(.some(let error)):
            log("  ! Không chụp được: \(error)")
            return nil
        case .some(.none): break
        }
    } catch {
        log("  ! Không chụp được: \(error)")
        return nil
    }
    return stream
}

// MARK: - Cửa sổ trang

/// Cửa sổ không bị macOS kéo về màn hình khi đặt ngoài vùng các màn (lượt 4: lượt 3 đặt -20000 thì macOS kéo về
/// {-1880, -906}, vẫn chạm màn chính một góc).
final class ParkWindow: NSWindow {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Điểm đỗ nằm hẳn ngoài mọi màn: bên trái hợp các màn, cách 400 điểm, ngang đáy màn thấp nhất.
@MainActor
func fullyOffscreenOrigin(width: CGFloat) -> NSPoint {
    let union = NSScreen.screens.map(\.frame).reduce(NSRect.null) { $0.union($1) }
    return NSPoint(x: union.minX - width - 400, y: union.minY)
}

@MainActor
final class Probe: NSObject, WKNavigationDelegate, WKUIDelegate {
    let window: NSWindow
    let webView: WKWebView
    private var loaded: CheckedContinuation<Void, Never>?

    init(
        size: NSSize, transparent: Bool = false, origin: NSPoint = NSPoint(x: 80, y: 120), unconstrained: Bool = false
    ) {
        let configuration = WKWebViewConfiguration()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        let rect = NSRect(origin: origin, size: size)
        let style: NSWindow.StyleMask = [.titled, .miniaturizable, .resizable]
        window =
            unconstrained
            ? ParkWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
            : NSWindow(contentRect: rect, styleMask: style, backing: .buffered, defer: false)
        super.init()
        window.title = "web-probe"
        window.isReleasedWhenClosed = false
        if transparent {
            webView.setValue(false, forKey: "drawsBackground")
            window.isOpaque = false
            window.backgroundColor = .clear
        }
        window.contentView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
        window.makeKeyAndOrderFront(nil)
    }

    func load(_ mode: String) async {
        let base = videoPath.map { URL(fileURLWithPath: $0).deletingLastPathComponent() }
        _ = await withTimeout(15) { [self] in
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                loaded = continuation
                if let base, mode == "file" {
                    // Trang tạm cạnh tệp video để `<video src>` đọc được tệp đó.
                    let page = base.appendingPathComponent(".web-probe-\(getpid()).html")
                    try? pageHTML(mode).write(to: page, atomically: true, encoding: .utf8)
                    webView.loadFileURL(page, allowingReadAccessTo: base)
                } else {
                    webView.loadHTMLString(pageHTML(mode), baseURL: nil)
                }
            }
        }
        loaded = nil
        await pause(1)
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        MainActor.assumeIsolated {
            loaded?.resume()
            loaded = nil
        }
    }

    nonisolated func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        print("  ! Tiến trình nội dung WebKit đã dừng")
    }

    /// Số khung trang tự vẽ (biến `f` trong trang), để phân biệt "trang ngừng vẽ" với "chụp ra trống".
    func pageFrames() async -> Int {
        let value = await withTimeout(2) { [self] in try? await webView.evaluateJavaScript("window.f") }
        return ((value ?? nil) as? NSNumber)?.intValue ?? -1
    }

    var webProcessID: pid_t? {
        let selector = NSSelectorFromString("_webProcessIdentifier")
        guard webView.responds(to: selector) else { return nil }
        return (webView.value(forKey: "_webProcessIdentifier") as? NSNumber).map { pid_t($0.int32Value) }
    }

    /// Lệnh nội bộ của WebKit. Trả `false` nếu bản macOS này không còn lệnh đó.
    @discardableResult
    func setOcclusionDetection(_ enabled: Bool) -> Bool {
        let selector = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
        guard webView.responds(to: selector), let method = class_getInstanceMethod(type(of: webView), selector) else {
            return false
        }
        typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
        let setter = unsafeBitCast(method_getImplementation(method), to: Setter.self)
        setter(webView, selector, enabled)
        return true
    }

    func close() {
        webView.stopLoading()
        window.orderOut(nil)
        window.close()
    }
}

// MARK: - Câu 1: cách A

enum Scene: String, CaseIterable {
    case visible = "hiện rõ"
    case covered = "bị che kín"
    case miniaturized = "thu nhỏ"
    case offscreen = "đẩy ra ngoài màn"
    case hidden = "ẩn (orderOut)"
}

@MainActor
func apply(_ scene: Scene, to probe: Probe, cover: NSWindow) async {
    let home = NSPoint(x: 80, y: 120)
    switch scene {
    case .visible:
        cover.orderOut(nil)
        if probe.window.isMiniaturized { probe.window.deminiaturize(nil) }
        probe.window.setFrameOrigin(home)
        probe.window.makeKeyAndOrderFront(nil)
    case .covered:
        cover.setFrame(probe.window.frame.insetBy(dx: -40, dy: -40), display: true)
        cover.order(.above, relativeTo: probe.window.windowNumber)
    case .miniaturized:
        probe.window.miniaturize(nil)
    case .offscreen:
        probe.window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
    case .hidden:
        probe.window.orderOut(nil)
    }
    await pause(1.5)
}

@MainActor
func questionA() async {
    log("\n## Câu 1. Cách A: chụp cửa sổ của app bằng ScreenCaptureKit (\(Int(seconds)) giây mỗi ô)")
    let cover = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered,
        defer: false)
    cover.backgroundColor = NSColor(calibratedWhite: 0.2, alpha: 1)
    cover.isReleasedWhenClosed = false
    var modes = ["static", "canvas", "video"]
    if videoPath != nil { modes.append("file") }
    for mode in modes {
        let probe = Probe(size: NSSize(width: 1280, height: 720))
        await probe.load(mode)
        let stats = CaptureStats()
        guard let stream = await startCapture(probe.window, stats: stats, audio: false) else {
            probe.close()
            return
        }
        for detection in [true, false] {
            let switched = probe.setOcclusionDetection(detection)
            if !detection && !switched { log("  ! Bản macOS này không còn `_setWindowOcclusionDetectionEnabled:`") }
            for scene in Scene.allCases {
                await apply(scene, to: probe, cover: cover)
                stats.reset()
                let pageStart = await probe.pageFrames()
                await pause(seconds)
                let pageEnd = await probe.pageFrames()
                let result = stats.read()
                let pageRate =
                    pageStart >= 0 && pageEnd >= 0 ? String(format: "%.0f", Double(pageEnd - pageStart) / seconds) : "—"
                log(
                    "  \(pad(mode, 7)) phát hiện che \(detection ? "bật" : "tắt") · \(pad(scene.rawValue, 17)) · "
                        + String(
                            format: "chụp %.0f khung/giây, khác nhau %.0f/giây, trống %d",
                            Double(result.complete) / seconds,
                            Double(result.distinct) / seconds, result.blank) + " · trang tự vẽ \(pageRate)/giây")
                await apply(.visible, to: probe, cover: cover)
            }
        }
        if let error = stats.stopError { log("  ! Luồng chụp dừng: \(error)") }
        try? await stream.stopCapture()
        probe.close()
    }
    cover.close()
}

// MARK: - Câu 2: cách B

func thumbHash(_ image: NSImage) -> (UInt64, Int) {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return (0, -1) }
    let width = 32
    let height = 18
    var data = [UInt8](repeating: 0, count: width * height * 4)
    guard
        let context = CGContext(
            data: &data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return (0, -1) }
    context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    var hash: UInt64 = 1_469_598_103_934_665_603
    for byte in data { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
    return (hash, Int(data[(1 * width + 1) * 4 + 3]))
}

@MainActor
func questionB() async {
    log("\n## Câu 2. Cách B: takeSnapshot liên tục (\(Int(seconds)) giây mỗi ô)")
    let cover = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered,
        defer: false)
    cover.isReleasedWhenClosed = false
    for size in [NSSize(width: 1280, height: 720), NSSize(width: 1920, height: 1080)] {
        let probe = Probe(size: size, origin: NSPoint(x: 0, y: 0))
        await probe.load("canvas")
        // Lượt 3 (24/12): đo thêm khi đã tắt phát hiện che, đường lùi khi cửa sổ trang bị che lúc thao tác.
        let cells: [(Bool, Scene)] = [
            (true, .visible), (true, .covered), (true, .miniaturized), (false, .covered),
            (false, .miniaturized),
        ]
        for (detection, scene) in cells {
            probe.setOcclusionDetection(detection)
            await apply(scene, to: probe, cover: cover)
            let pids = [getpid()] + (probe.webProcessID.map { [$0] } ?? [])
            let starts = pids.map { sample($0) }
            let startTime = DispatchTime.now().uptimeNanoseconds
            let deadline = startTime + UInt64(seconds * 1_000_000_000)
            let pageStart = await probe.pageFrames()
            var count = 0
            var distinct = 0
            var failed = 0
            var last: UInt64 = 0
            let configuration = WKSnapshotConfiguration()
            configuration.rect = probe.webView.bounds
            configuration.snapshotWidth = NSNumber(value: Double(size.width))
            while DispatchTime.now().uptimeNanoseconds < deadline {
                let image = await withTimeout(2) { [probe] in
                    try? await probe.webView.takeSnapshot(configuration: configuration)
                }
                guard let image = image ?? nil else {
                    failed += 1
                    continue
                }
                count += 1
                let (hash, _) = thumbHash(image)
                if hash != last {
                    distinct += 1
                    last = hash
                }
            }
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - startTime)
            let pageRate = Double(await probe.pageFrames() - pageStart) / (elapsed / 1e9)
            let cpu = zip(pids, starts).map { pid, first -> String in
                guard let first, let now = sample(pid) else { return "\(processName(pid)) —" }
                return String(
                    format: "%@ %.0f%%", processName(pid),
                    Double(now.cpuNanoseconds &- first.cpuNanoseconds) / elapsed * 100)
            }.joined(separator: ", ")
            log(
                "  \(Int(size.width)) × \(Int(size.height)) · che \(detection ? "bật" : "tắt") · \(pad(scene.rawValue, 12)) · "
                    + String(
                        format: "%.1f ảnh/giây, khác nhau %.1f/giây, lỗi %d", Double(count) / (elapsed / 1e9),
                        Double(distinct) / (elapsed / 1e9), failed)
                    + String(format: " · trang tự vẽ %.0f/giây", pageRate) + " · CPU \(cpu)")
            await apply(.visible, to: probe, cover: cover)
        }
        probe.close()
    }
    cover.close()
}

// MARK: - Câu 3: alpha

@MainActor
func questionAlpha() async {
    log("\n## Câu 3. Nền trong suốt (drawsBackground tắt, ô đỏ ở giữa)")
    let probe = Probe(size: NSSize(width: 1280, height: 720), transparent: true)
    await probe.load("transparent")
    let stats = CaptureStats()
    if let stream = await startCapture(probe.window, stats: stats, audio: false) {
        // Trang tĩnh: ép một khung mới bằng cách đổi nội dung.
        _ = await withTimeout(2) {
            try? await probe.webView.evaluateJavaScript("document.querySelector('.box').style.marginLeft='-90px'")
        }
        await pause(1.5)
        let result = stats.read()
        log(
            "  Cách A: alpha ở góc \(result.alphaCorner) (0 là trong suốt), ở giữa \(result.alphaCenter) (255 là đặc), \(result.complete) khung"
        )
        try? await stream.stopCapture()
    }
    let configuration = WKSnapshotConfiguration()
    let image = await withTimeout(3) { try? await probe.webView.takeSnapshot(configuration: configuration) }
    if let image = image ?? nil {
        let (_, corner) = thumbHash(image)
        log("  Cách B: alpha ở góc \(corner) (0 là trong suốt)")
    } else {
        log("  Cách B: không chụp được")
    }
    probe.close()
}

// MARK: - Câu 4: tiếng

func audioProperty<T>(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ initial: T,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
) -> T? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
    }
    return status == noErr ? value : nil
}

func audioObjects(
    _ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal
) -> [AudioObjectID] {
    var address = AudioObjectPropertyAddress(
        mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &ids) == noErr else { return [] }
    return ids
}

func audioString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(
        mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
    return value.takeRetainedValue() as String
}

let system = AudioObjectID(kAudioObjectSystemObject)

struct AudioProcess {
    let object: AudioObjectID
    let pid: pid_t
    let bundle: String
    let running: Bool
    let devices: [String]
}

func audioProcesses() -> [AudioProcess] {
    audioObjects(system, kAudioHardwarePropertyProcessObjectList).map { object in
        let devices = audioObjects(object, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput)
            .map { audioString($0, kAudioObjectPropertyName) ?? "#\($0)" }
        return AudioProcess(
            object: object, pid: audioProperty(object, kAudioProcessPropertyPID, pid_t(0)) ?? 0,
            bundle: audioString(object, kAudioProcessPropertyBundleID) ?? "?",
            running: (audioProperty(object, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0,
            devices: devices)
    }
}

final class TapMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var armedAt: UInt64 = 0
    private(set) var firstLoudAt: UInt64 = 0
    private(set) var maxPeak: Float = 0
    func arm() {
        lock.lock()
        armedAt = DispatchTime.now().uptimeNanoseconds
        firstLoudAt = 0
        maxPeak = 0
        lock.unlock()
    }
    func feed(_ level: Float) {
        lock.lock()
        defer { lock.unlock() }
        maxPeak = max(maxPeak, level)
        if level > 0.05, firstLoudAt == 0, armedAt != 0 { firstLoudAt = DispatchTime.now().uptimeNanoseconds }
    }
    var latencyMilliseconds: Double? {
        lock.lock()
        defer { lock.unlock() }
        return firstLoudAt == 0 ? nil : Double(firstLoudAt - armedAt) / 1e6
    }
}

@MainActor
func callTone(_ probe: Probe, _ name: String) async -> String {
    let value = await withTimeout(3) {
        try? await probe.webView.callAsyncJavaScript("return await window.\(name)()", contentWorld: .page)
    }
    return ((value ?? nil) as? String) ?? "không trả lời"
}

@MainActor
func questionAudio() async {
    log("\n## Câu 4. Tiếng của trang")
    let defaultOutput = audioProperty(system, kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) ?? 0
    log("  Thiết bị ra mặc định của macOS: \(audioString(defaultOutput, kAudioObjectPropertyName) ?? "?")")
    let before = Set(audioProcesses().filter(\.running).map(\.pid))
    let probe = Probe(size: NSSize(width: 1280, height: 720))
    await probe.load("audio")
    log("  Bật tiếng: \(await callTone(probe, "startTone"))")
    await pause(1.5)
    let all = audioProcesses()
    let ours = all.filter { $0.running && !before.contains($0.pid) }
    log("  Tiến trình WebKit của trang: \(probe.webProcessID.map(String.init) ?? "không đọc được")")
    if ours.isEmpty { log("  ! Không thấy tiến trình nào mới phát tiếng (Core Audio)") }
    for process in ours {
        log(
            "  Đang phát: pid \(process.pid) \(processName(process.pid)) [\(process.bundle)] → \(process.devices.joined(separator: ", "))"
        )
    }

    // 4a. Tắt tiếng bằng lệnh công khai.
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        probe.webView.pauseAllMediaPlayback { continuation.resume() }
    }
    await pause(1)
    let afterPause = audioProcesses().filter { $0.running && ours.map(\.pid).contains($0.pid) }
    log("  pauseAllMediaPlayback: \(afterPause.isEmpty ? "đã im (tiến trình ngừng phát)" : "vẫn phát")")
    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        probe.webView.setAllMediaPlaybackSuspended(false) { continuation.resume() }
    }
    log("  Bật lại: \(await callTone(probe, "startTone"))")
    await pause(1)
    log(
        "  Lệnh nội bộ _setPageMuted: \(probe.webView.responds(to: NSSelectorFromString("_setPageMuted:")) ? "có" : "không có")"
    )

    // 4b. Process tap: thu tiếng riêng của tiến trình đang phát, tắt đường ra gốc.
    if let target = ours.first {
        let meter = TapMeter()
        let description = CATapDescription(stereoMixdownOfProcesses: [target.object])
        description.uuid = UUID()
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        let tapStatus = AudioHardwareCreateProcessTap(description, &tap)
        if tapStatus != noErr {
            log("  Process tap: lỗi \(tapStatus) (thiếu quyền Thu âm thanh hệ thống?)")
        } else {
            let outputUID = audioString(defaultOutput, kAudioDevicePropertyDeviceUID) ?? ""
            let aggregate: [String: Any] = [
                kAudioAggregateDeviceNameKey: "web-probe tap",
                kAudioAggregateDeviceUIDKey: "app.trinhchieu.web-probe.\(UUID().uuidString)",
                kAudioAggregateDeviceMainSubDeviceKey: outputUID,
                kAudioAggregateDeviceIsPrivateKey: true,
                kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
                kAudioAggregateDeviceTapListKey: [
                    [kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: description.uuid.uuidString]
                ],
            ]
            var device = AudioObjectID(kAudioObjectUnknown)
            let aggregateStatus = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
            var procID: AudioDeviceIOProcID?
            if aggregateStatus == noErr {
                AudioDeviceCreateIOProcIDWithBlock(&procID, device, captureQueue) { _, input, _, _, _ in
                    meter.feed(peak(UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))))
                }
                AudioDeviceStart(device, procID)
                await pause(1)
                log(String(format: "  Process tap: thu được, đỉnh %.2f (trang phát 0,37)", meter.maxPeak))
                _ = await callTone(probe, "stopTone")
                await pause(1)
                meter.arm()
                _ = await callTone(probe, "startTone")
                await pause(2)
                log(
                    "  Process tap: trễ từ lệnh phát tới mẫu có tiếng \(meter.latencyMilliseconds.map { String(format: "%.0f ms", $0) } ?? "không có tiếng")"
                )
                let stillRunning = audioProcesses().first { $0.pid == target.pid }?.running ?? false
                log(
                    "  Đường ra gốc khi đang thu (mutedWhenTapped): tiến trình \(stillRunning ? "vẫn báo đang phát, macOS tắt tiếng phần ra loa" : "không còn phát") · cần nghe tay để xác nhận loa im"
                )
                AudioDeviceStop(device, procID)
                if let procID { AudioDeviceDestroyIOProcID(device, procID) }
                AudioHardwareDestroyAggregateDevice(device)
            } else {
                log("  Process tap: tạo thiết bị gộp lỗi \(aggregateStatus)")
            }
            AudioHardwareDestroyProcessTap(tap)
        }
    }

    // 4c. ScreenCaptureKit thu tiếng theo cửa sổ và theo cả app.
    for wholeApp in [false, true] {
        let stats = CaptureStats()
        if let stream = await startCapture(probe.window, stats: stats, audio: true, wholeApp: wholeApp) {
            await pause(1)
            stats.reset()
            await pause(2)
            let result = stats.read()
            log(
                "  ScreenCaptureKit (\(wholeApp ? "lọc theo app" : "lọc theo cửa sổ")): \(result.audio) gói tiếng, \(result.loud) gói có tiếng"
            )
            try? await stream.stopCapture()
        }
    }
    _ = await callTone(probe, "stopTone")
    probe.close()
    log("  Thử tay còn lại: WING là thiết bị mặc định thì tiếng trang có về kênh 25 RETURN và lên Zoom không")
}

// MARK: - Câu 5: bộ nhớ

@MainActor
func questionMemory() async {
    log("\n## Câu 5. Bộ nhớ, CPU (trang canvas động, \(Int(seconds)) giây)")
    let baseline = Set(webKitProcesses())
    let first = Probe(size: NSSize(width: 1280, height: 720))
    await first.load("canvas")
    await pause(2)
    func report(_ label: String) async {
        let mine = webKitProcesses().filter { !baseline.contains($0) }
        let start = await first.pageFrames()
        let rows = await measure([getpid()] + mine, over: seconds)
        let rate = Double(await first.pageFrames() - start) / seconds
        log("  \(label) (trang đầu tự vẽ \(String(format: "%.0f", rate))/giây):")
        for (pid, cpu, footprint) in rows {
            log(
                "    \(pad(processName(pid), 34)) CPU \(String(format: "%.0f%%", cpu)) một lõi · bộ nhớ \(megabytes(footprint))"
            )
        }
    }
    await report("Một trang")
    let second = Probe(size: NSSize(width: 1280, height: 720), origin: NSPoint(x: 200, y: 200))
    await second.load("canvas")
    await pause(2)
    await report("Hai trang")
    let staticProbe = Probe(size: NSSize(width: 1920, height: 1080), origin: NSPoint(x: 0, y: 0))
    first.close()
    second.close()
    await staticProbe.load("static")
    await pause(2)
    await report("Một trang tĩnh 1920 × 1080")
    staticProbe.close()
    log("  Ghi chú: tiến trình WebKit mới mở sau khi bản thử chạy được tính là của bản thử")
}

// MARK: - Theo dõi tay

@MainActor
func watch() async {
    log("\n## Theo dõi \(Int(watchSeconds)) giây: phát hiện che tắt. Chuyển Space, khoá màn, che cửa sổ để thử")
    let probe = Probe(size: NSSize(width: 1280, height: 720))
    await probe.load("canvas")
    probe.setOcclusionDetection(false)
    let stats = CaptureStats()
    guard let stream = await startCapture(probe.window, stats: stats, audio: false) else { return }
    let end = Date().addingTimeInterval(watchSeconds)
    while Date() < end {
        stats.reset()
        let start = await probe.pageFrames()
        await pause(1)
        let result = stats.read()
        log(
            "  \(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)) chụp \(result.complete)/giây, trống \(result.blank), trang tự vẽ \(await probe.pageFrames() - start)/giây"
        )
    }
    try? await stream.stopCapture()
    probe.close()
}

// MARK: - Đỗ ngoài màn (hướng Phuoc chọn 24/12)

/// Trang đỗ ở cửa sổ ngoài vùng màn hình, phát hiện che tắt, chụp bằng ScreenCaptureKit trong `parkSeconds` giây.
/// Ghi mỗi 10 giây: khung chụp, khung khác nhau, trang tự vẽ, CPU và bộ nhớ. Sau đó đo thời gian khung chạy lại khi
/// kéo cửa sổ vào màn (thao tác) rồi đỗ lại.
@MainActor
func questionPark() async {
    log("\n## Câu 6. Đỗ ngoài màn \(Int(parkSeconds)) giây: phát hiện che tắt, trang video")
    let probe = Probe(size: NSSize(width: 1920, height: 1080))
    await probe.load(videoPath != nil ? "file" : "video")
    probe.setOcclusionDetection(false)
    let stats = CaptureStats()
    guard let stream = await startCapture(probe.window, stats: stats, audio: false) else {
        probe.close()
        return
    }
    let parked = NSPoint(x: -20_000, y: -20_000)
    probe.window.setFrameOrigin(parked)
    await pause(1.5)
    log("  Khung cửa sổ sau khi đỗ: \(NSStringFromRect(probe.window.frame)) (macOS có kéo về màn không)")
    var worst = Double.infinity
    let end = Date().addingTimeInterval(parkSeconds)
    while Date() < end {
        let pids = [getpid()] + (probe.webProcessID.map { [$0] } ?? [])
        let starts = pids.map { sample($0) }
        stats.reset()
        let pageStart = await probe.pageFrames()
        await pause(10)
        let result = stats.read()
        let page = await probe.pageFrames() - pageStart
        let load = zip(pids, starts).map { pid, first -> String in
            guard let first, let now = sample(pid) else { return "\(processName(pid)) —" }
            return String(
                format: "%@ %.0f%% %@", processName(pid), Double(now.cpuNanoseconds &- first.cpuNanoseconds) / 1e8,
                megabytes(now.footprint))
        }.joined(separator: ", ")
        let rate = Double(result.complete) / 10
        worst = min(worst, rate)
        log(
            "  \(DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)) "
                + String(
                    format: "chụp %.0f/giây, khác nhau %.0f/giây, trống %d, trang %.0f/giây", rate,
                    Double(result.distinct) / 10, result.blank, Double(page) / 10) + " · \(load)")
    }
    log(String(format: "  Thấp nhất trong lúc đỗ: %.0f khung/giây (ngưỡng 25)", worst))
    // Kéo vào màn để thao tác, rồi đỗ lại: khung có chạy liền không.
    for (label, origin) in [("kéo vào màn", NSPoint(x: 80, y: 120)), ("đỗ lại", parked)] {
        probe.window.setFrameOrigin(origin)
        if origin == parked { probe.window.orderFront(nil) } else { probe.window.makeKeyAndOrderFront(nil) }
        stats.reset()
        await pause(2)
        log(String(format: "  %@: 2 giây đầu chụp %.0f khung/giây", label, Double(stats.read().complete) / 2))
    }
    if let error = stats.stopError { log("  ! Luồng chụp dừng: \(error)") }
    try? await stream.stopCapture()
    probe.close()
}

// MARK: - Chạy

// Không để bản thử treo mãi (hộp hỏi quyền, WebKit không trả lời): 20 phút là thoát.
// MARK: - Lượt 4: khung khác nhau khi đỗ, đỗ hẳn ngoài mọi màn

/// Câu 7 (lượt 4). Lượt 3 đỗ trang video được 57–61 khung chụp nhưng chỉ 22–24 khung khác nhau, và cửa sổ bị macOS
/// kéo về chạm góc màn chính. Đo 15 giây mỗi ô: hai trang (video từ canvas, canvas vẽ thẳng) × ba chỗ (hiện rõ, đỗ
/// kiểu lượt 3, đỗ hẳn ngoài mọi màn bằng cửa sổ không bị kéo về). Ghi cả khung cửa sổ thật và danh sách màn.
@MainActor
func questionPark2() async {
    log("\n## Câu 7. Khung khác nhau khi đỗ; đỗ hẳn ngoài mọi màn")
    for screen in NSScreen.screens {
        log("  Màn \(screen.localizedName): \(NSStringFromRect(screen.frame))")
    }
    let size = NSSize(width: 1920, height: 1080)
    for mode in ["video", "canvas"] {
        let probe = Probe(size: size, unconstrained: true)
        await probe.load(mode)
        probe.setOcclusionDetection(false)
        let stats = CaptureStats()
        guard let stream = await startCapture(probe.window, stats: stats, audio: false) else {
            probe.close()
            continue
        }
        let places: [(String, NSPoint)] = [
            ("hiện rõ", NSPoint(x: 80, y: 120)),
            ("đỗ kiểu lượt 3 (-1880, -906)", NSPoint(x: -1880, y: -906)),
            ("đỗ hẳn ngoài mọi màn", fullyOffscreenOrigin(width: size.width)),
        ]
        for (label, origin) in places {
            probe.window.setFrameOrigin(origin)
            probe.window.orderFront(nil)
            await pause(2)
            stats.reset()
            let pageStart = await probe.pageFrames()
            await pause(15)
            let result = stats.read()
            let page = await probe.pageFrames() - pageStart
            log(
                "  \(mode), \(label) \(NSStringFromRect(probe.window.frame)): "
                    + String(
                        format: "chụp %.1f/giây, khác nhau %.1f/giây, trống %d, trang %.1f/giây",
                        Double(result.complete) / 15, Double(result.distinct) / 15, result.blank, Double(page) / 15))
        }
        if let error = stats.stopError { log("  ! Luồng chụp dừng: \(error)") }
        try? await stream.stopCapture()
        probe.close()
    }
}

// MARK: - Lượt 5: góc chạm màn nhỏ nhất

/// Câu 8 (lượt 5). Lượt 4: đỗ hẳn ngoài mọi màn chỉ còn ~2 khung/giây, chạm màn một góc thì đủ 60. Tìm phần chạm nhỏ
/// nhất còn đủ hình, ở góc dưới trái màn chính (góc ít thấy nhất; Dock của Phuoc ở cạnh trái): 1, 2, 4, 8, 40 điểm
/// mỗi chiều, mỗi mức 10 giây, trang video. Thêm một ô: chạm 2 điểm nhưng cửa sổ trong suốt hoàn toàn (`alphaValue` 0).
@MainActor
func questionPark3() async {
    log("\n## Câu 8. Góc chạm màn nhỏ nhất còn đủ hình (góc dưới trái màn chính)")
    guard let screen = NSScreen.main else { return }
    let size = NSSize(width: 1920, height: 1080)
    let probe = Probe(size: size, unconstrained: true)
    await probe.load("video")
    probe.setOcclusionDetection(false)
    let stats = CaptureStats()
    guard let stream = await startCapture(probe.window, stats: stats, audio: false) else {
        probe.close()
        return
    }
    let frameHeight = probe.window.frame.height
    let cases: [(CGFloat, CGFloat)] = [(40, 1), (8, 1), (4, 1), (2, 1), (1, 1), (2, 0)]
    for (overlap, alpha) in cases {
        probe.window.alphaValue = alpha
        probe.window.setFrameOrigin(
            NSPoint(x: screen.frame.minX - size.width + overlap, y: screen.frame.minY - frameHeight + overlap))
        probe.window.orderFront(nil)
        await pause(2)
        stats.reset()
        let pageStart = await probe.pageFrames()
        await pause(10)
        let result = stats.read()
        let page = await probe.pageFrames() - pageStart
        log(
            "  chạm \(Int(overlap)) điểm, alpha \(Int(alpha)) \(NSStringFromRect(probe.window.frame)): "
                + String(
                    format: "chụp %.1f/giây, khác nhau %.1f/giây, trống %d, trang %.1f/giây",
                    Double(result.complete) / 10, Double(result.distinct) / 10, result.blank, Double(page) / 10))
    }
    probe.window.alphaValue = 1
    if let error = stats.stopError { log("  ! Luồng chụp dừng: \(error)") }
    try? await stream.stopCapture()
    probe.close()
}

DispatchQueue.main.asyncAfter(deadline: .now() + 1200 + (only.contains("park") ? parkSeconds : 0)) {
    print("! Quá hạn giờ, thoát")
    exit(2)
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
Task { @MainActor in
    app.activate(ignoringOtherApps: true)
    log("# web-probe TH.1 PR 0 · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
    let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    log(
        "Màn hình chính \(CGDisplayIsAsleep(CGMainDisplayID()) != 0 ? "ĐANG NGỦ" : "đang thức") · phiên \(locked ? "ĐANG KHOÁ" : "không khoá")"
    )
    let check = Probe(size: NSSize(width: 640, height: 360))
    await check.load("canvas")
    let before = await check.pageFrames()
    await pause(2)
    let rate = Double(await check.pageFrames() - before) / 2
    check.close()
    log(String(format: "Kiểm trước: trang canvas tự vẽ %.0f khung/giây", rate))
    if rate < 20 {
        log(
            "! Trang thử không chuyển động (màn hình tắt, khoá, hay app không được vẽ): số đo câu 1, 2, 5 không dùng được. Đánh thức màn hình (caffeinate -u) rồi chạy lại."
        )
    }
    if watchSeconds > 0 {
        await watch()
    } else {
        if only.contains("a") { await questionA() }
        if only.contains("b") { await questionB() }
        if only.contains("alpha") { await questionAlpha() }
        if only.contains("audio") { await questionAudio() }
        if only.contains("mem") { await questionMemory() }
        if only.contains("park") { await questionPark() }
        if only.contains("park2") { await questionPark2() }
        if only.contains("park3") { await questionPark3() }
    }
    log("\nXong.")
    exit(0)
}
app.run()
