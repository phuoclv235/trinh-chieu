import Foundation

/// Trang trình phát của Hệ thống cho nguồn Chỉ video (TH.2 mục 3): một trang HTML nhỏ nạp trình phát nhúng chính thức
/// của YouTube (IFrame Player API) đầy khung, không thanh điều khiển. Trang báo trạng thái về Hệ thống qua cầu
/// `tcPlayer` và nhận lệnh qua các hàm cố định của `window.tc` (``command(_:)``). Không chèn gì vào bên trong trình phát
/// (Chính sách nhà phát triển YouTube III.I.6).
public enum YouTubePlayerPage {
    /// Tên cầu tin nhắn từ trang về Hệ thống.
    public static let bridgeName = "tcPlayer"

    /// Gốc trang khi nạp bằng `loadHTMLString(_:baseURL:)`: tên miền GitHub Pages của dự án, để YouTube nhận Referer
    /// (thiếu thì lỗi 153). Chốt ở bản thử PR 0 (đặc tả mục 3, mục 12).
    public static let defaultBaseURL = "https://phuoclv235.github.io/trinh-chieu/player/"

    /// Khung chính của nguồn Chỉ video chỉ được ở `about:blank` hay trang trình phát (cùng lược đồ, máy chủ, nằm dưới
    /// đường dẫn của `base`); mọi nơi khác, kể cả trang khác cùng máy chủ, bị chặn.
    public static func allowsMainFrame(_ url: URL?, base: URL?) -> Bool {
        guard let url else { return false }
        if url.absoluteString == "about:blank" { return true }
        guard let base, let host = url.host?.lowercased(), host == base.host?.lowercased(),
            url.scheme?.lowercased() == "https", url.scheme?.lowercased() == base.scheme?.lowercased(),
            url.user == nil, url.password == nil, url.port == base.port
        else { return false }
        return url.path.hasPrefix(base.path)
    }

    /// Tham số trình phát (tài liệu `developers.google.com/youtube/player_parameters`): không thanh điều khiển, không
    /// nút toàn màn, không phím, không chú thích, gợi ý chỉ cùng kênh, không tự phát (Hệ thống ra lệnh phát).
    public static func playerVars(start: Int) -> [(String, String)] {
        var vars: [(String, String)] = [
            ("controls", "0"), ("fs", "0"), ("disablekb", "1"), ("iv_load_policy", "3"), ("rel", "0"),
            ("playsinline", "1"), ("autoplay", "0"), ("enablejsapi", "1"),
        ]
        if start > 0 { vars.append(("start", "\(min(start, YouTubeLink.maxStart))")) }
        return vars
    }

    /// Trang HTML đầy đủ. `videoID` phải qua ``YouTubeLink/isVideoID(_:)`` (kiểm lại ở đây: sai thì trang báo lỗi 2
    /// ngay, không ghép chuỗi lạ vào mã trang).
    public static func html(videoID: String, start: Int) -> String {
        let id = YouTubeLink.isVideoID(videoID) ? videoID : ""
        let vars = playerVars(start: start).map { "\($0.0):\($0.1)" }.joined(separator: ",")
        return """
            <!DOCTYPE html>
            <html><head><meta charset="utf-8">
            <meta name="referrer" content="strict-origin-when-cross-origin">
            <meta name="viewport" content="width=device-width, initial-scale=1">
            <style>html,body{margin:0;height:100%;background:#000;overflow:hidden}#p{position:fixed;inset:0;width:100%;height:100%;border:0}</style>
            </head><body><div id="p"></div>
            <script>
            (function(){
            var bridge=window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.\(bridgeName);
            function post(o){try{if(bridge)bridge.postMessage(o)}catch(e){}} // im-lang: cầu đã đóng khi trang tắt, không còn ai nhận
            var id='\(id)';if(!id){post({k:'error',code:2});return}
            var player=null,timer=null;
            function num(v){v=Number(v);return isFinite(v)?v:0}
            function tick(){if(!player)return;post({k:'time',t:num(player.getCurrentTime()),dur:num(player.getDuration())})}
            function captionsOff(){try{player.unloadModule('captions')}catch(e){}try{player.setOption('captions','track',{})}catch(e){}} // im-lang: lệnh không công bố, YouTube bỏ thì phụ đề vẫn tắt theo mặc định
            window.onYouTubeIframeAPIReady=function(){
              var vars={\(vars),origin:location.origin};
              player=new YT.Player('p',{videoId:id,width:'100%',height:'100%',playerVars:vars,events:{
                onReady:function(){captionsOff();post({k:'ready',dur:num(player.getDuration())})},
                onStateChange:function(e){
                  if(e.data===1){captionsOff();if(!timer)timer=setInterval(tick,250)}else if(timer){clearInterval(timer);timer=null}
                  post({k:'state',s:num(e.data),t:num(player.getCurrentTime()),dur:num(player.getDuration())})},
                onError:function(e){post({k:'error',code:num(e.data)})}
              }});
            };
            window.tc={
              play:function(){if(player)player.playVideo()},
              pause:function(){if(player)player.pauseVideo()},
              seek:function(t){if(player)player.seekTo(num(t),true)},
              mute:function(on){if(player){if(on)player.mute();else player.unMute()}},
              captionsOff:function(){if(player)captionsOff()}
            };
            var tag=document.createElement('script');tag.src='https://www.youtube.com/iframe_api';
            tag.onerror=function(){post({k:'apiFailed'})};document.head.appendChild(tag);
            })();
            </script></body></html>
            """
    }

    /// Lệnh Hệ thống gửi vào trang: chỉ hàm cố định, tham số là số đã kẹp.
    public static func command(_ command: YouTubePlayback.Command) -> String? {
        switch command {
        case .play: "window.tc&&tc.play()"
        case .pause: "window.tc&&tc.pause()"
        case .seek(let seconds):
            seconds.isFinite ? "window.tc&&tc.seek(\(String(format: "%.2f", max(seconds, 0))))" : nil
        case .mute(let on): on ? "window.tc&&tc.mute(true)" : "window.tc&&tc.mute(false)"
        case .hold, .release: nil
        }
    }
}

/// Một tin từ trang trình phát, đã kiểm lược đồ (TH.2 mục 7): chỉ loại đã biết, số hữu hạn trong khoảng hợp lý.
public enum YouTubePlayerMessage: Sendable, Equatable {
    case ready(duration: Double)
    case state(YouTubePlayerState, time: Double, duration: Double)
    case time(Double, duration: Double)
    case error(code: Int)
    /// Không tải được mã trình phát của YouTube (mất mạng, bị chặn).
    case apiFailed

    /// Thời gian lớn nhất nhận (48 giờ, đủ cho buổi phát trực tiếp dài); lớn hơn hay âm thì kẹp.
    static let maxSeconds = 48.0 * 3_600

    /// Đọc thân tin `WKScriptMessage.body`; lạ thì `nil` (bỏ, ghi nhật ký ở tầng Mac).
    public static func parse(_ body: Any) -> YouTubePlayerMessage? {
        guard let object = body as? [String: Any], let kind = object["k"] as? String else { return nil }
        func seconds(_ key: String) -> Double? {
            guard let value = (object[key] as? NSNumber)?.doubleValue, value.isFinite else { return nil }
            return min(max(value, 0), maxSeconds)
        }
        func integer(_ key: String) -> Int? {
            guard let value = (object[key] as? NSNumber)?.doubleValue, value.isFinite, abs(value) < 100_000 else {
                return nil
            }
            return Int(value)
        }
        switch kind {
        case "ready": return seconds("dur").map { .ready(duration: $0) }
        case "state":
            guard let raw = integer("s"), let state = YouTubePlayerState(rawValue: raw), let time = seconds("t"),
                let duration = seconds("dur")
            else { return nil }
            return .state(state, time: time, duration: duration)
        case "time":
            guard let time = seconds("t"), let duration = seconds("dur") else { return nil }
            return .time(time, duration: duration)
        case "error": return integer("code").map { .error(code: $0) }
        case "apiFailed": return .apiFailed
        default: return nil
        }
    }
}

/// Trạng thái của trình phát YouTube (`onStateChange`).
public enum YouTubePlayerState: Int, Sendable, Equatable {
    case unstarted = -1
    case ended = 0
    case playing = 1
    case paused = 2
    case buffering = 3
    case cued = 5
}

/// Giới hạn số tin mỗi giây từ trang (TH.2 mục 7): quá thì bỏ tin, không làm nghẽn luồng chính.
public struct MessageBudget: Sendable, Equatable {
    public let perSecond: Int
    private var windowStart: Double = -.infinity
    private var count = 0

    public init(perSecond: Int = 20) {
        self.perSecond = max(perSecond, 1)
    }

    /// `true` khi tin lúc `now` (giây) còn trong hạn mức.
    public mutating func admit(now: Double) -> Bool {
        if now - windowStart >= 1 || now < windowStart {
            windowStart = now
            count = 0
        }
        count += 1
        return count <= perSecond
    }
}
