import Foundation
import Testing

@testable import CoreModel

@Suite("YouTube chỉ video (TH.2)")
struct YouTubeVideoOnlyTests {
    // Mã video mẫu: chuỗi 11 ký tự bịa, không phải video thật của ai.
    let id = "aBcD3fG7hJk"

    @Test("Nhận các dạng link YouTube, lấy mã và giây bắt đầu")
    func parsesLinks() throws {
        let cases: [(String, Int)] = [
            ("https://www.youtube.com/watch?v=\(id)", 0),
            ("https://www.youtube.com/watch?v=\(id)&t=12s", 12),
            ("youtube.com/watch?list=PL1&v=\(id)&t=1m30s", 90),
            ("https://youtu.be/\(id)?t=75", 75),
            ("https://youtu.be/\(id)?si=abc", 0),
            ("https://m.youtube.com/watch?v=\(id)", 0),
            ("https://music.youtube.com/watch?v=\(id)", 0),
            ("https://www.youtube.com/shorts/\(id)", 0),
            ("https://www.youtube.com/live/\(id)?feature=share", 0),
            ("https://www.youtube.com/embed/\(id)?start=30", 30),
            ("https://www.youtube-nocookie.com/embed/\(id)", 0),
            ("https://www.youtube.com/watch?v=\(id)#t=1h2m3s", 3_723),
            ("  https://WWW.YOUTUBE.COM/watch?v=\(id)  ", 0),
        ]
        for (address, start) in cases {
            let link = try #require(YouTubeLink.parse(address), "\(address)")
            #expect(link.videoID == id, "\(address)")
            #expect(link.start == start, "\(address)")
        }
    }

    @Test("Link lạ, mã sai, tên miền giả: không phải video")
    func rejectsOthers() {
        for address in [
            "https://kahoot.it", "https://www.youtube.com/", "https://www.youtube.com/@kenh",
            "https://www.youtube.com/watch?v=ngan", "https://www.youtube.com/watch?v=\(id)x",
            "https://www.youtube.com/watch?v=aBcD3fG7h%27", "https://youtube.com.evil.example/watch?v=\(id)",
            "https://notyoutube.com/watch?v=\(id)", "javascript:alert(1)", "file:///watch?v=\(id)",
            "https://user:pw@www.youtube.com/watch?v=\(id)", "",
        ] {
            #expect(YouTubeLink.parse(address) == nil, "\(address)")
        }
    }

    @Test("Giây bắt đầu: dạng lạ hay quá 12 giờ thì từ đầu")
    func startSeconds() {
        #expect(YouTubeLink.seconds("90") == 90)
        #expect(YouTubeLink.seconds("2m") == 120)
        #expect(YouTubeLink.seconds("1h") == 3_600)
        #expect(YouTubeLink.seconds("1m1h") == nil)
        #expect(YouTubeLink.seconds("1x") == nil)
        #expect(YouTubeLink.seconds("12") == 12)
        #expect(YouTubeLink.seconds("-5") == nil)
        #expect(YouTubeLink.parse("https://youtu.be/\(id)?t=99999999")?.start == 0)
    }

    @Test("Tuỳ chọn Chỉ video: kẹp giá trị, chỉ ghi trường khác mặc định, đọc khoan dung")
    func optionsCoding() throws {
        let clamped = VideoOnlyOptions(start: -3, stopEarly: 500)
        #expect(clamped.start == 0 && clamped.stopEarly == 120)
        let plain = try JSONEncoder().encode(VideoOnlyOptions())
        #expect(String(decoding: plain, as: UTF8.self) == "{}")
        let odd = Data(#"{"stopEarly":"x","atEnd":"bay","autoplayOnAir":false,"start":15}"#.utf8)
        let decoded = try JSONDecoder().decode(VideoOnlyOptions.self, from: odd)
        #expect(decoded == VideoOnlyOptions(start: 15, autoplayOnAir: false))
        let loop = VideoOnlyOptions(stopEarly: 5, atEnd: .loop, pauseOffAir: false)
        let again = try JSONDecoder().decode(VideoOnlyOptions.self, from: JSONEncoder().encode(loop))
        #expect(again == loop)
    }

    @Test("Nguồn trang web cũ không có khoá Chỉ video vẫn đọc được; khoá mới đọc ra lại")
    func pageCoding() throws {
        let old = Data(#"{"url":"https://www.youtube.com/watch?v=aBcD3fG7hJk"}"#.utf8)
        let page = try JSONDecoder().decode(WebPageRef.self, from: old)
        #expect(page.videoOnly == nil && page.videoOnlyLink == nil)
        var next = page
        next.videoOnly = VideoOnlyOptions(start: 12)
        let data = try JSONEncoder().encode(next)
        #expect(String(decoding: data, as: UTF8.self).contains("videoOnly"))
        let back = try JSONDecoder().decode(WebPageRef.self, from: data)
        #expect(back.videoOnlyLink?.videoID == id)
        #expect(String(decoding: try JSONEncoder().encode(page), as: UTF8.self).contains("videoOnly") == false)
        let broken = Data(#"{"url":"https://kahoot.it","videoOnly":7}"#.utf8)
        #expect(try JSONDecoder().decode(WebPageRef.self, from: broken).videoOnly == nil)
    }

    @Test("Hộp Thêm trang web: dán link YouTube thì bật Chỉ video, lấy giây bắt đầu; trang thường không có")
    func draft() throws {
        var draft = WebPageDraft(address: "https://www.youtube.com/watch?v=\(id)&t=12s")
        #expect(draft.isVideoOnly)
        #expect(draft.videoOptions.start == 12)
        guard case .webPage(let page) = try #require(draft.source()).kind else {
            Issue.record("Phải là Nguồn trang web")
            return
        }
        #expect(page.videoOnly?.start == 12)
        draft.address = "https://youtu.be/\(id)?t=40"
        draft.syncStartFromAddress()
        #expect(draft.videoOptions.start == 40)
        draft.videoOnlyOn = false
        guard case .webPage(let off) = try #require(draft.source()).kind else { return }
        #expect(off.videoOnly == nil)
        let kahoot = WebPageDraft(address: "kahoot.it")
        #expect(!kahoot.isVideoOnly)
        guard case .webPage(let plain) = try #require(kahoot.source()).kind else { return }
        #expect(plain.videoOnly == nil)
    }

    @Test("Sửa nguồn YouTube lưu trước TH.2: giữ như cũ (không tự bật Chỉ video)")
    func draftEditingOld() throws {
        let source = InputSource(
            id: InputSource.newWebPageID(), name: "Video", kind: .webPage(WebPageRef(url: "https://youtu.be/\(id)")))
        let draft = try #require(WebPageDraft(editing: source))
        #expect(!draft.isVideoOnly)
    }

    @Test("Trang trình phát: tham số chính thức, mã video đã kiểm, lệnh chỉ là hàm cố định")
    func playerPage() {
        let html = YouTubePlayerPage.html(videoID: id, start: 12)
        for part in [
            "controls:0", "fs:0", "disablekb:1", "iv_load_policy:3", "rel:0", "start:12", "autoplay:0",
            "https://www.youtube.com/iframe_api", "var id='\(id)'", YouTubePlayerPage.bridgeName,
        ] {
            #expect(html.contains(part), "\(part)")
        }
        #expect(!html.contains("cc_load_policy"))
        let evil = YouTubePlayerPage.html(videoID: "');alert(1)//", start: 0)
        #expect(evil.contains("var id=''"))
        #expect(!evil.contains("alert(1)"))
        #expect(YouTubePlayerPage.command(.seek(12.345)) == "window.tc&&tc.seek(12.35)")
        #expect(YouTubePlayerPage.command(.seek(-4)) == "window.tc&&tc.seek(0.00)")
        #expect(YouTubePlayerPage.command(.seek(.nan)) == nil)
        #expect(YouTubePlayerPage.command(.hold) == nil)
    }

    @Test("Tin từ trang: chỉ nhận lược đồ đã biết, số hữu hạn")
    func messages() {
        #expect(YouTubePlayerMessage.parse(["k": "ready", "dur": 252.5]) == .ready(duration: 252.5))
        #expect(
            YouTubePlayerMessage.parse(["k": "state", "s": 1, "t": 10, "dur": 252])
                == .state(.playing, time: 10, duration: 252))
        #expect(YouTubePlayerMessage.parse(["k": "time", "t": -5, "dur": 1e12]) == .time(0, duration: 48 * 3_600))
        #expect(YouTubePlayerMessage.parse(["k": "error", "code": 150]) == .error(code: 150))
        #expect(YouTubePlayerMessage.parse(["k": "apiFailed"]) == .apiFailed)
        #expect(YouTubePlayerMessage.parse(["k": "state", "s": 9, "t": 1, "dur": 2]) == nil)
        #expect(YouTubePlayerMessage.parse(["k": "time", "t": "1", "dur": 2]) == nil)
        #expect(YouTubePlayerMessage.parse(["k": "run", "code": "rm"]) == nil)
        #expect(YouTubePlayerMessage.parse("chuỗi") == nil)
        #expect(YouTubePlayerMessage.parse(["k": "ready", "dur": Double.infinity]) == nil)
    }

    @Test("Hạn mức tin: quá 20 tin mỗi giây thì bỏ, sang giây sau nhận lại")
    func budget() {
        var budget = MessageBudget(perSecond: 20)
        var admitted = 0
        for step in 0..<30 where budget.admit(now: 10 + Double(step) * 0.01) { admitted += 1 }
        #expect(admitted == 20)
        let later = budget.admit(now: 11.5)
        #expect(later)
    }

    @Test("Mã lỗi trình phát: cấm nhúng và thiếu gốc thì lùi về trang xem")
    func errors() {
        #expect(YouTubePlayerError(code: 150) == .embedBlocked)
        #expect(YouTubePlayerError(code: 101).offersWatchPage)
        #expect(YouTubePlayerError(code: 153).offersWatchPage)
        #expect(!YouTubePlayerError(code: 100).offersWatchPage)
        #expect(YouTubePlayerError(code: 2) == .invalidID)
        #expect(YouTubePlayerError(code: 77) == .other(77))
        #expect(YouTubePlayerError(code: 77).shortText.contains("77"))
    }
}

@Suite("Máy trạng thái phát YouTube (TH.2 mục 5)")
struct YouTubePlaybackTests {
    func ready(_ options: VideoOnlyOptions = VideoOnlyOptions(), duration: Double = 252) -> YouTubePlayback {
        var playback = YouTubePlayback(options: options)
        _ = playback.handle(.ready(duration: duration), now: 0)
        return playback
    }

    @Test("Sẵn sàng mà chưa cần phát: mồi khung đầu tắt tiếng 1,5 giây rồi dừng, giữ hình (không lên ảnh bìa YouTube)")
    func primeFirstFrame() {
        var playback = YouTubePlayback(options: VideoOnlyOptions())
        let r1 = playback.handle(.ready(duration: 100), now: 0)
        #expect(r1 == [.mute(true), .play])
        let r2 = playback.handle(.state(.playing, time: 0.2, duration: 100), now: 1)
        #expect(r2.isEmpty)
        let r3 = playback.handle(.time(1.0, duration: 100), now: 2)
        #expect(r3.isEmpty)
        let r4 = playback.handle(.time(1.8, duration: 100), now: 3)
        #expect(r4 == [.hold, .pause, .seek(0), .mute(false)])
        #expect(playback.phase == .paused)
        #expect(playback.isHolding)
        // Phát sau đó: thả hình khi đã chạy 0,8 giây (dấu phát của YouTube tắt hẳn), không thả ngay.
        let r5 = playback.requestPlay()
        #expect(r5 == [.play])
        let r6 = playback.handle(.state(.playing, time: 0, duration: 100), now: 4)
        #expect(r6.isEmpty)
        let r7 = playback.handle(.time(0.5, duration: 100), now: 5)
        #expect(r7.isEmpty)
        let r8 = playback.handle(.time(0.9, duration: 100), now: 6)
        #expect(r8 == [.release])
        #expect(YouTubePlayerPage.command(.mute(true)) == "window.tc&&tc.mute(true)")
    }

    @Test("Bấm phát lúc đang mồi: phát tiếp có tiếng, không dừng")
    func playWhilePriming() {
        var playback = ready()
        _ = playback.handle(.state(.playing, time: 0.2, duration: 252), now: 1)
        _ = playback.requestPlay()
        let r1 = playback.handle(.time(0.4, duration: 252), now: 2)
        #expect(r1 == [.mute(false)])
        #expect(playback.phase == .playing)
    }

    @Test("Tua lúc đang phát: giữ hình tới khi chạy ổn ở chỗ mới")
    func holdWhileSeeking() {
        var playback = ready()
        _ = playback.requestPlay()
        _ = playback.handle(.state(.playing, time: 10, duration: 252), now: 1)
        let r1 = playback.requestSeek(to: 100)
        #expect(r1 == [.hold, .seek(100)])
        let r2 = playback.handle(.state(.buffering, time: 100, duration: 252), now: 2)
        #expect(r2.isEmpty)
        let r3 = playback.handle(.state(.playing, time: 100.1, duration: 252), now: 3)
        #expect(r3.isEmpty)
        let r4 = playback.handle(.time(100.9, duration: 252), now: 4)
        #expect(r4 == [.release])
        #expect(!playback.isHolding)
    }

    @Test("Phát chờ trình phát sẵn sàng; sẵn sàng rồi thì phát ngay")
    func playBeforeReady() {
        var playback = YouTubePlayback(options: VideoOnlyOptions())
        let r1 = playback.requestPlay()
        #expect(r1.isEmpty)
        let r2 = playback.handle(.ready(duration: 100), now: 0)
        #expect(r2 == [.play])
        var other = ready()
        let r3 = other.requestPlay()
        #expect(r3 == [.play])
    }

    @Test("Dừng: giữ hình trước rồi mới dừng; phát lại thì thả khi đã chạy 0,8 giây")
    func pauseHoldsFirst() {
        var playback = ready()
        _ = playback.requestPlay()
        _ = playback.handle(.state(.playing, time: 5, duration: 252), now: 1)
        let r4 = playback.requestPause()
        #expect(r4 == [.hold, .pause])
        #expect(playback.isHolding)
        let r5 = playback.requestPlay()
        #expect(r5 == [.play])
        #expect(playback.isHolding)
        let r6 = playback.handle(.state(.playing, time: 6, duration: 252), now: 2)
        #expect(r6.isEmpty)
        let r6b = playback.handle(.time(6.9, duration: 252), now: 3)
        #expect(r6b == [.release])
        #expect(!playback.isHolding)
    }

    @Test("Dừng sớm 20 giây: tới chỗ dừng thì giữ khung cuối, không chạm màn kết")
    func stopEarly() {
        var playback = ready()
        _ = playback.requestPlay()
        _ = playback.handle(.state(.playing, time: 200, duration: 252), now: 1)
        #expect(playback.stopPoint == 232)
        let r7 = playback.handle(.time(231.9, duration: 252), now: 2)
        #expect(r7.isEmpty)
        let r8 = playback.handle(.time(232.1, duration: 252), now: 3)
        #expect(r8 == [.hold, .pause])
        #expect(playback.phase == .ended)
        #expect(playback.statusText(now: 3) == "Đã hết · giữ khung cuối")
        // Lệnh dừng tới muộn, trình phát còn báo đang phát: dừng lại, không thả hình.
        let r9 = playback.handle(.state(.playing, time: 232.3, duration: 252), now: 3.1)
        #expect(r9 == [.pause])
        #expect(playback.isHolding)
    }

    @Test("Trình phát tự dừng: giữ hình ngay, phát lại thì thả")
    func playerPausedItself() {
        var playback = ready()
        _ = playback.requestPlay()
        _ = playback.handle(.state(.playing, time: 5, duration: 252), now: 1)
        let paused = playback.handle(.state(.paused, time: 6, duration: 252), now: 2)
        #expect(paused == [.hold])
        let again = playback.handle(.state(.paused, time: 6, duration: 252), now: 2.5)
        #expect(again.isEmpty)
        let resumed = playback.handle(.state(.playing, time: 6, duration: 252), now: 3)
        #expect(resumed.isEmpty)
        let settled = playback.handle(.time(6.8, duration: 252), now: 4)
        #expect(settled == [.release])
    }

    @Test("Dừng sớm 0 vẫn chừa nửa giây để không lên lưới gợi ý")
    func zeroStopEarly() {
        let playback = ready(VideoOnlyOptions(stopEarly: 0), duration: 100)
        #expect(playback.stopPoint == 99.5)
    }

    @Test("Video ngắn hơn chỗ dừng sớm: vẫn phát ít nhất 1 giây từ chỗ bắt đầu")
    func shortVideo() {
        let playback = ready(VideoOnlyOptions(start: 0, stopEarly: 20), duration: 10)
        #expect(playback.stopPoint == 1)
    }

    @Test("Lặp lại: tới chỗ dừng thì tua về chỗ bắt đầu và phát tiếp, LED giữ hình tới khi chạy lại")
    func loop() {
        var playback = ready(VideoOnlyOptions(start: 12, atEnd: .loop))
        _ = playback.requestPlay()
        _ = playback.handle(.state(.playing, time: 100, duration: 252), now: 1)
        let r10 = playback.handle(.time(240, duration: 252), now: 2)
        #expect(r10 == [.hold, .seek(12), .play])
        let r11 = playback.handle(.state(.playing, time: 12.1, duration: 252), now: 3)
        #expect(r11.isEmpty)
        let r11b = playback.handle(.time(13, duration: 252), now: 4)
        #expect(r11b == [.release])
    }

    @Test("Đã hết rồi phát lại: về chỗ bắt đầu")
    func replayAfterEnd() {
        var playback = ready(VideoOnlyOptions(start: 30))
        _ = playback.requestPlay()
        _ = playback.handle(.state(.playing, time: 240, duration: 252), now: 1)
        #expect(playback.phase == .ended)
        let r12 = playback.requestPlay()
        #expect(r12 == [.seek(30), .play])
    }

    @Test("Video trực tiếp: không dừng sớm, không lặp")
    func live() {
        var playback = ready(VideoOnlyOptions(atEnd: .loop), duration: 0)
        _ = playback.requestPlay()
        #expect(playback.stopPoint == nil)
        let r13 = playback.handle(.state(.playing, time: 5_000, duration: 0), now: 1)
        #expect(r13.isEmpty)
        #expect(playback.isLive)
        #expect(playback.statusText(now: 1) == "Đang phát · Trực tiếp")
    }

    @Test("Chờ mạng quá 3 giây thì báo; chạy lại thì hết báo")
    func buffering() {
        var playback = ready()
        _ = playback.requestPlay()
        _ = playback.handle(.state(.playing, time: 50, duration: 252), now: 1)
        _ = playback.handle(.state(.buffering, time: 51, duration: 252), now: 10)
        #expect(!playback.isWaitingForNetwork(now: 12))
        #expect(playback.isWaitingForNetwork(now: 13.5))
        #expect(playback.statusText(now: 13.5) == "Chờ mạng · LED giữ hình")
        _ = playback.handle(.state(.playing, time: 52, duration: 252), now: 14)
        #expect(!playback.isWaitingForNetwork(now: 20))
    }

    @Test("Lên màn tự phát, gỡ khỏi màn thì dừng; tắt tuỳ chọn thì không")
    func onAir() {
        var playback = ready()
        let r14 = playback.airChanged(onAir: true)
        #expect(r14 == [.play])
        _ = playback.handle(.state(.playing, time: 1, duration: 252), now: 1)
        let r15 = playback.airChanged(onAir: false)
        #expect(r15 == [.hold, .pause])
        var manual = ready(VideoOnlyOptions(autoplayOnAir: false, pauseOffAir: false))
        let r16 = manual.airChanged(onAir: true)
        #expect(r16.isEmpty)
        _ = manual.requestPlay()
        _ = manual.handle(.state(.playing, time: 1, duration: 252), now: 1)
        let r17 = manual.airChanged(onAir: false)
        #expect(r17.isEmpty)
    }

    @Test("Tua: kẹp trong video và trước chỗ dừng; về đầu là về chỗ bắt đầu")
    func seek() {
        var playback = ready(VideoOnlyOptions(start: 12))
        let r18 = playback.requestSeek(to: -10)
        #expect(r18 == [.seek(0)])
        let r19 = playback.requestSeek(to: 9_999)
        #expect(r19 == [.seek(232)])
        let r20 = playback.requestSeek(to: .nan)
        #expect(r20.isEmpty)
        let r21 = playback.requestRestart()
        #expect(r21 == [.seek(12)])
    }

    @Test("Lỗi: dừng mọi lệnh, thẻ hiện lời báo ngắn")
    func failure() {
        var playback = ready()
        _ = playback.handle(.error(code: 150), now: 1)
        #expect(playback.phase == .failed(.embedBlocked))
        let r22 = playback.requestPlay()
        #expect(r22.isEmpty)
        #expect(playback.statusText(now: 1) == "Chủ video cấm nhúng")
        var noAPI = YouTubePlayback(options: VideoOnlyOptions())
        _ = noAPI.handle(.apiFailed, now: 0)
        #expect(noAPI.phase == .failed(.apiUnavailable))
    }

    @Test("Đồng hồ m:ss và h:mm:ss")
    func clock() {
        #expect(YouTubePlayback.clock(0) == "0:00")
        #expect(YouTubePlayback.clock(105.9) == "1:45")
        #expect(YouTubePlayback.clock(3_723) == "1:02:03")
        #expect(YouTubePlayback.clock(.nan) == "0:00")
    }
}
