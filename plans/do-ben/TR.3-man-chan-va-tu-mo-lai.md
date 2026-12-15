# TR.3 Màn chắn: giữ hình trên màn đầu ra khi Hệ thống sập, tự mở lại

**Model:** Opus 5.5 · **Nguồn:** `plans/do-ben/README.md` mục 2, phương án A + C (**Phuoc chọn 2026-12-15**, thẻ "Làm Màn chắn TR.3 ngay") · **Phụ thuộc:** TR.2 (đã xong: `ShowJournal`, `RecoveryDecision`, dải báo khôi phục), TR.4 (nhật ký sự cố) · **Ước lượng:** PR 1 lõi 1 ngày, PR 2 Mac 3 ngày · **Chạy:** PR 1 Linux, PR 2 Mac · **Chia PR:** hai PR; PR 2 được tách 2a (giữ hình) và 2b (tự mở lại, đóng gói) nếu quá lớn. Không thêm thư viện, không đụng tệp nguy hiểm.

Hệ thống sập hoặc bị buộc thoát giữa buổi nhóm: hội chúng vẫn thấy **đúng khung hình cuối** trên màn LED và màn hình nhắc, không thấy màn nền macOS. Trong lúc đó Màn chắn mở lại Hệ thống, TR.2 đưa về đúng trang, hình sống trở lại mà không qua khung đen. Video và tiếng vẫn ngắt vài giây (đã nêu ở README, không thuộc task này).

## 1. Quyết định thiết kế

### 1.1 Tiến trình phụ là gì

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| Dịch vụ XPC trong gói (như Cầu nối Zoom) | Đã có mẫu trong repo | macOS dọn dịch vụ XPC theo ứng dụng chủ: Hệ thống chết thì nó chết theo. Loại |
| Tác vụ nền đăng ký với macOS (`SMAppService`) | macOS tự giữ sống | Hiện trong "Mục đăng nhập" của Cài đặt hệ thống, cần người dùng cho phép, người dùng tắt được; bản thử và bản thật giẫm nhau |
| **Ứng dụng phụ rất nhỏ `TrinhChieuCurtain.app` nằm trong `Contents/Helpers/`, không hiện ở Dock, Hệ thống mở nó qua `NSWorkspace`** | Sống độc lập với Hệ thống, không đăng ký gì với macOS, ký và notarize chung một lượt | Tự lo kênh nói chuyện (mục 1.2) |

**Chọn phương án ba.** Mã gói `$(TC_APP_BUNDLE_ID).Curtain`, ký cùng danh tính với ứng dụng, Hardened Runtime, không cần quyền (entitlement) nào. Không đưa mã nhóm Apple vào repo.

### 1.2 Đưa khung hình sang tiến trình phụ

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| Chung `IOSurface` qua XPC | Không chép byte nào | Cần tên dịch vụ đăng ký với launchd, tức quay lại `SMAppService`; hoặc mã Mach mức thấp trong chính tiến trình phải "gần như không có mã" |
| Màn chắn tự chụp màn (ScreenCaptureKit) | Hệ thống không phải làm gì | Cần quyền Ghi màn hình, tốn WindowServer đúng chỗ TR.7 đang nghẽn |
| Ghi ảnh ra đĩa mỗi lần đổi cảnh | Đơn giản | Nén 4K chậm, ghi đĩa liên tục khi có video, hình (có lời bài hát) nằm lại trên đĩa |
| **Vùng nhớ chung POSIX (`shm_open`) hai ngăn cho mỗi đầu ra, báo qua ổ cắm Unix** | Chỉ dùng POSIX, thử được bằng test thường; hình chỉ nằm trong RAM; ổ cắm đóng là biết ngay Hệ thống chết, kể cả `kill -9` | Mỗi lần chụp chép 33 MB (4K) ở mỗi bên; tốn RAM 2 × cỡ khung cho mỗi đầu ra (LED 4K: 66 MB) |

**Chọn phương án bốn.** Cái giá chép được chặn bằng nhịp chụp (mục 1.3) và đo ở tiêu chí 4.

- **Hai ngăn, không khoá, không đầu mục trong vùng nhớ:** Hệ thống ghi vào ngăn đang không được công bố, ghi xong mới gửi `frame` nêu số ngăn. Màn chắn chỉ đọc ngăn được công bố sau cùng. Hệ thống chết giữa lúc ghi thì ngăn đã công bố còn nguyên, không bao giờ hiện khung rách.
- **Ổ cắm Unix** trong thư mục tạm riêng của người dùng (`FileManager.temporaryDirectory`, quyền thư mục 0700), tên `tc-curtain-<8 ký tự băm của mã gói>.sock`. Đường dẫn quá 100 byte thì tắt Màn chắn và báo một cảnh báo nhẹ, không cố.
- **Một Màn chắn sống xuyên qua lần mở lại:** bản Hệ thống mới nối vào đúng Màn chắn đang giữ hình, nên không có lúc hai Màn chắn trao tay nhau.

### 1.3 Khi nào chụp khung

| Tình huống | Chụp |
| --- | --- |
| Cảnh đứng yên (`FramePacer` đã xác nhận khung đứng yên lên màn) | Một lần cho mỗi lần đổi cảnh |
| Đang hoà tan, có video, Nguồn vào chạy | Tối đa 5 lần mỗi giây (`CurtainCapturePacer.animatedInterval` = 0,2 giây) |
| Lần chụp trước chưa chép xong | Bỏ lần này, không xếp hàng |

Hệ thống sập giữa video thì hình giữ lại cũ hơn khung cuối nhiều nhất 0,2 giây: mắt thấy là hình đứng lại. Phương án chụp mọi khung (60 lần mỗi giây): ưu là đúng tuyệt đối khung cuối, khuyết là chép 4 GB mỗi giây đúng lúc máy đang gánh Zoom; không chọn.

Cách lấy hình trong `RenderLoop`: ở nhịp có chụp, gọi `compositor.encode` thêm một lần cùng `time` vào một texture chụp (`.shared`, cùng cỡ và định dạng với drawable), rồi ở `completedHandler` (luồng nền) chép byte sang ngăn. Không đổi `framebufferOnly` của lớp đầu ra, không thêm khoá vào vòng dựng hình (chỉ một lần đọc cờ nguyên tử mỗi nhịp). Thread code đọc `LayerCompositor.encode` trước: nếu gọi hai lần trong một nhịp không cho cùng hình (trạng thái hoà tan, khung video bị lấy mất) thì ở riêng nhịp có chụp dựng vào texture trung gian một lần rồi chép sang cả drawable và texture chụp; ghi cách đã dùng vào mô tả PR.

**Lớp phủ Core Animation ngoài vòng Metal (phụ đề hiệu ứng) cố ý không có trong hình giữ:** sau khi sập, TR.2 đưa phụ đề về trống và phiên dịch về tắt, nên hình giữ không có phụ đề là khớp với trạng thái sẽ trở lại. Quy tắc "Xem trước = LED" không bị đụng: Màn chắn không phải bản xem trước.

### 1.4 Cửa sổ của Màn chắn

- Mỗi đầu ra màn hình (`attachDisplayOutput`: LED, màn hình nhắc) một cửa sổ không viền phủ kín màn đó, mức `.screenSaver` trừ 1, tức **luôn nằm ngay dưới cửa sổ đầu ra** suốt lúc Hệ thống sống. Hệ thống chết, cửa sổ đầu ra biến mất, hình giữ đã ở sẵn đó: không có khung nào lộ màn nền. Cửa sổ bị che kín nên WindowServer không ghép nó, chi phí lúc thường gần bằng 0.
- Cửa sổ bỏ qua chuột, không nhận phím, không vào Mission Control. Nội dung là một `IOSurface` riêng của Màn chắn, sRGB, BGRA 8 bit như lớp đầu ra; mỗi lần nhận `frame` thì chép ngăn được công bố vào đó.
- Gắn theo **định danh màn** (UUID màn như `OutputRouter`), không theo thứ tự. Đang giữ hình mà màn bị rút: đóng cửa sổ của màn đó; cắm lại: mở lại đúng hình (quy tắc 0b). Không bao giờ đưa hình giữ sang màn khác.
- Cửa sổ phát (TZ.1), camera ảo, hình gửi Zoom: **không** có Màn chắn (không phải màn hình thật).
- Đang giữ hình thì Màn chắn giữ cho màn không ngủ.

### 1.5 Tự mở lại và giới hạn 3 lần

`CurtainRelaunchPolicy` (kiểu giá trị, không đồng hồ thật, PR 1):

| Sự kiện | Việc làm |
| --- | --- |
| Hệ thống gửi `bye` (⌘Q, cập nhật Sparkle, `scripts/cai-app.sh`, đăng xuất) | Đóng mọi cửa sổ, Màn chắn thoát. **Không mở lại** |
| Ổ cắm đóng mà không có `bye` | Giữ hình, mở lại Hệ thống **ngay** (lần 1) |
| Hệ thống mới nối vào (`hello`) rồi sống đủ `crashLoopWindow` (60 giây, lấy từ `ShowJournal.crashLoopWindow`, gửi trong `hello`) | Bộ đếm về 0 |
| Hệ thống chết lại trong 60 giây sau khi nối, hoặc sau 20 giây không thấy `hello` | Tính một lần hỏng; mở lại lần 2 sau 1 giây, lần 3 sau 3 giây |
| Lần thứ 3 cũng hỏng | **Thôi không mở nữa**, vẫn giữ hình, hiện hộp thoại ở mục 1.6 |
| macOS đang tắt máy, đăng xuất (`NSWorkspace.willPowerOffNotification`) | Không mở lại, thoát |
| Không tìm thấy gói ứng dụng (đang cài bản mới) | Không mở lại, thoát |
| Màn chắn chạy mà 30 giây chưa từng có Hệ thống nào nối vào | Thoát (không để mồ côi) |

- Màn chắn chỉ mở **gói ứng dụng đang chứa chính nó** (suy từ đường dẫn của nó), không nhận đường dẫn qua ổ cắm. Mở bằng `NSWorkspace.openApplication`, đưa lên trước để người trực bấm được ngay, kèm tham số `-TCRelaunchedByCurtain 1`.
- **Khớp với chế độ an toàn của TR.2:** lần mở lại thứ 2 trong 60 giây thì `loadForRecovery` tự trả `safeMode`: Hệ thống mở trống, đầu ra đen, người trực quyết. Màn chắn không biết và không cần biết điều đó; nó chỉ đếm. Hệ thống ở chế độ an toàn mà vẫn chết tiếp là lỗi ngay lúc khởi động: lần 3 rồi dừng.
- **Treo (không sập) thì Màn chắn không làm gì:** vòng dựng hình chạy luồng riêng nên đầu ra vẫn sống, giết Hệ thống lúc đó còn tệ hơn. Người trực Buộc thoát thì đi đường "ổ cắm đóng" như trên.

### 1.6 Thứ người trực thấy

- Lúc thường: không gì cả. Sau lần mở lại: dải báo khôi phục của TR.2, câu chữ thêm "Hệ thống đã tự mở lại." khi có tham số `-TCRelaunchedByCurtain`. Nhật ký sự cố ghi `uncleanExit` như hiện nay.
- Khi thôi không mở nữa: một hộp thoại chuẩn của macOS (`NSAlert`, như hộp "Thoát?" đang có, không phải giao diện mới) trên màn điều khiển: "Hệ thống đã dừng đột ngột và không tự mở lại được. Màn đầu ra đang giữ hình cuối." Nút "Mở lại Hệ thống" (mặc định; bộ đếm về 0, thử một lần) và "Bỏ hình đang giữ" (đóng cửa sổ, Màn chắn thoát).
- Cài đặt, trang Đầu ra: một công tắc "Giữ hình và tự mở lại khi Hệ thống dừng đột ngột", mặc định bật, dùng hàng công tắc sẵn có ở `docs/ui-rules.md`. Đây là đường lùi nếu Màn chắn trục trặc giữa sự kiện. Khoá tuỳ chọn trong `AppSettings`, không cần chuyển đổi tệp.
- Màn chắn **tắt sẵn** ở bản Debug (dừng trong Xcode không được tự mở lại; bật bằng `TC_CURTAIN=1`) và khi chạy dưới XCTest.

### 1.7 Không khung đen lúc trở lại

Lần mở có tham số `-TCRelaunchedByCurtain`: `RenderEngine.attachDisplayOutput` nhận thêm tuỳ chọn hoãn hiện cửa sổ đầu ra tới khi **khung đứng yên đầu tiên** của cảnh khôi phục đã lên (`FramePacer` xác nhận), tối đa 2 giây rồi hiện dù thế nào. Trong lúc đó hình giữ vẫn ở trên màn. Chế độ an toàn không hoãn (đầu ra đen là chủ ý của TR.2).

## 2. PR 1 (Linux): lõi `CurtainKit`

Target mới `CurtainKit` trong `Packages/TrinhChieuCore` (chỉ Foundation, không phụ thuộc target nào, để tiến trình phụ không kéo theo `CoreModel`).

```swift
public enum CurtainMessage: Sendable, Equatable, Codable {       // mỗi tin một dòng JSON, tối đa 4 KB
    case hello(protocolVersion: Int, appBuild: String, pid: Int32, crashLoopWindow: Double)
    case outputs([CurtainOutput])        // toàn bộ danh sách hiện tại; đầu ra vắng trong danh sách thì đóng cửa sổ
    case frame(outputID: String, slot: Int, sequence: UInt64)
    case bye
    case ready(protocolVersion: Int, helperBuild: String)         // Màn chắn trả lời hello
}
public struct CurtainOutput: Sendable, Equatable, Codable {
    public var id: String, displayUUID: String, width: Int, height: Int, bytesPerRow: Int, shmName: String
    public var isValid: Bool             // 1...8192 mỗi chiều, bytesPerRow >= width * 4, tên shm tối đa 31 byte
}
public struct CurtainLineDecoder { public mutating func feed(_ bytes: [UInt8]) -> [CurtainMessage] }
public struct CurtainRelaunchPolicy { public mutating func handle(_ event: Event, now: TimeInterval) -> [Action] }
public struct CurtainCapturePacer { public mutating func shouldCapture(settled: Bool, busy: Bool, now: TimeInterval) -> Bool }
public struct CurtainSlots { public mutating func nextSlot() -> Int; public mutating func publish(_ slot: Int) }
```

- `Event`: `appConnected`, `appSaidBye`, `connectionLost`, `tick`, `powerOff`, `bundleMissing`, `userChoseReopen`, `userChoseDismiss`. `Action`: `relaunch(after:)`, `hold`, `showGiveUpAlert`, `closeWindowsAndExit`.
- Giải mã khoan dung: dòng hỏng, quá 4 KB, JSON đúng mà sai kiểu, `CurtainOutput` không hợp lệ, phiên bản giao thức lạ: bỏ tin đó, không ném, không sập. Lỗi trong Hệ thống không được kéo sập Màn chắn.
- Phiên bản giao thức lệch (sau khi cập nhật): Hệ thống gửi `bye` cho Màn chắn cũ rồi mở Màn chắn của gói mới.

Test:

- Khứ hồi mọi `CurtainMessage`; bộ biến thể hỏng của `CorruptCorpus` và cắt cụt ở mọi vị trí byte đưa vào `CurtainLineDecoder`: không sập, chỉ ra tin hợp lệ.
- `CurtainRelaunchPolicy`: bảng tình huống của mục 1.5 (từng dòng một test); biên 59 và 60 giây, 19 và 20 giây; thử ngẫu nhiên 20 hạt giống × 10.000 sự kiện với bất biến: không bao giờ quá 3 `relaunch` mà giữa chúng không có một quãng sống đủ 60 giây; sau `appSaidBye`, `powerOff`, `bundleMissing` không còn `relaunch`; mọi chuỗi kết thúc ở `hold` hoặc `closeWindowsAndExit`.
- `CurtainCapturePacer`: cảnh đứng yên chụp đúng một lần mỗi lần đổi; đang chạy không quá 5 lần mỗi giây; `busy` thì bỏ.
- `CurtainSlots`: ngăn công bố không bao giờ là ngăn đang ghi; một luồng ghi, một luồng đọc trên vùng nhớ thường, sạch dưới Thread Sanitizer, bên đọc luôn thấy khung nguyên vẹn (mỗi khung tô một giá trị, kiểm cả vùng).
- Không đặt ngưỡng thời gian tường trong test chức năng.

Tiêu chí PR 1: test xanh ở `core` và `tsan`; `scripts/check.sh --quick` tăng không quá 10 giây; `docs/thuat-ngu.md` (tệp nguy hiểm, chỉ thêm dòng) "Màn chắn | `Curtain`, `CurtainKit`"; `plans/CHECKLIST.md`; `.changes/tr3-man-chan-loi.md` (`patch`).

## 3. PR 2 (Mac): tiến trình phụ và ghép vào ứng dụng

- **Target `TrinhChieuCurtain`** trong `App/project.yml` (ứng dụng, `LSUIElement`, nhúng vào `Contents/Helpers`, ký cùng ứng dụng), nguồn ở `Extensions/Curtain/`, chỉ liên kết `CurtainKit` và AppKit. Mục tiêu dưới 400 dòng: ổ cắm, vùng nhớ, cửa sổ, `CurtainRelaunchPolicy`, hộp thoại. Không `try!`, không ép mở; mọi lỗi (không mở được vùng nhớ, cỡ lệch, màn vắng) là bỏ qua đầu ra đó.
- **`RenderEngine`:** `setFrameTap(_:for:)` cho đầu ra màn hình theo mục 1.3; tuỳ chọn hoãn hiện ở mục 1.7. Đầu ra không gắn bộ chụp thì đường vẽ không đổi một lệnh nào.
- **`CurtainClient`** (`App/TrinhChieu/Outputs/`): mở Màn chắn nếu chưa nối được, `hello`, gửi `outputs` mỗi khi `OutputRouter` gắn, gỡ, đổi cỡ (vùng nhớ mới, tên mới, bỏ tên cũ), chép khung và gửi `frame`. Mọi việc ở hàng đợi nền, ổ cắm không chặn: bộ đệm đầy thì bỏ tin `frame`. Màn chắn chết khi Hệ thống đang sống: mở lại theo lịch 1, 2, 5 giây, quá 3 lần thì một cảnh báo nhẹ ở `WarningCenter` ("Màn chắn không chạy: nếu Hệ thống dừng đột ngột, màn đầu ra sẽ không giữ được hình"), buổi nhóm chạy như thường.
- **Thoát sạch:** `AppEnvironment.shutdown()` gửi `bye` sau `markCleanExit`. `scripts/cai-app.sh` đã thoát bằng lệnh quit nên không cần đổi; thêm một dòng dừng `TrinhChieuCurtain` còn sót cho chắc.
- **Phát hành:** `scripts/phat-hanh.sh` kiểm chữ ký tiến trình phụ (cùng danh tính, Hardened Runtime) trước khi notarize; `docs/phat-hanh.md` và `docs/kien-truc.md` (mục tiến trình, bản đồ module) ghi thêm Màn chắn; `docs/bao-mat-repo-cong-khai.md` không đổi (không có khoá hay mã nhóm mới).
- **Riêng tư:** hình giữ chỉ nằm trong RAM (vùng nhớ chung và `IOSurface`), không ghi ra đĩa, không vào gói chẩn đoán.

### Danh sách thử tay trên Mac (bản Release đã ký, có màn LED và màn hình nhắc)

1. Chiếu trang 3 một bài hát trên nền ảnh. `kill -9` Hệ thống. Màn LED và màn hình nhắc **không lộ màn nền, không chớp đen**; Hệ thống tự mở, đúng trang 3, có dải báo "đã tự mở lại". Bấm sang trang 4: lên hình bình thường.
2. Lặp lại với video nền đang chạy: hình đứng lại ở một khung của video, rồi video chạy lại từ đầu vòng; quay màn LED bằng điện thoại để soi không có khung đen hay màn nền.
3. Thoát bằng ⌘Q khi đang chiếu: màn về màn nền như trước nay, Hệ thống **không** tự mở lại, không còn tiến trình `TrinhChieuCurtain`.
4. `kill -9` hai lần cách nhau dưới một phút: lần mở thứ hai vào chế độ an toàn. Giết thêm hai lần nữa: Hệ thống thôi không mở, hộp thoại hiện trên màn điều khiển, màn LED vẫn giữ hình; thử cả hai nút.
5. Đang giữ hình (đổi tên tạm gói ứng dụng để nó không mở lại được), rút dây HDMI màn LED rồi cắm lại: hình giữ trở lại đúng màn LED, không nhảy sang màn điều khiển.
6. Buộc thoát bằng ⌥⌘Esc: như bước 1.
7. `kill -9` tiến trình `TrinhChieuCurtain` khi đang chiếu: đầu ra không khựng, Màn chắn tự chạy lại; giết Hệ thống ngay sau đó vẫn giữ được hình.
8. Tắt công tắc trong Cài đặt rồi `kill -9`: màn lộ màn nền, không tự mở lại (hành vi cũ).
9. Cài bản mới bằng `scripts/cai-app.sh` và bằng tự cập nhật khi đang mở: không có lần tự mở lại thừa nào.
10. Video nền 4K chạy 30 phút: ghi khung rớt mỗi phút, CPU của Hệ thống và của Màn chắn, RAM của Màn chắn, có và không có Màn chắn.

## 4. Tiêu chí nghiệm thu

1. Mười bước thử tay đạt trên MacBook; bước 1, 2, 4 lặp lại trên Mac mini M4 ở đợt hội trường.
2. Từ lúc `kill -9` tới lúc trang đúng sống lại trên LED: **dưới 5 giây** (README), ghi số đo. Vượt thì liệt kê việc chặn khởi động và dời nó ra sau lần dựng đầu, như TR.2.
3. So ảnh chụp màn LED ngay trước và ngay sau khi giết (cảnh đứng yên): giống nhau từng điểm ảnh.
4. Chi phí, đo ở bước 10: khung rớt mỗi phút không xấu hơn lúc tắt Màn chắn quá 1; CPU Hệ thống cộng Màn chắn tăng không quá 2 điểm phần trăm khi có video, không quá 0,1 điểm khi cảnh đứng yên (giữ ngân sách T1.16); RAM Màn chắn không quá 40 MB cộng 3 lần cỡ khung của các đầu ra. Vượt thì giảm nhịp chụp khi có video (2 lần mỗi giây) trước khi tính cách khác.
5. `scripts/lint-do-ben.sh` sạch cho cả `Extensions/Curtain/`; bản phát hành notarize qua với tiến trình phụ bên trong.
6. `plans/CHECKLIST.md`, `.changes/tr3-man-chan.md` (`minor`), bài trợ giúp ngắn "Khi Hệ thống dừng đột ngột" trong `App/Resources/Help/`.

## 5. Quy tắc độ bền (README mục 5) áp vào task này

- Màn chắn hỏng không được làm hỏng buổi nhóm: mọi đường từ Hệ thống sang Màn chắn không chặn, có bỏ tin; Màn chắn vắng thì chỉ có một cảnh báo nhẹ.
- Hệ thống hỏng không được làm hỏng Màn chắn: mọi dữ liệu từ ổ cắm và vùng nhớ đều được kiểm biên trước khi dùng.
- Không thêm trường nào vào `ShowState`, không thêm `ShowCommand`: bộ thử lệnh và Sổ trạng thái không đổi.

## 6. Không làm trong task này

Giữ video và tiếng chạy tiếp qua lúc sập (phương án B, giai đoạn 8); tự giết và mở lại khi Hệ thống treo; Màn chắn cho Cửa sổ phát, camera ảo, hình gửi Zoom; tự nối lại phòng Zoom và phiên dịch sau khi mở lại (TR.2 đã chốt: người trực bật lại); giữ hình cuối thay cho màn đen khi vào chế độ an toàn (ghi ở `docs/de-xuat.md` nếu buổi nhóm thật cho thấy cần); giao diện xem trạng thái Màn chắn.
