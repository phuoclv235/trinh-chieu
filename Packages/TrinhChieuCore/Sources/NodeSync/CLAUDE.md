# NodeSync: máy con trình chiếu đồng bộ, phần không đụng mạng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** chưa ghi nhật ký (thuần, không đụng mạng); tầng ứng dụng sẽ dùng mã mới `node` từ TM.5.

## Việc

Lõi của máy con (giai đoạn 2b, `plans/giai-doan-2b/README.md`): máy Mac khác trong mạng nội bộ nhận cảnh từ máy chủ qua HTTP + SSE (`/node/…` trên `LocalWebServer`) rồi tự dựng hình. TM.1 có: kiểu giao thức và cách mã hoá chung (ngày là mili giây, JSON một dòng), ước lượng độ lệch đồng hồ kiểu NTP (`ClockEstimator`), cổng nhận cảnh phía máy con (`NodeSceneGate`: thứ tự theo `epoch` và `revision`, cảnh hỏng, thay lớp thiếu media bằng lớp cùng khe của cảnh đang vẽ, liệt kê nguồn vào máy con không có), nhịp nối lại và ngưỡng sức khoẻ đường nối. Bộ đọc SSE phía khách nằm ở `LocalWeb` (`SSEParser`). TM.2 đến TM.4 thêm phía máy chủ (`NodeRegistry`, `NodeHub`, `NodeRouter`), media và `NodeClient`.

Viết theo lối "không đụng mạng" như `ControlWeb` (nhưng không dùng `ControlWeb`): mọi kiểu là giá trị `Sendable`, đồng hồ truyền vào, không tự đọc `Date()`. Độ bền: không ném lỗi ở đường nhận dữ liệu, tin hỏng thì bỏ và đếm; mọi mảng, cửa sổ có trần; máy con không bao giờ đen vì tin hỏng hay thiếu media.

## Kiểu chính

`NodeProtocolVersion`, `NodeCoding`, `NodeEventName`, `NodeID`, `NodeDisplay`, `NodeAppInfo`, `NodeAssignment`, `NodeHello`, `NodeSceneEnvelope`, `NodeSceneHeader`, `NodeReport`, `NodeClockReport`, `NodeHealthReport`, `ClockSample`, `ClockEstimator`, `ClockEstimate`, `NodeSceneGate`, `NodeSceneDecision`, `NodePresentedScene`, `NodeLayerSlot`, `NodeReconnectPolicy`, `NodeLinkHealth`

## Tệp nguy hiểm

`NodeProtocol.swift`, `NodeReport.swift`: tên sự kiện và tên trường JSON là hợp đồng giữa máy chủ và máy con (hai máy có thể khác bản). Đổi thì tăng `NodeProtocolVersion.current` và sửa tài liệu giao thức máy con (TM.2 lập tệp giao-thuc-may-con.md trong docs).

## Test

`Packages/TrinhChieuCore/Tests/NodeSyncTests/` (giao thức, đồng hồ có nhiễu hạt giống cố định, cổng cảnh kể cả xáo thứ tự 200 cảnh, nối lại); bộ đọc SSE ở `Packages/TrinhChieuCore/Tests/LocalWebTests/SSEParserTests.swift`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `ClockEstimator.swift` | `ClockSample`, `ClockEstimate`, `ClockEstimator`: ước lượng độ lệch giữa giờ máy chủ và đồng hồ đơn điệu của máy con (mục 4.3): 16 mẫu gần nhất, lọc khứ hồi không quá 1,5 lần mẫu nhanh nhất, trung vị; nhảy quá 50 ms cần ba mẫu liên tiếp; nhịp đo 50 ms rồi 2 giây; đổi qua lại hai đồng hồ |
| `NodeProtocol.swift` | `NodeProtocolVersion`, `NodeCoding`, `NodeEventName`, `NodeID`, `NodeDisplay`, `NodeAppInfo`, `NodeAssignment`, `NodeHello`, `NodeSceneEnvelope`, `NodeSceneHeader`: phiên bản giao thức, mã hoá JSON chung (ngày mili giây, một dòng), tên sự kiện SSE, các tin `hello`, `assign` (giải mã khoan dung), `scene` (`applyAt` tuỳ chọn) và phần đầu của nó |
| `NodeReconnectPolicy.swift` | `NodeReconnectPolicy`, `NodeLinkHealth`: nhịp thử nối lại 0,5, 1, 2, 4 rồi 5 giây mãi; chấm sức khoẻ đường nối (xanh dưới 3 giây, vàng tới 10 giây, đỏ) |
| `NodeReport.swift` | `NodeClockReport`, `NodeHealthReport`, `NodeReport`: báo cáo máy con gửi máy chủ (`POST /node/report`): cảnh đã áp theo Đầu ra đích (đối tượng khoá chuỗi), media, phông, nguồn vào còn thiếu, đồng hồ, khung hình; mỗi mảng tối đa 200 mục kèm `truncated` |
| `NodeSceneGate.swift` | `NodePresentedScene`, `NodeSceneDecision`, `NodeLayerSlot`, `NodeSceneGate`: cổng nhận cảnh phía máy con (mục 4.2): `epoch`, `revision`, tin hỏng, Đầu ra đích không gán, thay lớp thiếu media theo khe `key ?? kind`, dựng lại khi media tới (không lùi), dựng `NodeReport` |

<!-- /ban-do:tep -->
