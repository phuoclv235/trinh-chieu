// TH.2 PR 0: bản thử trình phát nhúng YouTube trong WKWebView (plans/giai-doan-8/TH.2-youtube-chi-video.md mục 3).
// Đo với từng cách đặt gốc trang: có lỗi 153 không, lên được trạng thái phát không, lệnh tắt phụ đề, ảnh khi dừng
// và gần cuối (lớp phủ, thẻ cuối). Không vào sản phẩm.
//
// Chạy: Tools/youtube-probe/build.sh && Tools/youtube-probe/youtube-probe [--video MÃ] [--out THƯ_MỤC] [--only none,github,local]
import AppKit
import WebKit

let args = CommandLine.arguments
func arg(_ name: String) -> String? {
    guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
    return args[i + 1]
}
// Video mẫu trong tài liệu IFrame API của Google, công khai.
let videoID = arg("--video") ?? "M7lc1UVf-VE"
let outDir = URL(fileURLWithPath: arg("--out") ?? "/tmp/youtube-probe", isDirectory: true)
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

struct Mode {
    let name: String
    let base: URL?
}
let allModes = [
    Mode(name: "none", base: nil),
    Mode(name: "github", base: URL(string: "https://phuoclv235.github.io/trinh-chieu/player/")),
    Mode(name: "local", base: URL(string: "http://127.0.0.1:8765/")),
]
let only = arg("--only")?.split(separator: ",").map(String.init)
let modes = allModes.filter { only?.contains($0.name) ?? true }

func page(_ id: String) -> String {
    """
    <!DOCTYPE html><html><head><meta charset="utf-8">
    <meta name="referrer" content="strict-origin-when-cross-origin">
    <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{position:fixed;inset:0;width:100%;height:100%}</style>
    </head><body><div id="p"></div>
    <script>
    function post(o){try{window.webkit.messageHandlers.probe.postMessage(o)}catch(e){}}
    window.onerror=function(m){post({k:'jserror',m:String(m)})};
    var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';
    tag.onerror=function(){post({k:'apiLoadFailed'})};document.head.appendChild(tag);
    var player;
    function onYouTubeIframeAPIReady(){
      player=new YT.Player('p',{videoId:'\(id)',width:'100%',height:'100%',
        playerVars:{controls:0,fs:0,disablekb:1,iv_load_policy:3,rel:0,playsinline:1,autoplay:1,enablejsapi:1,origin:location.origin},
        events:{
          onReady:function(){post({k:'ready',origin:location.origin,dur:player.getDuration()});player.playVideo()},
          onStateChange:function(e){post({k:'state',s:e.data,t:player.getCurrentTime(),dur:player.getDuration()})},
          onError:function(e){post({k:'error',code:e.data})},
          onApiChange:function(){var o=[];try{o=player.getOptions()}catch(x){};post({k:'api',opts:o})}
        }});
    }
    window.tc={
      cc:function(){var r={};try{r.before=player.getOption('captions','track')}catch(x){r.beforeErr=String(x)}
        try{player.unloadModule('captions')}catch(x){r.unloadErr=String(x)}
        try{player.setOption('captions','track',{})}catch(x){r.setErr=String(x)}
        try{r.after=player.getOption('captions','track')}catch(x){r.afterErr=String(x)}
        try{r.options=player.getOptions()}catch(x){};post({k:'cc',r:r})},
      pause:function(){player.pauseVideo()}, play:function(){player.playVideo()},
      seek:function(t){player.seekTo(t,true)}, dur:function(){return player.getDuration()},
      time:function(){return player.getCurrentTime()}
    };
    </script></body></html>
    """
}

@MainActor
final class Run: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    let mode: Mode
    let web: WKWebView
    let window: NSWindow
    var log: [[String: Any]] = []
    var started = Date()
    var ready = false
    var playing = false
    var errorCode: Int?
    let done: () -> Void

    init(mode: Mode, done: @escaping () -> Void) {
        self.mode = mode
        self.done = done
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        config.websiteDataStore = .nonPersistent()
        let controller = WKUserContentController()
        config.userContentController = controller
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 540), configuration: config)
        window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 960, height: 540), styleMask: [.titled],
            backing: .buffered, defer: false)
        super.init()
        controller.add(self, name: "probe")
        web.navigationDelegate = self
        window.title = "youtube-probe \(mode.name)"
        window.contentView = web
        window.orderFrontRegardless()
    }

    func start() {
        started = Date()
        web.loadHTMLString(page(videoID), baseURL: mode.base)
        Task { await self.script() }
    }

    func note(_ entry: [String: Any]) {
        var e = entry
        e["at"] = String(format: "%.1f", Date().timeIntervalSince(started))
        log.append(e)
        FileHandle.standardError.write("[\(mode.name)] \(e)\n".data(using: .utf8)!)
    }

    nonisolated func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        let isMain = message.frameInfo.isMainFrame
        let origin = "\(message.frameInfo.securityOrigin.protocol)://\(message.frameInfo.securityOrigin.host)"
        let body = message.body as? [String: Any] ?? ["raw": "\(message.body)"]
        MainActor.assumeIsolated {
            var e = body
            e["mainFrame"] = isMain
            e["frameOrigin"] = origin
            if body["k"] as? String == "ready" { ready = true }
            if body["k"] as? String == "state", body["s"] as? Int == 1 { playing = true }
            if body["k"] as? String == "error" { errorCode = body["code"] as? Int }
            note(e)
        }
    }

    func snap(_ name: String) async {
        let cfg = WKSnapshotConfiguration()
        if let image = try? await web.takeSnapshot(configuration: cfg),
            let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
            let png = rep.representation(using: .png, properties: [:])
        {
            let url = outDir.appendingPathComponent("\(mode.name)-\(name).png")
            try? png.write(to: url)
            note(["k": "snap", "file": url.path])
        }
    }

    func js(_ s: String) async -> Any? { try? await web.evaluateJavaScript(s) }

    func wait(_ seconds: Double, until: () -> Bool = { false }) async {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !until() { try? await Task.sleep(for: .milliseconds(200)) }
    }

    func script() async {
        await wait(20) { self.playing || self.errorCode != nil }
        if !playing {
            await snap("fail")
            note(["k": "result", "ok": false, "ready": ready, "error": errorCode ?? -1])
            finish()
            return
        }
        await wait(6)
        await snap("playing")
        _ = await js("tc.cc()")
        await wait(4)
        await snap("after-cc")
        _ = await js("tc.pause()")
        await wait(2.5)
        await snap("paused")
        let duration = (await js("tc.dur()") as? Double) ?? 0
        if duration > 40 {
            _ = await js("tc.seek(\(duration - 18))")
            _ = await js("tc.play()")
            await wait(6)
            await snap("end-18s-plus6")
            await wait(9)
            await snap("end-3s")
            await wait(6)
            await snap("ended")
        }
        note(["k": "result", "ok": true, "duration": duration])
        finish()
    }

    func finish() {
        let url = outDir.appendingPathComponent("\(mode.name).json")
        let clean = log.map { entry in entry.mapValues { value in "\(value)" } }
        if let data = try? JSONSerialization.data(withJSONObject: clean, options: [.prettyPrinted]) {
            try? data.write(to: url)
        }
        window.orderOut(nil)
        done()
    }
}

@MainActor
final class Driver {
    var index = 0
    var current: Run?
    func next() {
        guard index < modes.count else {
            print("Xong. Kết quả ở \(outDir.path)")
            NSApp.terminate(nil)
            return
        }
        let mode = modes[index]
        index += 1
        current = Run(mode: mode) { [weak self] in self?.next() }
        current?.start()
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let driver = MainActor.assumeIsolated { Driver() }
DispatchQueue.main.async { MainActor.assumeIsolated { driver.next() } }
app.run()
