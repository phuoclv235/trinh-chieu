# TM.13 Nhạc nền (lớp Âm thanh) trên máy con

Phuoc 2026-12-21 20:58 VN: "Với lại Máy con không có phát âm thanh đươc hả?"; 21:11: "Nếu máy con ko có file audio thì có phát tiếng đc ko?"; 21:12: "Kiểm tra nhạc nền"; 21:14 chọn **"b"** trong ba hướng (A kéo tiếng từ Wing, B máy con tự phát nhạc nền khớp máy chủ, C máy chủ gửi tiếng tổng qua mạng).

## 1. Hiện trạng

- Máy con chỉ phát tiếng nằm trong video và clip, khi máy chủ bật "Tiếng trên máy con" (`NodeOptions.audio`, sự kiện `config`).
- Lớp Âm thanh do `ShowController` giao `AudioLayerState` cho `AudioSink` (`AudioLayerPlayer` trong `AppEnvironment`). Trạng thái này không nằm trong `RenderScene`, nên không tới máy con; tệp nhạc cũng không vào Danh sách cần có.

## 2. Thiết kế

Không sửa tệp nguy hiểm (`ShowState.swift`, `ShowCommand.swift`, `RenderScene.swift` chỉ đọc). Không đổi giao diện: công tắc "Tiếng trên máy con" sẵn có điều khiển luôn nhạc nền (không cần mẫu mới). Không tăng `NodeProtocolVersion.current`.

### 2.1 Giao thức (lõi `NodeSync`)

- Sự kiện SSE mới **`audio`**, theo đúng khuôn của `captions` và `videoClock` (`NodeEventName`, `NodeHub`, `NodeClient`, máy con bản cũ bỏ qua sự kiện lạ).
- Thân: `NodeAudio { state: NodeAudioState?, crossfade: Double }`. `state == nil` là dừng hẳn.
- `NodeAudioState`: `mediaID`, `playbackID`, `startedAt`, `offset`, `loop`, `isPaused`, `fadeOutUntil?`, và `volume` nếu lớp Âm thanh ở máy chủ có mức âm lượng riêng. Mốc thời gian mã hoá cùng cách với các sự kiện có mốc khác (`videoClock`, `applyAt`), tức giờ máy chủ; máy con đổi sang giờ mình bằng `ClockEstimator`. Đọc khoan dung: trường thiếu hay hỏng về mặc định, `mediaID` hỏng thì coi như `nil`.
- `NodeHub.setAudio(_:)`: lưu bản mới nhất, phát cho mọi máy con đang nối, đưa vào lời chào (sau `config`) và gửi lại sau `resync`. Không lọc theo kênh hay màn: nhạc nền là của cả máy.
- Máy chủ gửi lại `audio` hiện tại mỗi 10 giây khi đang phát (để máy con sửa trôi), không gửi khi không đổi và đang dừng.
- Danh sách cần có: mã media của bản đang phát vào nhóm ưu tiên cao nhất ("đang lên màn"); nhạc tự phát của mục kế tiếp vào nhóm "mục kế tiếp"; nhạc khác của chương trình đang mở, Bảng bấm nhanh, danh sách phát ghim vào nhóm còn lại. Dùng đúng `MediaManifestBuilder.build` hiện có, chỉ thêm mã vào các nhóm ở nơi gọi (và hàm thuần gom mã nếu cần).
- Hàm thuần `NodeAudioSync` (lõi, có test):
  - `position(state:nowMaster:)`: vị trí phải phát lúc này.
  - `correction(expected:actual:)`: lệch dưới 0,15 giây thì không làm gì; từ 0,15 giây thì tua thẳng. Không chỉnh tốc độ phát (tránh méo tiếng nhạc).
  - `shouldPlay(options:state:)`: chỉ phát khi `options.audio` bật.

### 2.2 Máy chủ (Mac, `App/TrinhChieu/Nodes`)

- Một `AudioSink` chuyển tiếp: bọc `AudioLayerPlayer` hiện có, gọi bộ phát thật trước rồi đẩy cùng trạng thái sang `NodeHub.setAudio` ở nền (không chặn luồng chính; không có máy con thì chỉ lưu, không tốn gì thêm).
- Máy chủ đang Tập dượt (tiếng không ra loa): gửi `state = nil` cho máy con, hết Tập dượt gửi lại trạng thái thật.
- Bổ sung mã media của nhạc vào nơi dựng Danh sách cần có.

### 2.3 Máy con (Mac, `App/TrinhChieu/NodeMode`)

- Dùng lại `AudioLayerPlayer` (đã có mờ chéo, mờ dần, thời hạn mở 8 giây, cô lập lỗi). `url` lấy từ `NodeMediaLocator`; phát ra loa mặc định của máy con.
- Nhận `audio`: đổi mốc sang giờ máy con rồi gọi `audioDidChange`. `onEnded` ở máy con không làm gì (máy chủ quyết định bản kế).
- Tệp chưa tải xong: lớp Âm thanh im, các lớp khác không đổi; khi tệp về (báo từ bộ đồng bộ media) thì phát ngay ở đúng vị trí. Tệp hỏng: cách ly như video hỏng, không thử lại quá một lần mỗi `etag`.
- `config` đổi `audio` bật hay tắt: áp ngay (tắt là dừng nhạc nền, bật là phát ở đúng vị trí).
- Mất máy chủ: nhạc đang phát chạy tiếp tới hết bản (không lặp vô hạn: `loop` thì vẫn lặp, giống máy chủ); máy chủ gửi `bye` thì mờ dần 1 giây rồi dừng. Nối lại nhận `audio` trong lời chào và sửa vị trí.
- Sửa trôi: mỗi lần nhận `audio` cùng `playbackID`, so vị trí thật với vị trí mong đợi bằng `NodeAudioSync.correction`.

## 3. Độ bền

Theo `plans/do-ben/README.md` mục 5: mở và giải mã ở nền có thời hạn; nhạc lỗi chỉ làm im lớp Âm thanh; không `try!`, `fatalError`, ép mở; không chặn luồng chính hay vòng dựng hình. Thiết bị phát của máy con rớt rồi cắm lại thì phát tiếp (theo cơ chế sẵn có của `AudioLayerPlayer`).

## 4. Test

- Lõi: mã hoá và đọc khoan dung `NodeAudio`; máy con bản cũ bỏ `audio`; lời chào có `audio`; `resync` gửi lại; `NodeAudioSync` (vị trí khi dừng, khi phát, ngưỡng 0,15 giây, công tắc tắt); Danh sách cần có chứa nhạc đúng nhóm; cập nhật tệp mẫu của `node-replay`.
- Mac: test bộ chuyển tiếp (Tập dượt gửi `nil`), máy con không phát khi công tắc tắt.

## 5. Chia PR

Một PR: lõi + Mac (nhỏ, cùng một tính năng). Tài liệu: `docs/giao-thuc-may-con.md`, `CLAUDE.md` của `NodeSync`, `Nodes`, `NodeMode`, dòng tra mới trong `docs/ban-do-ma.md` ("Máy con không phát nhạc nền, nhạc nền lệch máy chủ").

## 6. Giới hạn đã biết

- Hai máy lệch vài chục mili giây: phòng nghe được nhau sẽ vọng. Vì vậy công tắc vẫn mặc định tắt.
- Tiếng Zoom, camera, micro vẫn không sang máy con (hướng C, chưa làm).
- Chưa đo trên hai máy thật.
