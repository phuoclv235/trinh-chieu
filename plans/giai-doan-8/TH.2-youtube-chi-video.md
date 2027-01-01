# TH.2 Chiếu video YouTube chỉ video (trình phát nhúng chính thức)

Lập 30/12/2026, thread "Chiếu YouTube toàn màn chỉ video". Phuoc hỏi 30/12 23:23 giờ VN: "chèn link youtube vào nguồn thì làm sao để chiếu lên fullscreen chỉ video"; 23:31: "chiếu không sub, không dính thẻ...". **Phuoc chọn B "Trình phát nhúng chính thức" 30/12 23:30 giờ VN** (thẻ "Chọn cách làm nút chiếu YouTube chỉ video cho Nguồn trang web"). **Phuoc duyệt mẫu 30/12 23:38 giờ VN ("Duyệt, code theo mẫu").** Mẫu `design/youtube-video-only.html` (artifact https://claude.ai/artifact/6v8gh9tfgbkXsTCmR6Puvw, kiểm ở 1512 và 390 không tràn, có tiếng Anh).

Kết luận: khi địa chỉ của Nguồn trang web (TH.1) là một video YouTube, Hệ thống không mở trang xem của YouTube mà mở **trang trình phát của chính Hệ thống** chứa trình phát nhúng chính thức (YouTube IFrame Player API). Video đầy khung, không thanh tìm kiếm, bình luận, cột gợi ý, không thanh điều khiển; phát, dừng, tua bằng nút của Hệ thống. Không tải video về, không chặn quảng cáo.

## 1. Bối cảnh

- Bản 0.9.49: dán link YouTube vào Nguồn trang web thì LED hiện cả trang xem (thanh trên, cột gợi ý, bình luận). Nút toàn màn của YouTube không chạy: `WebPageHost` không bật toàn màn phần tử và cửa sổ trang là `.fullScreenNone`. Cách tạm đã gửi Phuoc: CSS riêng phóng `#movie_player` (chưa thử máy thật).
- Mở thẳng link `/embed/` trong `WKWebView` dễ bị lỗi 153 ("Video player configuration error"): YouTube đòi trang nhúng có Referer, mà trang mở trực tiếp hay `loadHTMLString` không có gốc thì không gửi.
- Tham khảo: ProPresenter, vMix (Web Browser input dán link YouTube nhưng hiện cả trình phát), OBS (Browser Source dùng link embed). Không ứng dụng nào trong nhóm đó điều khiển phát YouTube từ nút của mình; đây là điểm thêm.

Mã nguồn mở: thư viện bọc IFrame API (vd. `youtube-ios-player-helper` của Google, Apache 2.0, iOS) chỉ là một trang HTML nhỏ và cầu tin nhắn. Không thêm thư viện ngoài (`docs/kien-truc.md`); lấy cách làm (trang HTML gọi `YT.Player`, cầu `WKScriptMessageHandler`), viết lại gọn trong repo.

## 2. Tắt được gì, không tắt được gì (tài liệu `developers.google.com/youtube/player_parameters` và Chính sách nhà phát triển, đọc 30/12)

| Thứ trên màn | Kết quả | Cách |
| --- | --- | --- |
| Thanh tìm kiếm, bình luận, cột gợi ý, tiêu đề trang | Không còn | Không mở trang xem, chỉ có trình phát |
| Thanh điều khiển, nút toàn màn, phím của trình phát | Tắt | `controls=0`, `fs=0`, `disablekb=1` |
| Chú thích cũ (annotation) | Tắt | `iv_load_policy=3` |
| Phụ đề | Tắt (cần thử máy thật) | Không dùng `cc_load_policy=1`; phụ đề theo lựa chọn người xem, kho dữ liệu riêng của Nguồn trang web chưa bật. Thêm lệnh của chính trình phát `unloadModule('captions')` khi sẵn sàng và mỗi lần bắt đầu phát. Lệnh này không có trong tài liệu: không chạy thì vẫn đúng mặc định |
| Lưới video gợi ý khi hết bài | Không tắt được (`rel=0` chỉ giới hạn cùng kênh) | Hệ thống dừng trước khi hết (mục 5) nên màn này không lên LED |
| Thẻ cuối video (end screen) chủ video gắn, 5–20 giây cuối | Không tắt được | Ô "Dừng sớm" mặc định 20 giây cắt đoạn đó |
| Thẻ thông tin (chữ "i" góc trên) | Không tắt được | Hiện thoáng vài giây đúng lúc chủ video chọn. Video của kênh Hội Thánh: gỡ trong YouTube Studio |
| Lớp phủ "Video khác" khi dừng giữa chừng | Không tắt được | Hệ thống Giữ hình trước khi ra lệnh dừng (mục 5), LED đứng ở khung video |
| Logo, tên kênh nhỏ của YouTube | Phải giữ | Chính sách III.F.2.c |
| Quảng cáo | Không chặn | Chính sách III.I.5. Chủ kênh tắt kiếm tiền, hoặc đăng nhập YouTube Premium trong cửa sổ điều khiển trang |

Chính sách III.I.6 cấm "modify, build upon, or block any portion or functionality of a YouTube player": Hệ thống **không** chèn CSS hay che phần nào bên trong trình phát. Giữ hình (đóng băng khung chụp của Hệ thống) không chạm vào trình phát; trình phát vẫn hiện nguyên trong cửa sổ điều khiển trang.

Nếu cần sạch tuyệt đối: chiếu tệp gốc như clip. Video của kênh mình tải được trong YouTube Studio. Bài Hướng dẫn ghi rõ điều này.

## 3. Trang trình phát và gốc (điểm rủi ro, đo ở PR 0)

Trang `youtube-player.html` nằm trong gói app (không tải mã từ mạng), nạp bằng `loadHTMLString(_:baseURL:)`. Ba cách cho trang có gốc để YouTube nhận Referer, thử theo thứ tự, lấy cách đầu tiên đạt:

1. `baseURL` = `https://phuoclv235.github.io/trinh-chieu/player/` (tên miền GitHub Pages của dự án, đã dùng cho `zoom/callback.html`). Trang vẫn chạy từ gói app; chỉ gốc là tên miền đó. `<meta name="referrer" content="strict-origin-when-cross-origin">`, `origin=` trong địa chỉ nhúng bằng `location.origin`.
2. Trang đặt hẳn trên GitHub Pages (`docs/player/youtube.html`), nạp bằng `load`. Cần mạng (YouTube cũng cần mạng nên không thêm điểm hỏng), nhưng mã trang tải từ mạng: khoá bằng kiểm SHA-256 nội dung trước khi chạy cầu.
3. Trang phục vụ ở `http://127.0.0.1:<cổng>` của LocalWeb. Ghi kết quả để biết, khả năng YouTube không nhận gốc máy này.

PR 0 (Mac Studio, mở rộng `Tools/web-probe`): với một video công khai của kênh thử (không phải video của Hội Thánh), đo ba cách trên: có lỗi 153 không, `unloadModule('captions')` có tắt phụ đề tự động không, lớp phủ khi dừng, thời điểm thẻ cuối, chụp 60 khung/giây ở 1920 × 1080 trong chỗ đỗ của TH.1. Kết quả vào mục 11.

## 4. Mô hình (lõi `CoreModel/Input`, Linux, có test)

- `YouTubeLink.parse(_:) -> YouTubeLink?`: nhận `youtube.com/watch?v=`, `youtu.be/`, `/shorts/`, `/live/`, `/embed/`, `m.`, `music.`, `youtube-nocookie.com`; mã video đúng 11 ký tự `[A-Za-z0-9_-]`. Lấy `t=`/`start=` (dạng `90`, `90s`, `1m30s`, `1h2m3s`). `list=` bỏ qua (chỉ chiếu một video, mục 10). Địa chỉ lạ, mã sai thì `nil` (vẫn là trang web thường).
- `WebPageRef.videoOnly: VideoOnlyOptions?`: có khi địa chỉ là YouTube và người điều khiển để bật "Chỉ video". Trường: `start` (giây, từ link, sửa được), `stopEarly` (giây, 0–120, mặc định 20), `atEnd` (`.holdLastFrame` mặc định, `.loop`), `autoplayOnAir` (mặc định bật), `pauseOffAir` (mặc định bật). Đọc khoan dung, chỉ ghi khi có; bản cũ đọc tệp mới thì bỏ qua khoá lạ, mở trang xem như trước. Không đổi trường cũ nên không cần chuyển đổi tệp; cài đặt vẫn giữ `.bak` theo luật chung khi ghi.
- `YouTubeEmbed.url(videoID:start:origin:)`: dựng địa chỉ `https://www.youtube.com/embed/<id>?enablejsapi=1&origin=…&controls=0&fs=0&disablekb=1&iv_load_policy=3&rel=0&playsinline=1&autoplay=0&start=N`. Dùng `www.youtube.com` (không `-nocookie`) để đăng nhập Premium trong kho dữ liệu riêng có tác dụng.
- `YouTubePlayback` (máy trạng thái thuần): vào là sự kiện từ trang (`ready`, `state`, `time`, `duration`, `error`), ra là lệnh (`play`, `pause`, `seek`, `hold`, `release`) và trạng thái hiện (`chưa sẵn`, `sẵn sàng`, `đang phát`, `đang chờ mạng`, `đã hết · giữ khung cuối`, `lỗi`). Luật dừng sớm, lặp, video trực tiếp (không dừng sớm), lỗi.
- Mã lỗi trình phát → lời báo và hướng xử lý: `2` mã sai, `5` không phát được, `100` video bị xoá hay riêng tư, `101`/`150` chủ video không cho nhúng, `153` thiếu gốc. `101`, `150`, `153` lùi về trang xem (mục 6).
- Cầu tin nhắn: lược đồ hẹp, chỉ số và mã trạng thái đã biết, giới hạn 20 tin mỗi giây; tin sai lược đồ bỏ và ghi nhật ký `input`.

## 5. Phát trên LED

- Lên màn (thẻ vào một Cảnh đang chiếu): `autoplayOnAir` thì phát từ vị trí hiện tại. Rời màn: `pauseOffAir` thì dừng, giữ vị trí.
- Dừng do người điều khiển hay do luật: Hệ thống bật Giữ hình (`InputFrameHub.setHold`) trước, rồi mới ra lệnh dừng, nên lớp phủ của trình phát không lên LED.
- Phát (từ lúc dừng, sẵn sàng hay đã hết), đổi 01/01/2027 theo phương án A (thử tay PR 676 @722a2da: mỗi lần chuyển sang phát, YouTube tự vẽ dấu tròn giữa hình khoảng 2,5 đến 3,5 giây, `controls=0` không tắt được, điều khoản không cho che): LED giữ khung đang hiện, trình phát tắt tiếng, tua lùi `YouTubePlayback.warmupSeconds` (3,5 giây, hằng số duy nhất) rồi phát; chạy tới đúng khung đang giữ thì mở tiếng và thả Giữ hình. Không đủ chỗ lùi (gần chỗ bắt đầu): phát từ đó, đủ giây thì tua về rồi thả sau 0,5 giây. Thẻ ghi "Đang chuẩn bị · LED giữ hình". Quá 15 giây chưa xong thì thả. Video trực tiếp phát luôn.
- Nguồn Chỉ video luôn chạy sẵn (`WebPageRef.runsAhead`): mở ngay, mồi khung đầu (phát tắt tiếng 1,5 giây rồi dừng, tua về chỗ bắt đầu), nên lên màn là có khung để giữ. Quá ngân sách 2 trang thì thẻ báo "Chưa chạy sẵn · đã có 2 trang web đang chạy" (`InputDemand.webPages(...).waiting`), không lặng lẽ đen lúc lên màn.
- Dừng sớm: trang hỏi thời gian 4 lần mỗi giây; tới `thời lượng − stopEarly` thì Giữ hình rồi dừng; `.loop` thì tua về `start` và phát tiếp (có khoảng đen ngắn của trình phát, Giữ hình che đi).
- Đang chờ mạng (`buffering` quá 3 giây): LED giữ khung cuối (đường TH.1 có sẵn), cảnh báo nhẹ "YouTube đang chờ mạng". Có mạng lại thì chạy tiếp, tự thả.
- Quảng cáo: IFrame API không báo có quảng cáo. Hệ thống không dò, không chặn. Hộp thiết lập và bài Hướng dẫn ghi rõ rủi ro.

## 6. Lùi khi không nhúng được

Lỗi `101`, `150` (chủ video cấm nhúng) hoặc `153` (thiếu gốc, mọi cách ở mục 3 hỏng): thẻ báo "Video này không cho nhúng" và nút **Mở trang xem YouTube**. Bấm thì nạp trang xem thường, chèn sẵn CSS chỉ ẩn phần **ngoài** trình phát (thanh trên, cột gợi ý, mô tả, bình luận) và phóng khung trình phát đầy trang. Không ẩn, không che phần nào trong trình phát (thanh điều khiển của YouTube vẫn tự ẩn khi đang phát và chuột không ở trên). Đó là phương án A trong thẻ của Phuoc, đã chỉnh cho đúng chính sách. Không tự lùi mà không báo: người điều khiển phải thấy video sẽ có thanh và thẻ.

## 7. Bảo mật (theo TH.1 mục 6, thêm)

- Trang trình phát là mã của Hệ thống. Cầu `WKScriptMessageHandler` tên `tcPlayer` chỉ gắn cho nguồn Chỉ video, chỉ nhận tin từ khung chính có gốc đúng mục 3 (`frameInfo.isMainFrame`, `securityOrigin`). Tin từ khung YouTube bị bỏ.
- Lệnh từ Hệ thống vào trang chỉ là lời gọi hàm cố định với tham số số (`tc.seek(12.5)`), không ghép chuỗi người dùng nhập.
- Luật điều hướng TH.1 giữ nguyên; khung chính không được rời trang trình phát (bấm logo YouTube trong trình phát thì mở trong khung con bị chặn, không mở cửa sổ mới).
- Nhật ký chỉ ghi mã video đã băm 8 ký tự, không ghi mã video thật (repo công khai, video riêng tư của Hội Thánh).

## 8. Giao diện (mẫu `design/youtube-video-only.html`, Phuoc duyệt trước khi code)

1. **Hộp Trang web**: dán link YouTube thì hiện dải "Video YouTube" với công tắc **Chỉ video** (bật sẵn). Bật thì hiện: Bắt đầu từ, Dừng sớm … giây, Khi hết (Giữ khung cuối / Lặp lại), Tự phát khi lên màn; ẩn Cỡ chữ trang và CSS riêng (không dùng được). Một dòng nhắc quảng cáo và mạng.
2. **Thẻ nguồn** ở ngăn Nguồn vào: nhãn nhỏ "Chỉ video", dòng trạng thái có thời gian (`Đang phát 1:05 / 3:42`), vạch tiến độ mảnh ở đáy hình nhỏ.
3. **Cửa sổ điều khiển trang**: với nguồn Chỉ video, thanh trên thay ô địa chỉ bằng hàng phát: Về đầu, Lùi 10 giây, Phát/Dừng (phím cách khi cửa sổ có tiêu điểm), Tới 10 giây, thanh thời gian kéo được, thời gian, tắt tiếng; giữ nút Giữ hình và viền đang lên màn của TH.1.
4. **Menu chuột phải** thẻ: Phát, Dừng, Về đầu, Mở cửa sổ điều khiển trang, Tải lại.
5. **Trạng thái lỗi**: không cho nhúng, video bị xoá hay riêng tư, chờ mạng, chưa có mạng khi mở.

Chữ mới có bản Anh trong `Localizable.xcstrings` ngay trong PR (TQ.1). Không có chữ lên LED.

## 9. Việc đi kèm

- Kiểm tra trước buổi nhóm (TD.8): nguồn Chỉ video thì kiểm trình phát sẵn sàng trong 8 giây, báo lỗi nhúng sớm.
- Bài Hướng dẫn "Chiếu video YouTube" (`.md` và `.en.md`): cách dán, phần tắt được và không, quảng cáo, mất mạng, chiếu tệp gốc.
- ⌘K: "Phát video: tên", "Dừng video: tên".
- Bản đồ mã: dòng tra "Video YouTube có thanh, thẻ, phụ đề; lỗi 153; không phát khi lên màn" trỏ tới tệp mới.

## 10. Giả định (tự quyết, đổi được)

1. Chỉ một video mỗi nguồn; danh sách phát (`list=`) để sau.
2. Dừng sớm mặc định 20 giây (thẻ cuối dài nhất 20 giây). Video trực tiếp không dừng sớm.
3. Tự phát khi lên màn, dừng khi rời màn, bật sẵn.
4. Tiếng đi đường tiếng trang của TH.1 PR 3b, không đổi.
5. Không hỗ trợ Shorts dọc đặc biệt: hiện đúng tỉ lệ, viền đen hai bên.

## 11. Chia PR (cỡ vừa, so le theo quy tắc 30/12)

| PR | Nội dung | Nơi | Ghi chú |
| --- | --- | --- | --- |
| Đặc tả + mẫu | Tệp này, `design/youtube-video-only.html`, CHECKLIST | Linux | PR này |
| PR 0 | Bản thử mục 3 trên Mac Studio | Mac Studio | Song song PR 1 |
| PR 1 | Lõi mục 4: `YouTubeLink`, `VideoOnlyOptions`, `YouTubeEmbed`, `YouTubePlayback`, mã lỗi, test | Linux | Sau khi mẫu duyệt |
| PR 2 | Mac: trang trình phát, `WebPageHost` chế độ video, cầu tin nhắn, hàng phát, hộp, thẻ, menu, lùi mục 6, Giữ hình khi dừng, bài Hướng dẫn | Mac | Chờ PR 0 và PR 1; kiểm Mac Studio `check.sh --full` và chụp 1180/1280/1512/1920 |

## 12. Kết quả bản thử PR 0

Chạy trên Mac Studio 30/12 tại commit 7590ac3 (`Tools/youtube-probe`, video mẫu của Google, dài 1344 giây):

| Gốc trang | Kết quả |
| --- | --- |
| Không gốc (`loadHTMLString` không baseURL) | Sẵn sàng 0,8 s rồi lỗi 153 ngay, origin `null`. Không dùng được |
| `https://phuoclv235.github.io` | Sẵn sàng 0,5 s; phát, dừng, tua, hết đúng thứ tự trạng thái (1, 2, 3, 1, 0). Dùng được |
| `http://127.0.0.1:8765` | Như GitHub từng bước. Dùng được (đường lùi) |

- Chọn gốc GitHub Pages (`YouTubePlayerPage.defaultBaseURL`), không cần mở cổng trên máy.
- Ảnh khi dừng sạch: không tiêu đề, không dải video khác, không nút phát.
- 3 giây trước khi hết CÓ thẻ cuối ở góc phải trên: xác nhận cần Dừng sớm.
- Lệnh tắt phụ đề: track đọc lại trước và sau lệnh đều là tiếng Anh, nhưng ảnh sau lệnh không có dòng phụ đề nào. Cần xác nhận lại với video và tài khoản đang bật phụ đề khi thử tay PR 2.
