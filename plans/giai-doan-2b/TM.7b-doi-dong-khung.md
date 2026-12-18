# TM.7b: Đổi đồng khung

Đặc tả code (Fable 5.2, 2026-12-18). Mẫu đã duyệt: `design/nodes.html` trạng thái `settings-sync` (Phuoc bấm "Duyệt như mẫu" 2026-12-18). Bản này thay câu "trễ 50 ms, bật cho nhóm đó" ở `README.md` mục 4.2: theo mẫu đã duyệt, đây là **một công tắc chung** và trễ **100 ms**.

## 1. Hành vi

- Cài đặt › Máy con, nhóm "Khi có máy con", dòng "Đổi đồng khung", chữ phụ "Mọi màn đổi trang cùng một khung hình; trang lên chậm hơn khoảng 0,1 giây.", hai nấc Tắt, Bật. Mặc định Tắt. Vị trí: ngay sau dòng "Zoom và camera trên máy con", đúng mẫu.
- Tắt: như hiện nay, máy chủ và máy con áp cảnh ngay.
- Bật **và** đang có ít nhất một máy con nối: mỗi cảnh giao cho đầu ra được hẹn mốc `applyAt = bây giờ + 100 ms`. Máy chủ gửi cảnh cho máy con ngay (kèm `applyAt`) và tự hoãn việc đưa cảnh vào đầu ra của chính nó tới đúng mốc đó. Máy con áp cảnh ở mốc đó theo đồng hồ đã ước lượng.
- Bật nhưng không có máy con nào đang nối: máy chủ không hoãn (màn LED không chậm vô ích).
- Bản xem trước của máy chủ **không** hoãn: nó đi theo thao tác của người điều khiển như lúc tập dượt. Lớp phụ đề kính mờ và mốc vị trí video không đổi (phụ đề không phải đổi trang; video đã có `VideoSyncController` khớp vị trí thật).

## 2. Lõi (Linux, có test)

Tệp mới `Packages/TrinhChieuCore/Sources/NodeSync/NodeFrameSync.swift`:

- `NodeFrameSync.delay: TimeInterval = 0.1`, `NodeFrameSync.maxLead: TimeInterval = 0.5`.
- `struct NodeApplySchedule` (thuần, phía máy con): nhận cảnh kèm `applyAt` đã đổi sang đồng hồ đơn điệu của máy con, trả về "áp ngay" hoặc "giữ tới mốc t". Quy tắc:
  1. Không có `applyAt`, đồng hồ chưa có ước lượng tin được (chưa đủ mẫu), mốc đã qua, hoặc mốc xa hơn `maxLead`: áp ngay.
  2. Thứ tự không bao giờ đảo trong một kênh (`NodeChannel`): cảnh tới sau mà phải áp ngay thì mọi cảnh đang giữ của kênh đó bị bỏ (cảnh mới thắng); cảnh tới sau có mốc sớm hơn cảnh đang giữ thì dời về mốc muộn hơn không được, lấy mốc của cảnh mới và bỏ cảnh cũ.
  3. Mỗi kênh giữ nhiều nhất một cảnh chờ (cảnh là giá trị đầy đủ, chỉ cảnh mới nhất có nghĩa).
  4. `resync`, `revoked`, mất máy chủ, đổi `epoch`: bỏ hết cảnh chờ.
- `NodeClient`: cảnh qua cổng (`NodeSceneGate`) rồi mới vào `NodeApplySchedule`; ra hiệu ứng `.present` ngay hoặc đặt hẹn giờ (dùng cơ chế `NodeTimer` sẵn có, thêm một loại hẹn giờ) rồi ra `.present` khi tới mốc. Báo cáo `applied` chỉ tính cảnh đã thật sự áp.
- Phía máy chủ: `NodeHub.publish` (cả `publish(lookScenes:)`) nhận thêm `applyAt: Date? = nil` và đưa vào `NodeSceneEnvelope`. `GET /node/scene` (ảnh chụp cho `resync`) không mang `applyAt`.
- `struct NodeHostFrameSync` (thuần, phía máy chủ): `mutating func schedule(now:enabled:hasNodes:) -> Date?` trả mốc áp hoặc `nil` (áp ngay); mốc không bao giờ lùi so với mốc đã cấp trước đó, để hai lần bấm liền nhau không đảo thứ tự.
- Tương thích ngược: không tăng `proto`. Máy con bản cũ bỏ qua `applyAt` và áp ngay (sớm hơn 100 ms, chấp nhận; ghi vào `docs/giao-thuc-may-con.md`).

Test bắt buộc: bốn quy tắc trên; đồng hồ chưa tin được; mốc quá xa; hai cảnh liền nhau cùng kênh; hai kênh độc lập; kịch bản `node-replay` cũ khớp từng byte (mặc định không có `applyAt`); một kịch bản mới có `applyAt`.

## 3. Máy chủ (Mac)

- `AppSettings.NodeHostSettings.frameSync: Bool` (mặc định `false`, giải mã thiếu khoá thì `false`).
- `AppSceneSink.publishToOutputs`: hỏi một closure `outputDelay: (() -> Date?)?` do `NodeBridge` đặt (trả mốc theo `NodeHostFrameSync`, dùng số máy con đang nối đã biết ở luồng chính, không `await`). Không có mốc: giữ nguyên mã hiện tại. Có mốc: gọi `onOutputs?` ngay kèm mốc (đổi chữ ký thành `(ScenePublication, Date?) -> Void`), còn ba lệnh `engine.setScene` và `onScenes?` chạy sau bằng một `Task` luồng chính ngủ tới mốc. Giữ một bộ đếm thế hệ: cảnh tới sau mà áp ngay (công tắc vừa tắt, máy con cuối vừa rời) thì các tác vụ chờ cũ thành vô hiệu, không ghi đè cảnh mới. `latestOutput` đặt khi cảnh thật sự vào đầu ra.
- Không chặn luồng chính, không đụng vòng dựng hình. Tác vụ chờ bị huỷ khi ứng dụng thoát thì thôi (không cần áp).
- `NodeBridge`: chuyển mốc cho `hub.publish(..., applyAt:)` và `publish(lookScenes:..., applyAt:)`.
- `NodesSettingsTab`: thêm dòng theo mẫu.

## 4. Máy con (Mac)

Không cần mã mới ngoài việc `NodeClient` đã lo hẹn giờ: `NodeModeController` vẫn áp khi nhận `.present`. `NodeSession` đã phục vụ hẹn giờ của `NodeClient`; thêm loại hẹn giờ mới vào chỗ ánh xạ nếu cần.

## 5. Không làm

Hoãn lớp phụ đề kính mờ, hoãn bản xem trước, công tắc theo từng nhóm máy con, chỉnh số trễ trên giao diện.

## 6. Thử tay (Phuoc, hai máy)

1. Tắt công tắc: bấm trang, LED máy chủ lên ngay như cũ.
2. Bật, có máy con nối: quay chậm hai màn đặt cạnh nhau, hai màn đổi trang cùng khung; màn LED chậm khoảng 0,1 giây so với lúc bấm.
3. Bật, rút mạng máy con: sau khi máy con mất liên lạc, LED máy chủ lại lên ngay.
4. Bấm trang liên tục thật nhanh 20 lần: không màn nào hiện trang cũ sau trang mới, trang cuối đúng trên mọi màn.
5. Video nền đang chạy, đổi trang: video không giật, không nhảy vị trí.
