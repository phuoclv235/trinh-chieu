# TM.11 Máy dự phòng nóng (ĐC12)

**Model:** đặc tả Fable 5.2; code Opus 5.5 · **Nguồn:** Phuoc 2026-12-22 07:02 giờ VN "Nhóm làm việc trước" (trả lời thẻ "Nhóm việc làm trước", coordinator hiểu là theo khuyến nghị: Máy dự phòng nóng; chưa phải lời Phuoc xác nhận tên nhóm); đề xuất ĐC12 ở `docs/doi-chieu-tinh-nang.md` · **Đọc trước:** [README.md](README.md) (máy con, mục 3, 4, 6), `docs/giao-thuc-may-con.md`, `plans/do-ben/README.md` mục 5, `Packages/TrinhChieuCore/Sources/NodeSync/CLAUDE.md`, `Packages/TrinhChieuCore/Sources/CoreModel/Show/ShowSnapshot.swift` · **Ước lượng:** lõi Linux 6 ngày, Mac 8 ngày, mẫu 1 ngày · **Trạng thái:** đặc tả chờ Phuoc chọn phương án (mục 2) và trả lời mục 13; lõi Linux PR 1 làm ngay theo phương án B, phần Mac chờ mẫu TM.11m được duyệt

Không thêm thư viện ngoài. Không sửa `ShowState.swift`, `ShowCommand.swift`, `RenderScene.swift`, `CoreModel/Document/*`. `ShowJournal.swift` (tệp nguy hiểm) chỉ được gọi, không đổi định dạng trên đĩa. `docs/thuat-ngu.md` chỉ thêm dòng (mục 10).

## 1. Việc cần giải

Hôm nay cả buổi nhóm đứng trên một máy Mac mini. Đã có ba lớp bảo vệ trong máy đó: cô lập lỗi từng lớp, Màn chắn giữ khung cuối khi Hệ thống sập, sổ `ShowJournal` để mở lại đúng chỗ. Chưa có gì cho trường hợp **cả máy hỏng**: mất điện, treo hệ điều hành, hỏng cổng hình, Hệ thống đứng lâu (ngày 11/12 đã đứng 39,6 giây giữa buổi).

**Máy dự phòng** là máy Mac thứ hai ngồi cạnh máy chính, luôn có sẵn ba thứ: cùng thư viện, cùng trạng thái buổi nhóm, cùng hình đang chiếu ở cổng ra của nó. Máy chính hỏng thì người trực sang máy dự phòng, bấm một phím và chạy tiếp từ đúng trang đang chiếu.

**Làm ở TM.11:** đánh dấu một máy con làm máy dự phòng; sao chép liên tục thư viện, trạng thái, cài đặt; phát hiện máy chính mất hoặc đứng; nhận quyền điều khiển bằng một phím (tuỳ chọn tự nhận); các máy con khác tự theo máy mới; máy chính quay lại không giành giật; chuyển quyền có chủ ý để diễn tập.

**Không làm ở TM.11:** tự chuyển dây hình, dây tiếng (đó là thiết bị, mục 7); hai máy cùng điều khiển một lúc; dự phòng qua Internet; hơn một máy dự phòng.

## 2. Ba phương án

| | A. Dự phòng ấm, mở tay | B. Dự phòng nóng, một phím (**khuyến nghị**) | C. Hai máy chạy song song |
| --- | --- | --- | --- |
| Cách chạy | Máy thứ hai chỉ nhận bản sao thư viện và trạng thái. Khi cần, người trực tự mở Hệ thống ở chế độ đầy đủ và bấm "Khôi phục" | Máy thứ hai là máy con đang chiếu cùng hình, kèm bản sao thư viện, trạng thái, cài đặt. Mất máy chính thì hiện bảng "Nhận điều khiển", bấm ⏎ là chạy tiếp | Mọi lệnh bấm được gửi cho cả hai máy, hai máy tự chạy độc lập (kiểu QLab main và backup, ProPresenter Network Link) |
| Thời gian tới khi điều khiển lại | 20 đến 40 giây (mở ứng dụng, mở thư viện, hỏi khôi phục) | Mục tiêu dưới 8 giây từ lúc bấm; hình ở cổng ra máy dự phòng không đen lúc nào | Gần như 0 |
| Hình trên LED lúc chuyển | Cổng máy dự phòng chưa có hình cho tới khi mở xong | Cổng máy dự phòng luôn có đúng hình đang chiếu | Luôn có |
| Máy con khác | Phải ghép lại | Tự theo máy mới | Phải chọn theo máy nào |
| Rủi ro | Chậm, nhiều thao tác đúng lúc căng nhất | Hai máy cùng tưởng mình là máy chủ khi đứt mạng giữa chúng (đã có luật ở mục 5.4) | Hai máy trôi lệch nhau (hẹn giờ, video, sửa bài giữa buổi); Zoom, Wing, phiên dịch không nhân đôi được; tốn gấp đôi API |
| Công | Khoảng 5 ngày | Khoảng 15 ngày | Trên 20 ngày, đụng `ShowCommand` (tệp nguy hiểm) |
| Dùng lại mã đã có | Ít | Nhiều nhất: máy con (`NodeSync`), `ShowSnapshot` và đường khôi phục sau crash, Màn chắn, Kiểm tra trước buổi nhóm | Ít |

**Khuyến nghị B.** A rẻ nhưng không đáng tên "nóng": lúc sự cố người trực phải làm bốn năm bước. C nhanh nhất trên giấy nhưng mô hình "một nguồn sự thật" của Hệ thống (một `ShowController`, cảnh gửi đi là giá trị đầy đủ) không hợp với hai máy tự chạy, và những thứ gắn với một máy (Zoom, Wing, phiên dịch) không nhân đôi được. B đặt máy dự phòng làm một máy con đặc biệt nên gần hết phần khó đã có và đã test.

Khuyết điểm của B cần nói thẳng: (1) nhận quyền mất vài giây, trong lúc đó video đứng ở khung cuối rồi chạy tiếp đúng vị trí, nhạc nền ngắt rồi vào lại; (2) phần mềm không chuyển được dây: muốn LED lấy hình từ máy dự phòng thì cần đường hình thứ hai (mục 7); (3) máy dự phòng phải là Mac Apple Silicon cùng bản Hệ thống.

Tham khảo: ProPresenter Network Link (các máy cùng mạng bấm cue theo nhau, mỗi máy phải soạn sẵn cùng nội dung; [tài liệu](https://support.renewedvision.com/hc/en-us/articles/4412193892627-Network-Link)); QLab (cộng đồng dựng main và backup cùng nhận lệnh GO, chuyển tiếng hình bằng bộ chuyển ngoài; [thảo luận](https://groups.google.com/g/qlab/c/oKHcw1e7BCA)); Millumin (ĐC12 ở `docs/doi-chieu-tinh-nang.md`). Cả ba đều để việc chuyển tín hiệu cho thiết bị ngoài. Điểm B hơn: thư viện tự sao chép, không phải soạn hai nơi. Chi tiết của ba sản phẩm này tôi mới đọc ở mức tài liệu công khai, chưa thử.

## 3. Mô hình

```
MÁY CHÍNH (máy chủ, nhiệm kỳ 7)                    MÁY DỰ PHÒNG (máy con + bản sao)
ShowController ─► ShowJournal ─┐                    NodeClient ─► RenderEngine ─► cổng ra (cùng hình LED)
LibraryStore (theo dõi tệp) ───┤  /node/…           StandbyReplica:
AppSettings ───────────────────┤  HTTP + SSE          thư viện bản sao (thư mục thư viện của máy này)
nhịp tim 1 giây (uiAge, frameAge) ─► NodeHub ──────►  trạng thái mới nhất (ShowSnapshot)
                                                       cài đặt chờ áp
                                                    MasterLossDetector ─► bảng "Nhận điều khiển"
                                                    TakeoverPolicy ─► mở lại ở chế độ đầy đủ sau Màn chắn
```

- **Máy dự phòng là một máy con.** Ghép bằng mã 6 số như mọi máy con, rồi bật công tắc "Dùng làm máy dự phòng" ở máy chính. Tối đa một máy dự phòng. Nó vẫn chiếu vai được gán (thường là Đầu ra chính ở cổng nối bộ xử lý LED, Màn hình nhắc ở cổng thứ hai) nên cổng ra của nó lúc nào cũng có đúng hình đang chiếu.
- **Một bên điều khiển, một bên theo.** Chỉ máy đang điều khiển được sửa thư viện và đổi trạng thái. Bản sao ở máy dự phòng chỉ đọc cho tới khi nhận quyền.
- **Nhiệm kỳ (`term`).** Số nguyên tăng dần, lưu ở cả hai máy. Mỗi lần quyền điều khiển đổi máy thì tăng một. Mọi quyết định "ai là máy chủ" dựa vào số này, không dựa vào đồng hồ.
- **Nhận quyền = mở lại ứng dụng ở chế độ đầy đủ sau Màn chắn.** Chế độ máy con hôm nay không khởi động `AppEnvironment`; đổi chế độ là mở lại ứng dụng. TM.11 giữ nguyên điều đó: Màn chắn (TR.3) giữ khung cuối trên mọi cổng ra trong vài giây mở lại, ứng dụng mở thẳng thư viện bản sao và áp `ShowSnapshot` bằng đúng đường khôi phục sau crash, không hỏi. Cách này không thêm đường mã mới vào lúc căng nhất: mọi bước đã chạy thật mỗi lần Hệ thống sập rồi mở lại. Chuyển trong cùng tiến trình (không mở lại) nhanh hơn 2 đến 4 giây nhưng phải cho hai bộ điều khiển dùng chung `RenderEngine`; chỉ làm nếu số đo ở PR 5 vượt mục tiêu.

## 4. Ba bản sao

### 4.1 Thư viện

Mỗi máy có một thư mục thư viện; bên đang điều khiển là bản gốc. Máy dự phòng chọn thư mục lúc bật vai (mặc định `~/Documents/TrinhChieu-DuPhong/`; chọn thư mục thư viện có sẵn thì hỏi xác nhận vì nội dung sẽ bị thay theo máy chính).

- **Danh sách tệp (`LibraryManifest`):** máy chính liệt kê mọi tệp của thư mục thư viện: đường dẫn tương đối, số byte, mốc sửa (mili giây), `etag` (như `MediaManifest`). Bỏ qua `.cache/` (trừ `.cache/media/`, bản tải của media liên kết), `.trash/`, tệp `.tmp`, `.bak`, `.conflict-`. Trần 100 000 tệp. `version` chỉ tăng khi nội dung đổi. Dựng lại 1 giây sau thay đổi cuối do trình theo dõi tệp của `LibraryStore` báo, chạy ở nền.
- **Kéo tệp:** máy dự phòng so danh sách với thư mục của nó, tải tệp thiếu hoặc khác `etag` bằng `GET /node/standby/file/<đường dẫn>` có `Range`, ghi `.part` rồi đổi tên (không bao giờ có tệp dở trong thư viện). Thứ tự: tài liệu (`.json`, vài KB) trước mọi media; media đang lên màn trước media còn lại. Dùng chung bộ hãm khi LIVE của máy con.
- **Tệp máy chính đã xoá hoặc thay:** bản ở máy dự phòng chuyển vào `.trash/standby/<thời điểm>/` (giữ 30 ngày như thùng rác), không xoá thẳng. Nhờ vậy đổi vai nhầm cũng không mất dữ liệu.
- **Không chép media hai lần:** ở máy dự phòng, `NodeMediaLocator` tìm trong thư viện bản sao trước rồi mới tới `NodeCache`; máy con đã bật vai dự phòng thôi tải vào `NodeCache`.
- **Chỉ mục tìm kiếm** không chép; máy dự phòng tự dựng `.cache/index.sqlite` ở nền khi rảnh để lúc nhận quyền mở thư viện nhanh.
- **Bản nháp đang sửa khi đang lên màn** (`.cache/drafts/`) không chép ở đợt này: nhận quyền thì mất phần sửa chưa lưu của bộ đang sửa. Ghi vào `docs/de-xuat.md`.

Mục tiêu: sửa một bài ở máy chính thì bản ở máy dự phòng khớp trong 3 giây.

### 4.2 Trạng thái buổi nhóm

Dùng nguyên `ShowSnapshot` (TR.2): kiểu này đã quy định rõ trường nào của `ShowState` được khôi phục, và test `ShowSnapshotCoverageTests` ép quyết định mỗi khi thêm trường. Máy dự phòng nhận quyền cho ra đúng kết quả như máy chính sập rồi mở lại: đúng chương trình, mục, trang đang chiếu, các lớp, Cảnh đầu ra, nhạc nền, đồng hồ, khoá. Không khôi phục: Đóng băng, Tập dượt, phiên dịch đang chạy (bật lại tay), chữ phụ đề.

- Máy chính: mỗi lần `ShowJournal` ghi ảnh chụp (đã gộp 100 ms, tối thiểu 400 ms giữa hai lần) thì đưa cùng byte đó cho `NodeHub.setStandbyState`. Không ghi thêm lần nào, không đọc đĩa.
- Sự kiện `standbyState` chỉ gửi máy dự phòng, mang `term`, `seq` tăng dần và ảnh chụp. Máy dự phòng giữ bản mới nhất trong bộ nhớ và ghi vào thư mục sổ của nó (`show.json` qua `ShowJournal` của bản sao) để chính nó sập cũng không mất.
- Ảnh chụp không giải mã được (hai máy khác bản): giữ bản cũ, báo "khác phiên bản", vai dự phòng chuyển "chưa sẵn sàng".

### 4.3 Cài đặt

`GET /node/standby/settings` trả một `SettingsBundle` (TC.1) gồm các nhóm không gắn với máy: giao diện, phím tắt, phụ đề, Sân khấu Zoom, đèn (bộ cảnh), thiết bị điều khiển. **Không gửi:** khoá API và mã đăng nhập (Keychain), gán màn theo UUID, thiết bị tiếng, tài khoản Zoom. Máy dự phòng giữ gói này và áp lúc nhận quyền.

Khoá API và tài khoản Zoom nhập một lần ở máy dự phòng bằng tệp `.tccfg` có mật khẩu (đã có) hoặc gõ tay. Lý do: đường `/node/` chưa mã hoá; khoá trả tiền không được đi dạng văn bản trong mạng.

Gán màn sau khi nhận quyền lấy từ vai máy con đang có: màn đang chiếu Đầu ra chính thành Màn LED, màn đang chiếu Màn hình nhắc thành màn nhắc.

**Danh sách máy con đã ghép** (`NodeRegistryArchive`, có mã thiết bị): gửi cho máy dự phòng qua `GET /node/standby/registry` để các máy con khác theo được máy mới mà không ghép lại. Mức lộ không tăng (mã thiết bị vốn đã đi trong tiêu đề mỗi yêu cầu), cất ở Keychain hai bên, không ghi nhật ký.

## 5. Phát hiện và nhận quyền

### 5.1 Nhịp tim

Luồng SSE hôm nay im tới 15 giây mới có dòng giữ kết nối, và một máy chủ bị đứng luồng chính vẫn có thể giữ kết nối mạng. Thêm sự kiện `beat` mỗi giây, chỉ gửi máy dự phòng:

```json
{"term":7,"at":1800000000000,"uiAge":40,"frameAge":16,"live":true}
```

`uiAge`: mili giây từ lần cuối luồng chính của máy chính còn chạy (bộ đếm do luồng chính cập nhật, hàng đợi mạng đọc). `frameAge`: mili giây từ khung cuối vòng dựng hình vẽ ra Đầu ra chính. `live`: nút LIVE đang bật.

### 5.2 `MasterLossDetector` (thuần, đồng hồ truyền vào)

| Tình trạng | Điều kiện | Máy dự phòng hiện |
| --- | --- | --- |
| Bình thường | Có `beat` trong 2 giây, `uiAge` dưới 2 giây | "Đang theo máy chính" |
| Nghi ngờ | Không `beat` 2 đến dưới 4 giây, hoặc `uiAge` 2 đến dưới 5 giây | Dải vàng "Máy chính chậm phản hồi" |
| Mất máy chính | Không `beat` từ 4 giây; hoặc kết nối bị từ chối ba lần liên tiếp (máy tắt hẳn, nhận ra trong khoảng 2 giây) | Bảng lớn "Mất liên lạc với máy chính N giây" |
| Máy chính đứng | Vẫn có `beat` nhưng `uiAge` từ 5 giây hoặc `frameAge` từ 5 giây khi `live` | Bảng lớn "Máy chính đang đứng N giây" |

Quay lại bình thường cần 3 `beat` tốt liên tiếp. Ngưỡng là hằng số có tên, đổi được sau khi đo.

### 5.3 Nhận quyền

- **Mặc định: hỏi rồi nhận.** Bảng lớn ở cửa sổ máy dự phòng có một nút "Nhận điều khiển" (phím ⏎) và "Chưa cần". Máy dự phòng không tự làm gì khác: cổng ra của nó vẫn giữ hình cuối, video đang phát vẫn chạy, nhạc nền vẫn chạy (hành vi máy con sẵn có).
- **Tuỳ chọn "Tự nhận sau"** 5, 10 hoặc 30 giây, mặc định tắt, đặt ở máy chính và gửi qua `config`. Chỉ nên bật khi hai máy nối dây trực tiếp qua cùng bộ chia mạng (mục 5.4).
- **Nhận quyền bất cứ lúc nào:** nút "Nhận điều khiển" luôn có ở cửa sổ máy dự phòng; khi máy chính còn sống thì phải giữ 1 giây và xác nhận.
- **Các bước** (`TakeoverPolicy`, thuần): (1) tăng `term`, ghi xuống đĩa trước mọi việc khác; (2) ghi ảnh chụp mới nhất và dấu "nhận quyền" vào sổ; (3) đổi `appMode` sang `full`, đặt thư viện bản sao làm thư viện đang mở; (4) báo Màn chắn giữ khung, mở lại ứng dụng; (5) ứng dụng mở lại thấy dấu "nhận quyền": bỏ hộp hỏi khôi phục, áp ảnh chụp, áp gói cài đặt, nạp danh sách máy con, quảng bá Bonjour cùng `masterID` với `term` mới; (6) chạy "Lệnh thiết bị khi nhận quyền" nếu có (mục 7); (7) hiện dải "Máy này đang điều khiển từ 09:31. Chưa có: tiếng Wing, Zoom…" liệt kê đúng những thứ còn thiếu (mục 8).
- **Mục tiêu đo ở PR 5:** từ lúc bấm tới lúc bấm trang được dưới 8 giây trên MacBook Pro M1 Pro; cổng ra không đen khung nào; trang đang chiếu, lớp, Cảnh đầu ra đúng như trước.
- Bước nào hỏng (thư viện bản sao thiếu tệp, ảnh chụp hỏng) thì vẫn mở ở chế độ đầy đủ với phần còn dùng được và nói rõ thiếu gì; không bao giờ quay về màn ghép, không đen.

### 5.4 Chống hai máy cùng làm chủ

Trường hợp xấu nhất không phải máy chính chết mà là **dây mạng giữa hai máy đứt trong khi cả hai còn sống**.

1. **Không máy nào tự bỏ cổng ra của mình.** Máy thấy máy khác có `term` cao hơn chỉ hiện hộp hỏi, hình vẫn chạy.
2. **Máy con khác theo `term` cao nhất từng thấy** và từ chối `hello` có `term` thấp hơn (`NodeClient`, lưu `term` xuống đĩa). Máy chủ bản cũ không có `term` coi như 0.
3. **Máy chính mở lại sau sự cố:** trước khi phát cảnh, dò 2 giây (Bonjour cùng `masterID`, và địa chỉ đã biết của máy dự phòng qua `GET /node/term`). Thấy `term` cao hơn của mình: không làm máy chủ, hiện "Máy dự phòng đang điều khiển buổi nhóm từ 09:31" với hai nút: **"Làm máy dự phòng cho máy đó"** (mặc định, tự ghép bằng danh sách máy con dùng chung, kéo ngược thư viện và trạng thái) và "Lấy lại quyền điều khiển" (chạy chuyển quyền có chủ ý, mục 5.5). Không dò được ai trong 2 giây thì chạy như thường.
4. **Mạng nối lại khi cả hai đang là máy chủ** (chỉ xảy ra khi bật "Tự nhận sau"): máy có `term` thấp hơn hiện hộp hỏi ở điều 3, vẫn giữ hình. Người trực chọn.
5. Tài liệu hướng dẫn lắp đặt khuyên nối hai máy bằng dây vào cùng một bộ chia mạng, không dùng Wi-Fi cho đường này.

### 5.5 Chuyển quyền có chủ ý

Nút "Chuyển sang máy dự phòng" ở máy chính (Cài đặt › Máy con và bảng lệnh ⌘K): máy chính ghi ảnh chụp, gửi `handover` với `term + 1`, chờ máy dự phòng báo đã nhận (tối đa 10 giây, không thì huỷ và báo), rồi tự mở lại làm máy dự phòng của máy kia. Dùng để diễn tập trước buổi nhóm, để cập nhật hay khởi động lại máy chính giữa tuần, và là đường "lấy lại quyền" sau sự cố. Bị khoá khi "Khoá khi đang nhóm" bật, trừ khi giữ ⌥.

## 6. Giao thức (thêm vào, không tăng `proto`)

Máy bản cũ bỏ sự kiện lạ và trả `404` cho đường lạ; máy dự phòng gặp máy chủ bản cũ thì báo "Máy chính chưa hỗ trợ dự phòng" và vẫn chạy như máy con thường.

| Thêm | Chiều | Nội dung |
| --- | --- | --- |
| Trường `term` trong `hello`, bản ghi TXT Bonjour | Máy chủ → máy con | Nhiệm kỳ hiện tại; vắng là 0 |
| Trường `standby` trong `assign` | Máy chủ → máy con | `true` khi máy này là máy dự phòng |
| Sự kiện `beat` | → máy dự phòng | Mục 5.1 |
| Sự kiện `standbyState` | → máy dự phòng | `{"term","seq","snapshot"}`; chỉ bản mới nhất có nghĩa, gộp khi chậm |
| Sự kiện `standby` | → máy dự phòng | `{"library":<version>,"settings":<version>,"registry":<version>,"autoTakeover":<giây hoặc vắng>}`; đổi số nào thì kéo phần đó |
| Sự kiện `handover` | → máy dự phòng | `{"term":8,"deadline":<mili giây>}` |
| `GET /node/standby/library` | Máy dự phòng | `LibraryManifest` |
| `GET /node/standby/file/<đường dẫn>` | Máy dự phòng | Tệp, có `Range`, `ETag`; ngoài danh sách `404`; đường dẫn có `..`, bắt đầu `/`, ký tự điều khiển, dài quá 512 thì `400` |
| `GET /node/standby/settings`, `GET /node/standby/registry` | Máy dự phòng | Mục 4.3 |
| `POST /node/standby/ack` | Máy dự phòng | `{"term","seq","library":{"have","need","bytesLeft"},"ready":true}`: tiến độ bản sao, để máy chính hiện tình trạng; trả lời `handover` |
| `GET /node/term` | Bất kỳ máy đã ghép hoặc cặp dự phòng | `{"term","masterID","since"}` |

Mọi đường `/node/standby/…` chỉ nhận mã thiết bị của máy con đang được đánh dấu dự phòng; máy con khác nhận `403 {"error":"not-standby"}`. `PeerPolicy` như các đường khác. Ghi đầy đủ vào `docs/giao-thuc-may-con.md` ở PR 1.

## 7. Dây hình và dây tiếng (thiết bị, phần mềm không thay được)

| Cách | Chuyển thế nào | Ghi chú |
| --- | --- | --- |
| **H1. Bộ xử lý LED có hai cổng vào** (khuyến nghị nếu máy đang có) | Máy chính vào cổng 1, máy dự phòng vào cổng 2. Đổi cổng trên bộ xử lý, hoặc bật tính năng nguồn dự phòng nếu có | Nhiều bộ xử lý LED (ví dụ dòng NovaStar VX, NovaPro) có mục nguồn dự phòng tự chuyển khi **mất tín hiệu**. Lưu ý: máy chính đứng thì HDMI vẫn có tín hiệu (hình đứng), bộ xử lý không tự chuyển, vẫn phải bấm. Cần xác nhận theo đời máy của bạn |
| H2. Bộ chuyển HDMI 2 vào 1 ra | Bấm nút trên hộp | Rẻ, đơn giản. Loại điều khiển được qua mạng (TCP, OSC) hoặc MIDI thì Hệ thống bấm hộ: "Lệnh thiết bị khi nhận quyền" dùng lại bộ gửi lệnh thiết bị đã có (N11) |
| H3. Rút dây cắm sang máy dự phòng | Tay | Mất 15 đến 30 giây không hình. Chỉ là đường cùng |

Màn hình nhắc: tương tự, hoặc chấp nhận mất màn nhắc tới khi đổi dây.

Tiếng: Wing nối USB với một máy. Sau khi nhận quyền, tiếng clip và tiếng gửi Zoom chưa có cho tới khi chuyển dây USB của Wing sang máy dự phòng (Hệ thống nhận thiết bị theo định danh, tự gắn đúng vai, không phải khởi động lại). Đường tắt: nối sẵn cổng 3,5 mm của máy dự phòng vào một kênh Wing để tiếng clip có ngay.

## 8. Thứ máy dự phòng gánh được và chưa gánh được ngay

| Thứ | Sau khi nhận quyền | Cần gì |
| --- | --- | --- |
| Trang chiếu, lời, Kinh Thánh, nền, clip, Cảnh đầu ra, đồng hồ | Có ngay | Thư viện bản sao đủ |
| Các máy con khác | Tự theo trong vài giây | Không |
| Remote web, Stream Deck, MIDI, OSC | Remote web nối lại theo địa chỉ máy mới (mã ghép remote không chép, ghép lại); thiết bị cắm USB phải chuyển dây | |
| Nhạc nền | Ngắt vài giây rồi phát tiếp đúng vị trí | Đường tiếng (mục 7) |
| Zoom (Oneway Studio) | Chưa. Cầu nối của máy chính rời phòng khi máy chính tắt | Cài Cầu nối và đăng nhập Zoom sẵn ở máy dự phòng; nhận quyền xong bấm vào phòng (TZ.17 tự vào bằng ZAK). Tự vào lại là việc đợt sau |
| Phiên dịch AI | Chưa, bật lại tay | Khoá API ở máy dự phòng, micro qua Wing |
| Camera cắm card thu ở máy chính | Chưa | Chuyển dây; camera cắm ở máy con (TM.12) thì vẫn có |
| Đèn | Dây USB-DMX phải chuyển; sACN, Art-Net gửi tiếp được | Đợt sau: chép sổ đèn để giữ đúng cảnh đèn |
| Ghi hình | Tệp đang ghi ở máy chính dừng tại đó (tệp phân mảnh, không hỏng) | Ghi tiếp ở máy dự phòng là bấm tay |

Dải báo sau khi nhận quyền và mục Kiểm tra trước buổi nhóm liệt kê đúng các dòng "chưa" của bảng này theo tình trạng thật của máy.

## 9. Giao diện (mẫu TM.11m, Phuoc duyệt dạng artifact trước khi code)

Bổ sung vào `design/nodes.html`, cỡ 1280, 1512, 1920, giao diện tối:

1. **Cài đặt › Máy con, thẻ máy con:** công tắc "Dùng làm máy dự phòng"; khi bật, thẻ có khối tình trạng: Thư viện (đủ / còn 12 tệp, 1,2 GB), Trạng thái (trễ 0,3 giây), Cài đặt, Khoá API, Zoom, phiên bản; ô "Tự nhận sau" (Tắt, 5, 10, 30 giây); ô "Lệnh thiết bị khi nhận quyền"; nút "Chuyển sang máy dự phòng…".
2. **Thanh công cụ máy chính:** chấm máy con có thêm dấu dự phòng: sẵn sàng (xanh), đang chép (vàng), chưa sẵn sàng (đỏ kèm lý do).
3. **Cửa sổ máy dự phòng:** tình trạng bản sao, nút "Nhận điều khiển", chọn thư mục thư viện.
4. **Bảng lớn** "Mất liên lạc với máy chính 6 giây" / "Máy chính đang đứng 7 giây": một nút chính, đếm ngược khi bật "Tự nhận sau".
5. **Dải sau khi nhận quyền** ở chế độ đầy đủ: "Máy này đang điều khiển từ 09:31" và các thứ còn thiếu.
6. **Hộp hỏi ở máy chính khi quay lại** (mục 5.4 điều 3).
7. **Kiểm tra trước buổi nhóm:** dòng "Máy dự phòng": sẵn sàng; thiếu N tệp; khác phiên bản; chưa nối; chưa có khoá API; chưa cài Cầu nối Zoom; "chưa diễn tập chuyển máy trong 30 ngày" (nhắc nhẹ).

Câu chữ nằm ở lõi (`StandbyText`), xưng "Hệ thống" và "bạn".

## 10. Thuật ngữ (thêm dòng vào `docs/thuat-ngu.md` ở PR 1)

| Khái niệm | Tên trên giao diện | Tên trong code | Không dùng |
| --- | --- | --- | --- |
| Máy đang điều khiển buổi nhóm khi có cặp dự phòng | Máy chính | (vẫn là máy chủ, `NodeHub`) | Primary, master |
| Máy con giữ sẵn thư viện, trạng thái để điều khiển thay | Máy dự phòng | `Standby` | Backup, slave, failover |
| Việc máy dự phòng trở thành máy điều khiển | Nhận điều khiển | `Takeover` | Failover |
| Việc chủ động giao quyền sang máy kia | Chuyển quyền điều khiển | `Handover` | Switchover |
| Số thứ tự của lần cầm quyền | (không hiện) | `term` | |

## 11. Chia PR

Phối hợp: thread "Lập kế hoạch máy con trình chiếu đồng bộ" đang làm công tắc gửi tiếng Wing sang máy con, cũng sửa giao thức máy con. TM.11 đặt mã mới trong `NodeSync/Standby/` và chỉ thêm vài dòng ở `NodeProtocol.swift` (`hello.term`, `assign.standby`), `NodeRouter.swift`, `NodeHub.swift`, `NodeClient.swift`; hai bên merge nối tiếp, bên sau cập nhật từ `main` trước khi đẩy.

| PR | Nơi chạy | Nội dung | Nghiệm thu chính | Ngày |
| --- | --- | --- | --- | --- |
| **PR 0** (PR này) | Tài liệu | Đặc tả, CHECKLIST | CI xanh | xong |
| **TM.11m** | Mẫu HTML + artifact | Mục 9 | Phuoc duyệt | 1 |
| **PR 1** | Linux | `NodeSync/Standby/`: `StandbyTerm` (lưu, so, luật mục 5.4), `StandbyBeat`, `MasterLossDetector`, `TakeoverPolicy`, `StandbyStateEnvelope`, `LibraryManifest` + `LibraryManifestBuilder` + `LibrarySyncPlanner`; `NodeHub.setStandby…`, đường mục 6 ở `NodeRouter`, `NodeClient` (bỏ `hello` có `term` thấp, việc ra `.standby…`); `node-replay` thêm bước `standby`, `beat-stall`, `kill-master`, `takeover`, `master-returns`, `handover`, `split`; kịch bản mẫu `kich-ban-du-phong.jsonl`; `docs/giao-thuc-may-con.md`; thuật ngữ | Bộ phát hiện đúng bốn tình trạng với đồng hồ giả, không nhầm khi mất một hai nhịp; `term` không bao giờ lùi kể cả tệp hỏng; máy con theo `term` cao nhất trong 20 hạt giống có đứt mạng ngẫu nhiên; không lúc nào kịch bản cho hai máy cùng được máy con theo; danh sách 100 000 tệp lập kế hoạch dưới 200 ms; đường dẫn độc hại bị từ chối | 3,5 |
| **PR 2** | Linux | `StandbyLibraryStore` (ghi `.part`, đổi tên, chuyển tệp bị thay vào `.trash/standby/`, không đụng tệp ngoài thư mục gốc), mã hoá `ShowSnapshot` qua mạng dùng chung với `ShowJournal`, lọc nhóm `SettingsBundle`, `StandbyText`, phép kiểm `Preflight` | Đứt giữa chừng rồi nối tiếp; tệp cụt không lộ; tệp bị thay còn trong thùng rác; ảnh chụp bản lạ không làm hỏng bản đang giữ; vòng kín: sửa bài ở "máy chính" giả, "máy dự phòng" giả mở thư viện bản sao bằng `LibraryLoader` đọc đúng | 2,5 |
| **PR 3** | Mac | Máy chính: nhịp tim (`uiAge`, `frameAge`), nối `ShowJournal` và trình theo dõi tệp vào `NodeBridge`, phục vụ tệp thư viện ở nền, giao diện mục 9 (1, 2, 7), chuyển quyền có chủ ý, dò `term` lúc mở và hộp hỏi (6) | Thử tay với `node-replay` đóng vai máy dự phòng | 3,5 |
| **PR 4** | Mac | Máy dự phòng: `StandbyReplica`, cửa sổ và bảng lớn (3, 4), nhận quyền qua Màn chắn, áp ảnh chụp không hỏi, áp cài đặt, nạp danh sách máy con, Bonjour `term`, lệnh thiết bị, dải (5) | Thử tay hai máy | 3,5 |
| **PR 5** | Mac, hai máy | Đo và diễn tập: rút điện máy chính, giết tiến trình, làm đứng luồng chính (công cụ chẩn đoán), rút dây mạng, mở lại máy chính; chỉnh ngưỡng; thêm mục "Máy dự phòng" vào `docs/huong-dan-lap-dat.md` | Số đo mục 5.3; 10 lần chuyển liên tiếp không lần nào đen hay sai trang | 1 |

Đợt sau (ghi `docs/de-xuat.md`): tự vào lại phòng Zoom sau khi nhận quyền; chép sổ đèn; chép bản nháp đang sửa; chuyển trong cùng tiến trình; kênh TLS cho `/node/` (khi đó gửi được cả khoá API).

## 12. Độ bền (theo `plans/do-ben/README.md` mục 5)

- Vai dự phòng không được làm chậm máy chính: dựng danh sách tệp, đọc tệp, gửi ảnh chụp đều ở nền, có trần hàng đợi; máy dự phòng chậm thì chỉ nó bị cắt bằng `resync`.
- Máy dự phòng hỏng, rút mạng, khác bản: máy chính chỉ hiện cảnh báo nhẹ, không gì khác đổi.
- Mọi tệp ghi nguyên tử; `term` ghi xuống đĩa trước khi hành động; tệp `term` hỏng thì lấy số lớn nhất trong các nguồn còn đọc được (sổ, Bonjour đã thấy) cộng một.
- Không `try!`, `fatalError`, ép mở. Test với danh sách tệp hỏng, tệp cụt, ảnh chụp hỏng, sự kiện cắt giữa dòng, đồng hồ lùi.
- Sau khi nhận quyền, máy dự phòng tự thành máy chính đầy đủ: mọi quy tắc độ bền của chế độ đầy đủ áp dụng nguyên.

## 13. Cần xác nhận

- Bạn chọn phương án nào ở mục 2? Đang theo B.
- Máy nào làm máy dự phòng: MacBook Pro M1 Pro, hay một Mac mini thứ hai?
- Bộ xử lý LED đời nào, còn cổng vào trống không, có mục nguồn dự phòng không? (quyết định H1, H2 hay H3 ở mục 7)
- Mặc định "hỏi rồi nhận" (tôi khuyến nghị) hay muốn bật sẵn "Tự nhận sau 10 giây"?
- Wing: chấp nhận chuyển dây USB bằng tay khi sự cố, hay muốn nối sẵn đường tiếng 3,5 mm từ máy dự phòng?
- Zoom ở máy dự phòng: đăng nhập cùng tài khoản Zoom của Hội Thánh được không (để vào lại phòng với tên "Oneway Studio")?
