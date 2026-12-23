# TX.1 Chia sẻ hình qua Syphon và đầu ra nền trong suốt (ĐC15, ĐC16)

Fable 5.2 lập, 22/12/2026. Coordinator giao lúc Phuoc ngủ: tự quyết các chi tiết dễ đổi, ghi giả định ở mục 9. Phần cần Phuoc chốt nằm ở mục 10.

Kết luận: dùng lại vòng vẽ bề mặt của camera ảo (`SurfaceLoop`, hàng đợi riêng, không đụng nhịp vẽ màn LED), thêm chế độ "nền trong suốt" ở lõi và ở bộ trộn, rồi phát khung qua phần máy chủ Metal của **Syphon-Framework** (mã nguồn mở, BSD-3) chép vào repo dạng mã nguồn. Tắt sẵn; bật lên mà chưa có app nào nhận thì không vẽ gì.

## 1. Bối cảnh và mục tiêu

- `docs/doi-chieu-tinh-nang.md`: ĐC15 "Đầu ra có kênh trong suốt" (ProPresenter), ĐC16 "Chia sẻ hình cho ứng dụng khác trên cùng máy qua Syphon" (ProPresenter, Resolume, QLab). Cả hai xếp mức thấp; Phuoc 22/12 cho làm tiếp các chức năng còn lại.
- Dùng thật ở Hội Thánh: đưa **lời bài hát nền trong suốt** sang OBS (hoặc phần mềm dựng, Resolume, Millumin, vMix chạy trên máy khác qua Syphon → NDI của OBS) để đè lên camera khi phát trực tuyến hay ghi hình, không phải khoá màu xanh; đưa hình đầu ra sang phần mềm khác cùng máy không qua mã hoá, không tốn băng thông, trễ gần bằng 0.
- Camera ảo (TZ.2) vẫn là đường chính lên Zoom: Zoom không đọc Syphon và không nhận kênh trong suốt. Syphon là đường phụ cho phần mềm sân khấu, phát trực tuyến.

Tiêu chí (đo trên Mac mini M4, máy chạy buổi nhóm):

| Tiêu chí | Ngưỡng |
| --- | --- |
| Bật Chia sẻ hình, chưa app nào nhận | CPU, GPU thêm bằng 0 (không vẽ), LED không rớt khung |
| Một app nhận 1080p 30 khung, LED 4K 60 | LED rớt thêm không quá mức dao động khi tắt (đo 10 phút, cùng tải Zoom như TR.7) |
| App nhận (OBS) thoát, treo hay bị buộc thoát | Hệ thống không đứng, không rớt khung LED; lần nối lại sau tự nhận |
| Không tạo được máy chủ Syphon | Một cảnh báo nhẹ ở màn điều khiển, phần còn lại chạy bình thường |
| Nền trong suốt | Vùng không có chữ, lớp phủ có alpha 0; mép chữ không viền đen (alpha nhân sẵn đúng) |

## 2. Khảo sát mã nguồn mở

| Lựa chọn | Giấy phép, bảo trì | Hợp với Metal, Swift 6 | Kết luận |
| --- | --- | --- | --- |
| **Syphon-Framework** (`Syphon/Syphon-Framework`) | BSD-3; commit gần nhất 21/09/2026, sửa lỗi đều; dùng bởi Resolume, Millumin, QLab, OBS, ProPresenter | Có `SyphonMetalServer` (đóng góp của Millumin): nhận `MTLTexture` + `MTLCommandBuffer` của mình, chép vào IOSurface chung; an toàn đa luồng. Objective-C, gọi được từ Swift; không có `Package.swift` | **Chọn.** Chỉ lấy phần máy chủ Metal (khoảng 16 tệp `.m`/`.c`, không có OpenGL) |
| Tự viết theo giao thức Syphon | Giao thức là chi tiết nội bộ (thư mục máy chủ qua thông báo phân tán, cổng Mach, IOSurface) | Phải bám theo bản cập nhật của họ | Loại: dễ lệch, app khác không thấy |
| Gói Swift của bên thứ ba bọc Syphon | Các bản bọc trên GitHub ít người dùng, chậm cập nhật | Thêm một tầng phụ thuộc | Loại |
| NDI có alpha (NDI SDK) | Đã duyệt có điều kiện ở giai đoạn 3, nhưng SDK mã đóng, cần đăng ký | Hợp, nhưng là việc lớn hơn | Để sau, ghi đề xuất (mục 8) |

Cách đưa vào repo, ba phương án:

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Chép mã nguồn phần máy chủ Metal vào `Packages/Vendor/Syphon` (target ObjC của SwiftPM, chỉ macOS), ghim commit, giữ `License.txt`** (khuyến nghị) | Build cùng CI, không có tệp nhị phân trong repo công khai; đọc soát được; không phải nhúng và ký thêm framework | Phải cập nhật tay khi Syphon ra bản vá (có kịch bản `scripts/cap-nhat-syphon.sh` so commit) |
| B. Dựng `Syphon.framework` từ dự án Xcode của họ, nhúng vào gói app | Đúng cách họ hướng dẫn | Tệp nhị phân hoặc bước dựng riêng ở CI; ký, notarize thêm một framework; khó soát |
| C. Không dùng Syphon, chỉ làm nền trong suốt qua bản ghi ProRes 4444 | Không thêm thư viện | Không đáp ứng ĐC16 |

Syphon **chưa nằm trong** danh sách thư viện ngoài đã duyệt (`docs/kien-truc.md` mục 6): phần liên kết Syphon (PR 3) chỉ code sau khi Phuoc duyệt (mục 10, câu 1).

## 3. Thiết kế

### 3.1 Đường hình

```
ShowController ─ cảnh vai program/broadcast/stage ─► SceneMailbox của vai
                                                     │
            ┌────────────────────────────────────────┤
            ▼                                        ▼
   RenderLoop màn LED (display link, như cũ)   SurfaceLoop "share-1" (hàng đợi riêng, hẹn giờ)
                                                     │ lọc nền theo SharedOutputFill (lõi)
                                                     │ bộ trộn xoá trong suốt khi cần
                                                     ▼
                                          SyphonPublisher (chép IOSurface, hàng đợi lệnh riêng)
                                                     ▼
                                          OBS, Resolume, Millumin… (tiến trình khác)
```

- Mỗi "Hình chia sẻ" là một đầu ra bề mặt (`attachSurfaceOutput`) với `OutputID` riêng (`share-1`, `share-2`), giống camera ảo. Không thêm vai mới vào `OutputTarget` (tệp nguy hiểm): hình chia sẻ lấy cảnh của một vai có sẵn.
- **Chỉ vẽ khi có app nhận:** `SyphonPublisher` hỏi `hasClients` mỗi 0,5 giây ở hàng đợi nền; có thì `setSurfaceOutputActive(true)`, hết thì dừng. Bật công tắc mà không ai nhận thì CPU, GPU bằng 0.
- Khung đứng yên: `SurfaceLoop` đã giao lại cùng một đệm (T1.16); `SyphonPublisher` nhận ra đệm trùng thì không chép lại (app nhận giữ khung cuối của Syphon).
- Syphon chép texture trên **hàng đợi lệnh riêng** của `SyphonPublisher`, không dùng hàng đợi của màn LED hay của `SurfaceLoop`.

### 3.2 Nền trong suốt (ĐC15)

Ba kiểu nền cho mỗi Hình chia sẻ (`SharedOutputFill`):

| Kiểu | Lớp giữ lại | Dùng khi |
| --- | --- | --- |
| Như màn chiếu (`asOutput`) | Mọi lớp | Đưa nguyên hình LED hay hình gửi Zoom sang app khác |
| Bỏ nền (`noBackground`) | Mọi lớp trừ `background` | Giữ Zoom, clip, chữ; bỏ ảnh, video nền |
| Chỉ chữ và lớp phủ (`textAndOverlays`, mặc định khi bật trong suốt) | `slide`, `overlay`, `message` | Lời bài hát, câu Kinh Thánh, tên người, thông báo đè lên camera |

- Lọc ở lõi: `RenderScene.filtered(for: SharedOutputFill)` trong `CoreModel/Render/SharedOutputFill.swift`. Thuần, test trên Linux. Lớp có `key` (vùng của Cảnh đầu ra) lọc theo `kind` như thường. Kiểu khác `asOutput` mà cảnh có `mask` thì giữ `mask` (che có chủ ý).
- Bộ trộn: `LayerCompositor` thêm cờ `transparentClear`. Bật thì màu xoá và màu viền (letterbox) là `RGBA(0,0,0,0)` thay cho đen; cách hoà trộn đã là alpha nhân sẵn (`one`, `oneMinusSourceAlpha`) nên kết quả là BGRA nhân sẵn, đúng quy ước Syphon và OBS.
- Mảng màu đặc nằm trong lớp Trang chiếu (thanh nền sau lời) vẫn giữ: đó là thiết kế của Mẫu trình bày.
- Lớp phủ Core Animation ngoài vòng Metal (phụ đề hiệu ứng) không có trên đầu ra bề mặt, giống camera ảo. Ghi rõ ở bài trợ giúp; đưa phụ đề vào Hình chia sẻ là đề xuất (mục 8).

### 3.3 Giữ màn LED (bộ canh)

`SharedOutputGovernor` (lõi, thuần, `CoreModel/Sharing/`): mỗi giây nhận ``OutputPressure`` (thước đo khung LED rớt dùng chung với luồng gửi Zoom phụ TZ.18 và tách nền TV.5, `OutputPressureMeter`) và trả bậc vẽ `SharedOutputTier`:

1. Bận (`strained`) liền 3 giây khi đủ nhịp: hạ xuống 15 khung mỗi giây, cảnh báo nhẹ "Hệ thống giảm nhịp hình chia sẻ để giữ màn LED".
2. Vẫn bận 10 giây ở 15 khung, hoặc quá tải (`overloaded`) liền 2 giây: tạm dừng (app nhận giữ khung cuối), cảnh báo "Tạm dừng chia sẻ hình để giữ màn LED", nút "Chạy lại" (gọi `reset`).
3. Yên (`normal`) 30 giây liền: nâng một bậc. Nâng xong mà phải hạ lại trong 15 giây là nâng hụt: lần chờ sau gấp đôi, tối đa 10 phút.
Không bao giờ tự bật lại sau khi người dùng tắt; không hạ màn LED.

### 3.4 Độ bền (theo `plans/do-ben/README.md` mục 5)

- Tạo máy chủ Syphon trả `nil` hay ném `NSException`: lớp bọc Objective-C `TCSyphonPublisherShim` bắt `@try/@catch`, trả lỗi; Swift không bao giờ thấy ngoại lệ ObjC. Lỗi thì cảnh báo nhẹ, thử lại sau 5, 15, 60 giây, không ảnh hưởng đầu ra khác.
- App nhận treo hay thoát: Syphon dùng IOSurface và tin nhắn bất đồng bộ, không chờ phía nhận; `publish` chạy trên hàng đợi riêng có thời hạn (bỏ khung nếu lần trước chưa xong).
- Không `try!`, `fatalError`, ép mở. Không chạy gì trên luồng chính ngoài đọc cài đặt.
- Đổi cỡ, nhịp, vai: gỡ rồi gắn lại đầu ra bề mặt ở nền; app nhận thấy máy chủ mới cùng tên.
- Thoát Hệ thống: dừng máy chủ (`stop`) trước khi gỡ đầu ra.

### 3.5 Cài đặt

`SharedOutputSettings` (lõi, Codable khoan dung, giống `RecordingSettings`) lưu trong `AppSettings.sharedOutputs`; trường thiếu thì tắt. Không mang qua `.tccfg` cho tới khi có nhu cầu (là cài đặt của máy).

| Trường | Giá trị | Mặc định |
| --- | --- | --- |
| `enabled` | công tắc chung | tắt |
| `outputs` | tối đa 2 Hình chia sẻ | 1 hình: "Lời trong suốt" |
| `outputs[i].name` | tên hiện ở app nhận, 1 đến 40 ký tự, không trùng | "Lời trong suốt", "Màn LED" |
| `outputs[i].target` | `program`, `broadcast`, `stage` | `program` |
| `outputs[i].fill` | `asOutput`, `noBackground`, `textAndOverlays` | `textAndOverlays` |
| `outputs[i].size` | `hd1080`, `uhd2160`, `sameAsOutput` | `hd1080` |
| `outputs[i].frameRate` | 30, 60 | 30 |

Tên ở app nhận dạng "TrinhChieu – Lời trong suốt" (Syphon tự thêm tên app). `SharedOutputPlanner` (lõi) chuẩn hoá: cắt tên, đặt tên mặc định khi rỗng, bỏ hình thứ ba trở đi, đánh số khi trùng tên, tính `PixelSize` từ `size` và cỡ khung vẽ của vai, ra danh sách `SharedOutputPlan` (`OutputID`, vai, kiểu nền, cỡ, nhịp) cho ứng dụng gắn.

### 3.6 Giao diện (cần mẫu, Phuoc duyệt trước khi code)

Mẫu `design/settings-sharing.html`: mục **Cài đặt › Đầu ra › Chia sẻ hình** (cùng cửa sổ Cài đặt thanh bên đã duyệt 21/12):

- Công tắc "Chia sẻ hình sang app khác (Syphon)" và một dòng giải thích ngắn.
- Mỗi Hình chia sẻ một thẻ: tên, nguồn (Màn LED / Hình gửi Zoom / Màn hình nhắc), kiểu nền (ba nút), cỡ, nhịp; ô xem trước trên nền ô cờ (thấy rõ chỗ trong suốt); đèn trạng thái "Chưa app nào nhận" / "2 app đang nhận" / "Đang giảm nhịp để giữ màn LED".
- Nút "Thêm hình chia sẻ" (tối đa 2), "Gỡ" có hỏi lại khi có app đang nhận.
- Chấm nhỏ trên dải trạng thái màn Trực tiếp khi có app đang nhận (giống chấm camera ảo).
- Kiểm tra trước buổi nhóm: dòng "Chia sẻ hình: 1 app đang nhận" (thông tin) hoặc "Không mở được chia sẻ hình" (cảnh báo).
- Bảng lệnh ⌘K: "Bật/Tắt chia sẻ hình".

## 4. Chia PR

| PR | Nội dung | Máy | Cần |
| --- | --- | --- | --- |
| **PR 1** | Đặc tả này, mẫu giao diện; lõi `SharedOutputFill`, `RenderScene.filtered(for:)`, `SharedOutputSettings`, `SharedOutputPlanner`, `SharedOutputGovernor`, `SharedOutputText`; test; thuật ngữ, bản đồ, CHECKLIST | Linux | Không |
| **PR 2** | Bộ trộn xoá trong suốt (`LayerCompositor.transparentClear`), `attachSurfaceOutput(…, fill:)` áp lọc lõi, test CI macOS: khung trống có alpha 0, mép chữ không có viền đen, cảnh `asOutput` giống hệt trước | CI macOS | Không (không có giao diện, không thư viện mới) |
| PR 3 | `Packages/Vendor/Syphon` (phương án A), `TCSyphonPublisherShim`, `SyphonPublisher`, nối cài đặt, bộ canh, cảnh báo, giao diện theo mẫu, Kiểm tra trước buổi nhóm, ⌘K, bài trợ giúp, kịch bản cập nhật Syphon | Mac | Phuoc duyệt Syphon + mẫu |
| PR 4 | Đo trên Mac mini M4 với OBS nhận 1080p30 và 4K30, Zoom chạy nền; thử tay | Mac mini | PR 3 |

## 5. Test

- Linux: lọc từng kiểu nền với mọi `LayerKind`, lớp có `key`, cảnh trống; giải mã khoan dung (trường lạ, nhịp lạ, quá 2 hình, tên trùng, tên rỗng, tên dài); bộ canh theo kịch bản rớt khung (hạ, dừng, trả, không tự bật lại sau khi tắt).
- CI macOS (PR 2): dựng một cảnh có nền ảnh + chữ ở chế độ `textAndOverlays`, đọc pixel: góc trống alpha 0, giữa chữ alpha 255, mép chữ có `rgb ≤ alpha` (nhân sẵn đúng); `asOutput` so khớp từng byte với đường cũ.
- PR 3: máy chủ Syphon giả không tạo được, ném ngoại lệ; đổi cài đặt liên tục 100 lần không rò bộ nhớ, không còn hẹn giờ.

## 6. Thử tay (PR 3, 8 bước)

1. Cài đặt › Đầu ra › Chia sẻ hình: bật. Kiểm CPU không đổi khi chưa mở OBS.
2. Mở OBS, thêm nguồn "Syphon Client", chọn "TrinhChieu – Lời trong suốt", bật "Allow Transparency".
3. Lên một bài hát có ảnh nền: OBS chỉ thấy lời, nền trong suốt, mép chữ không viền đen.
4. Đặt nguồn camera dưới nguồn Syphon trong OBS: lời đè camera sạch.
5. Đổi kiểu nền sang "Như màn chiếu": OBS thấy đủ hình LED.
6. Buộc thoát OBS khi đang chiếu: LED không giật, Hệ thống không đứng; mở lại OBS tự nhận.
7. Chạy Zoom và video nền 4K trên LED, mở OBS nhận 4K30: xem đèn khung; nếu rớt, thấy cảnh báo giảm nhịp.
8. Tắt công tắc: OBS báo mất nguồn, CPU về như cũ.

## 7. Bản đồ mã và thuật ngữ

- Thuật ngữ mới: **Hình chia sẻ** (`SharedOutput`): một đầu ra bề mặt gửi sang app khác qua Syphon. **Kiểu nền** (`SharedOutputFill`): Như màn chiếu, Bỏ nền, Chỉ chữ và lớp phủ. **Nền trong suốt**: vùng không có nội dung có alpha 0. Không dùng: "Syphon output", "share screen" (trùng nghĩa chia sẻ màn Zoom).
- Mã nhật ký: `output` (giữ chung với camera ảo).
- Dòng tra mới ở `docs/ban-do-ma.md`: "Hình chia sẻ không hiện trong OBS, nền không trong suốt, viền đen quanh chữ".

## 8. Đề xuất liên quan (chưa làm, ghi vào `docs/de-xuat.md`)

| Đề xuất | Tham khảo | Lợi ích | Khuyến nghị |
| --- | --- | --- | --- |
| Ghi hình ProRes 4444 có kênh trong suốt (bản ghi lời riêng để dựng hậu kỳ) | ProPresenter, Resolume | Dựng lại video buổi nhóm với lời sạch, đổi được camera | Nên làm sau PR 3, dùng lại `SharedOutputFill` và `MovieRecorder` |
| Phụ đề hai chiều trên Hình chia sẻ (vẽ phụ đề vào Metal) | ProPresenter | Lời dịch cũng lên OBS | Để sau, cần đưa phụ đề vào vòng Metal |
| NDI có alpha | ProPresenter, vMix | Gửi lời trong suốt sang máy khác qua mạng | Khi có nhu cầu phát trực tuyến từ máy riêng |
| Nhận Syphon làm Nguồn vào (từ Resolume, phần mềm đồ hoạ) | Millumin, OBS | Đưa hình động từ app khác lên LED | Thấp; cần `SyphonMetalClient`, mở rộng `InputFrameHub` |

## 9. Giả định (tự quyết, đổi được)

1. Tối đa 2 Hình chia sẻ (đủ cho "lời trong suốt" + "màn LED"; mỗi hình thêm một lượt vẽ GPU).
2. Mặc định 1080p 30 khung để giữ GPU cho LED 4K trên Mac mini M4 base; chọn được 4K, 60.
3. Kiểu nền mặc định "Chỉ chữ và lớp phủ" vì nhu cầu chính là lời đè camera.
4. Không mang cài đặt qua `.tccfg`, không chạy trên máy con (máy con chưa có nhu cầu).
5. Quy ước alpha: BGRA nhân sẵn. OBS bật "Allow Transparency" hiển thị đúng; app nào cần alpha thẳng thì ghi ở bài trợ giúp (Cần xác nhận khi thử tay với Resolume).
6. Lọc nền làm ở lõi trên cảnh, không làm trong shader, để dễ test và để Cảnh đầu ra mới tự đúng.

## 10. Cần Phuoc chốt

- [x] Duyệt thêm Syphon-Framework (BSD-3) vào danh sách thư viện ngoài, cách đưa vào theo phương án A (chép mã nguồn phần máy chủ Metal): **Phuoc chọn "Duyệt nhúng mã nguồn" 2026-12-23**.
- [x] Duyệt mẫu `design/settings-sharing.html`: **Phuoc chọn "A: Thẻ có xem trước" 2026-12-23**.
- Hội Thánh có dùng OBS hay phần mềm nào nhận Syphon trên Mac mini không, để đo đúng phần mềm thật (Cần xác nhận).

## 11. Lệch đặc tả khi code PR 3 (2026-12-23)

1. Máy chủ Syphon tạo trên luồng chính, không ở nền: `SyphonServerBase` đăng ký thông báo phân tán (`NSDistributedNotificationCenter`) trên vòng chạy của luồng tạo nó, luồng nền không có vòng chạy thì app nhận không thấy máy chủ. Việc tạo chỉ dựng đối tượng, không đọc tệp hay mạng, nên không chặn đáng kể. Lỗi khi tạo được bắt (`@try/@catch` trong `TCSyphonPublisherShim`) và thử lại sau 5, 15, 60 giây.
2. Syphon không cho biết số app đang nhận, chỉ có hay không (`hasClients`). Thẻ hiện "Có app đang nhận" thay cho "2 app" của mẫu.
3. Bộ vẽ Metal của Syphon (`SyphonServerRendererMetal`) nạp thư viện shader từ gói framework; khi liên kết tĩnh trong app thì không có, nên `scripts/cap-nhat-syphon.sh` vá để chỉ tạo khi cần (đường không vẽ thẳng). Hình của Hệ thống là BGRA, không lật, nên luôn đi đường chép thẳng (blit), không cần bộ vẽ.
4. Thêm dòng Kiểm tra trước buổi nhóm: "Không mở được chia sẻ hình" (Nên sửa), "Chia sẻ hình: N hình có app đang nhận" (Biết thôi). Tự cập nhật coi app đang nhận Syphon như camera ảo đang dùng: chờ, không tự cập nhật.
