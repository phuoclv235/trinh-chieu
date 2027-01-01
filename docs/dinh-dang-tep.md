# Định dạng tệp và thư mục thư viện (schemaVersion 1)

Tệp nguy hiểm về mặt dữ liệu người dùng. Mọi thay đổi phải tăng `schemaVersion`, có migration tự động, giữ bản `.bak` của tệp cũ, và có test đọc tệp mẫu của phiên bản trước (`Tests/Fixtures/schema-v<N>/`).

## 1. Thư mục thư viện

Mặc định `~/Documents/TrinhChieu/` (đổi được trong Cài đặt). Người dùng có thể đặt trong iCloud Drive hoặc Dropbox; mọi tên tệp chỉ dùng ASCII để tránh lỗi chuẩn hoá Unicode giữa các hệ đồng bộ.

```
TrinhChieu/
  library.json                 Thông tin thư viện: id, schemaVersion, ngày tạo
  presentations/<uuid>.json    Mỗi bộ trình chiếu một tệp
  themes/<uuid>.json           Mỗi mẫu trình bày một tệp
  plans/<uuid>.json            Mỗi chương trình buổi nhóm một tệp
  media/<sha256-12>.<ext>      Media, đặt tên theo 12 ký tự đầu của SHA-256 nội dung
  media/<sha256-12>.json       Thông tin media: tên gốc, kích thước, thời lượng, thẻ, Khi phát hết (mục 16)
  bibles/<code>.sqlite         Mỗi bản dịch Kinh Thánh một tệp, xem mục 5
  logs/<yyyy-mm-dd>-<uuid>.json Nhật ký buổi nhóm
  glossary.json                Bảng thuật ngữ dịch, xem mục 9
  looks/<uuid>.json            Mỗi Cảnh đầu ra tự tạo một tệp, xem mục 10
  plan-templates/<uuid>.json   Mỗi Chương trình mẫu một tệp, xem mục 11
  macros/<uuid>.json           Mỗi Thao tác nhanh một tệp, xem mục 14
  quick-board.json             Bảng bấm nhanh, xem mục 15
  media-playlists/<uuid>.json  Mỗi danh sách phát của khung Media một tệp, xem mục 17
  stage-presets.json           Bố cục sân khấu Zoom đã lưu, xem mục 19
  timings/<uuid>.json          Mỗi Nhịp trang một tệp, xem mục 22
  media-thumbs/<sha256-12>.jpg Ảnh đại diện video người dùng chọn (2026-12-11); xoá thì về ảnh tự tạo
  .cache/index.sqlite          Chỉ mục tìm kiếm; xoá được, tự dựng lại
  .cache/thumbs/               Ảnh thu nhỏ (`<id>.3s.jpg`; video: khung giây thứ 3, ngắn hơn thì khung giữa); xoá được
  .cache/drafts/<uuid>.json    Bản nháp của bộ trình chiếu đang sửa khi đang lên màn (T1.14a); xoá được
  .cache/embeddings/<mô hình>.tcvec  Kho vectơ tìm theo nghĩa (TA.5); xoá được, tự dựng lại
  .trash/                      Tệp đã xoá, giữ 30 ngày để hoàn tác
```

Quy tắc ghi:

- Ghi nguyên tử: ghi `<tên>.json.tmp` rồi đổi tên. Không bao giờ ghi đè trực tiếp.
- JSON mã hoá với `.prettyPrinted, .sortedKeys`, ngày giờ ISO 8601 UTC, để diff được và đồng bộ ít xung đột.
- Xoá = chuyển vào `.trash/` kèm thời điểm xoá trong tên. Dọn sau 30 ngày khi mở ứng dụng.
- Dọn media (TS.3): media không nơi nào dùng được chuyển (không chép) vào `.trash/media/<thời điểm>/` (trùng thì thêm `-<n>`): thư mục con `media/` giữ `media/<mã>.*` gồm cả `<mã>.json`, thư mục con `cache/` giữ `.cache/media/<mã>.*`, tệp `ticket.json` ghi `{ids, deletedAt}` để liệt kê và hoàn tác. Thư mục một lần dọn bị xoá sau 30 ngày theo mốc giờ trong tên. Bộ quét coi là đang dùng mọi chuỗi có dạng mã media trong mọi tệp `.json` của thư mục tài liệu (kể cả tệp xung đột), tệp ở gốc, `.trash/*.json`, `.cache/drafts/`, `media/*.json` khác; không quét `logs/`, `bibles/`.
- Máy dự phòng (TM.11, `StandbyLibraryStore`): tệp bị bản của máy chính thay, hay máy chính đã xoá, chuyển vào `.trash/standby/<thời điểm>/<đường dẫn trong thư viện>` (giữ cây thư mục; trùng thì `<thời điểm>-<n>`), xoá sau 30 ngày theo mốc giờ trong tên. Tệp đang chép là `<tệp>.part` cạnh chỗ của nó, không được nạp. `.cache/standby/partials.json`, `files.json` là sổ của việc chép, xoá được (tệp dở tải lại từ đầu).
- Media trùng nội dung chỉ lưu một bản (theo SHA-256).
- Bản nháp `.cache/drafts/<uuid>.json` (T1.14a, `DraftStore`) **không phải định dạng tài liệu của thư viện**: không vào gói mang đi, trình theo dõi tệp bỏ qua, không có migration (bản `schemaVersion` mới hơn thì bỏ qua). Nội dung là `EditingDraft`: `schemaVersion` (1), `presentationID`, `baseFingerprint` (dấu vân tay nội dung của bản thư viện lúc bắt đầu nháp: `"<số byte>-<uuid>"`, `uuid` là `UUID(hashing:)` của JSON mã hoá như trên), `savedAt`, `changeCount`, `presentation`. Tệp hỏng được đổi tên thành `<uuid>.json.corrupt`.
- Kho vectơ `.cache/embeddings/<mô hình>.tcvec` (TA.5 PR 2, `EmbeddingStore`) **không phải định dạng tài liệu của thư viện**: không vào gói mang đi, không có migration, không `.bak`. Nhị phân, số little-endian: chữ ký `TCVEC1`, số chiều (UInt32), số dòng (UInt32), `modelID` (UInt16 độ dài + UTF-8); mỗi dòng mã mục, loại (`song`, `verse`), dấu sửa (mỗi trường UInt16 độ dài + UTF-8, tối đa 1 024 byte); rồi `số dòng × số chiều` byte `Int8` (thành phần vectơ độ dài 1 nhân 127). Trần 200 000 dòng, 1 024 chiều, tệp 256 MB. Tệp hỏng, cắt cụt, sai chữ ký, sai mô hình hay số chiều thì đổi tên `.tcvec.bad` và dựng lại từ đầu.
- Tên tệp phụ (T1.3): ghi dở là `<tên>.json.tmp`, dọn khi mở thư viện; bản sao trước khi chuyển đổi định dạng là `<tên>.json.bak` (đã có thì `<tên>.json.<thời điểm>.bak`); thùng rác là `.trash/<uuid>.<thời điểm>.json` (trùng thì thêm `-<n>` sau thời điểm); bản trên đĩa bị đổi ngoài Hệ thống khi còn thay đổi chưa ghi là `<thư mục loại>/<uuid>.conflict-<thời điểm>.json`. `<thời điểm>` là `yyyyMMdd'T'HHmmss'Z'` theo UTC. Chỉ tệp tên đúng `<uuid>.json` (hoặc `<mã media>.json` trong `media/`) được nạp làm tài liệu.
- `modifiedAt` và `createdAt` của bộ trình chiếu được làm tròn xuống giây khi lưu, để đọc lại so bằng nhau chính xác và khớp cột `modifiedAt` của chỉ mục.
- **Media liên kết** (NAS, Phuoc yêu cầu 2026-11-26): không có tệp trong `media/`, chỉ có `media/<id>.json` với `"origin": {"kind": "linked", "url": "https://...", "provider": "slate", "etag": "..."}` (`provider` và `etag` không bắt buộc; với Slate, `url` là đường dẫn `/d/...`, không phải URL ký sẵn); `id` là `l-` + 10 ký tự hex đầu của SHA-256 của URL. Bản tải về nằm ở `.cache/media/<id>.<ext>`, xoá được. Media chép vào thư viện có `"origin": {"kind": "copied"}`. Trường `origin` có từ schemaVersion 1 (giai đoạn 1 chỉ cần đọc ghi trường này; chức năng liên kết làm ở giai đoạn 2b).

## 2. `Presentation` (bộ trình chiếu)

```json
{
  "schemaVersion": 1,
  "id": "UUID",
  "kind": "song | generic",
  "title": "Chúa Là Đá Muôn Đời",
  "createdAt": "2026-11-26T10:00:00Z",
  "modifiedAt": "2026-11-26T10:00:00Z",
  "tags": ["thánh ca"],
  "themeID": "UUID hoặc null (null = mẫu mặc định của thư viện)",
  "song": {
    "number": "123",
    "hymnal": "Thánh Ca",
    "authors": ["..."],
    "copyright": "...",
    "ccli": null,
    "key": "G",
    "tempo": null
  },
  "groups": [
    {
      "id": "UUID",
      "label": { "kind": "verse | chorus | prechorus | bridge | tag | intro | ending | custom", "number": 1, "custom": null },
      "color": null,
      "slides": [ { "...Slide..." } ]
    }
  ],
  "arrangements": [ { "id": "UUID", "name": "Mặc định", "groupIDs": ["UUID", "UUID"] } ],
  "activeArrangementID": "UUID hoặc null (null = thứ tự các đoạn như trong groups)"
}
```

`song` là `null` khi `kind` là `generic`. Một đoạn có thể xuất hiện nhiều lần trong `groupIDs`.

Từ T1.26 (cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi, không cần `.bak`): hai khoá tuỳ chọn của bộ ở kệ Nội dung.

- `category`: Loại nội dung, `"announcement"` (Thông báo), `"sermon"` (Bài giảng) hoặc `"talk"` (Trình bày). Thiếu là "Khác" (giao diện có thể hiện loại đoán theo tên và thẻ, `ContentClassifier`, nhưng không ghi). Chỉ có nghĩa khi `kind` là `generic`: bài hát có khoá này thì Hệ thống bỏ khi đọc và không ghi.
- `pinned`: Giữ lâu dài, `true` hoặc thiếu. Chỉ ghi khi `true`.

Giá trị lạ hoặc sai kiểu (bản Hệ thống mới hơn ghi, sửa tay) đọc thành thiếu, bộ vẫn đọc được. Hệ thống chỉ ghi khi có, nên tệp cũ đọc và ghi lại không đổi một byte. Bản dựng trước T1.26 bỏ qua hai khoá; chỉ khi bản cũ lưu lại bộ thì hai khoá bị mất, như mọi trường tương lai. Nhập PowerPoint, loạt ảnh (TN.1) tạo bộ có `category: "talk"`.

Từ công tắc song ngữ (2026-12-20, cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi, không cần `.bak`): khoá tuỳ chọn `translationHidden` của bài hát, `true` hoặc thiếu. `true` là tắt song ngữ: trang có dòng `//` chỉ chiếu lời chính, lời dịch vẫn nằm nguyên trong ô chữ để bật lại. Chỉ có nghĩa khi `kind` là `song` (bộ khác có khoá này thì bỏ khi đọc, không ghi); giá trị lạ hoặc sai kiểu đọc thành thiếu.

Từ T1.31 "Cảnh đi kèm" (cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi, không cần `.bak`): khoá tuỳ chọn `lookID` của bộ trình chiếu và bài hát, mã Cảnh đầu ra cho Màn LED. Bộ lên màn từ bất cứ đâu thì Màn LED đổi sang Cảnh này, rời bộ thì trả Cảnh trước, trừ khi có người đã đổi giữa chừng. Trang có hành động `setLook` và mục chương trình có Cảnh riêng thắng khoá này. Thiếu, sai kiểu hay không phải mã hợp lệ: đọc thành không có; mã trỏ tới Cảnh đã xoá: giữ Cảnh đang chiếu, "Kiểm tra trước buổi nhóm" báo. Chỉ ghi khi có, nên tệp cũ đọc rồi ghi lại y nguyên. Bản Hệ thống cũ đọc tệp mới bỏ qua khoá; chỉ khi bản cũ lưu lại bộ thì Cảnh đi kèm mất. Gói mang đi kèm cả Cảnh này.

### `Slide`

```json
{
  "id": "UUID",
  "label": null,
  "enabled": true,
  "notes": "Ghi chú cho màn hình nhắc",
  "background": { "kind": "none | color | media", "color": "#000000FF", "mediaID": "sha256-12", "loop": true, "muted": false },
  "elements": [ { "...Element..." } ],
  "actions": [ { "type": "setLook", "target": "program", "look": "UUID" } ]
}
```

`background.kind = none` nghĩa là dùng nền của mẫu trình bày. Khi lên màn, trang chỉ thay lớp nền nếu nó có nền riêng.

`actions` (TD.4, tuỳ chọn): việc làm khi trang lên màn, xem mục 14. Thiếu là rỗng; rỗng thì không ghi ra, nên tệp cũ đọc và ghi lại y nguyên.

### `Element`

Toạ độ tính bằng điểm ảnh trong khung vẽ của mẫu (`Theme.canvasSize`), gốc ở góc trên trái.

```json
{ "id": "UUID", "type": "text",  "frame": [x, y, w, h], "slot": "body | title | reference | null", "text": "Dòng 1\nDòng 2", "style": { "...TextStyle, chỉ các trường muốn đè..." } }
{ "id": "UUID", "type": "image", "frame": [x, y, w, h], "mediaID": "sha256-12", "fit": "fit | fill | stretch", "opacity": 1.0 }
{ "id": "UUID", "type": "video", "frame": [x, y, w, h], "mediaID": "sha256-12", "fit": "fit | fill | stretch", "loop": false, "muted": false }
{ "id": "UUID", "type": "shape", "frame": [x, y, w, h], "shape": "rect", "fill": "#00000080", "cornerRadius": 0 }
```

Phần tử chữ có `slot` khác `null` thì lấy khung và kiểu từ ô mẫu tương ứng của mẫu trình bày; `frame` khi đó bị bỏ qua, `style` chỉ đè các trường được ghi. Đây là cách đổi mẫu trình bày mà không sửa từng trang.

### `TextStyle`

```json
{
  "fontFamily": "system",
  "fontWeight": 600,
  "fontSize": 72,
  "color": "#FFFFFFFF",
  "alignment": "left | center | right | justified",
  "verticalAlignment": "top | middle | bottom",
  "lineHeight": 1.2,
  "letterSpacing": 0,
  "transform": "none | uppercase",
  "stroke": { "color": "#000000FF", "width": 0 },
  "shadow": { "color": "#00000099", "radius": 8, "offset": [0, 4] },
  "box": { "color": "#00000000", "padding": [0, 0, 0, 0], "cornerRadius": 0 },
  "autoFit": { "mode": "none | shrink", "minScale": 0.5 },
  "maxLines": null
}
```

Màu viết dạng `#RRGGBBAA`. `fontFamily = "system"` nghĩa là phông hệ thống của macOS (San Francisco); tên khác là tên họ phông đã cài trên máy. Phông không có trên máy thì dùng phông hệ thống và hiện cảnh báo trên màn điều khiển (không hiện trên đầu ra).

## 3. `Theme` (mẫu trình bày)

```json
{
  "schemaVersion": 1,
  "id": "UUID",
  "name": "Lời bài hát giữa màn",
  "canvasSize": [1920, 1080],
  "background": { "kind": "color | media", "color": "#000000FF", "mediaID": null, "loop": true },
  "slots": {
    "body":      { "frame": [120, 140, 1680, 800], "style": { "...TextStyle đầy đủ..." } },
    "title":     { "frame": [120, 60, 1680, 80],   "style": { "..." } },
    "reference": { "frame": [120, 960, 1680, 60],  "style": { "..." } }
  },
  "lyrics": { "maxLinesPerSlide": 4 },
  "scripture": { "maxCharactersPerSlide": 220, "showReference": true, "referencePosition": "bottom | top", "verseNumbers": "superscript | none" },
  "transition": { "kind": "cut | dissolve", "duration": 0.35 }
}
```

Thư viện mới tạo có sẵn 3 mẫu: "Lời bài hát giữa màn", "Lời bài hát dưới màn" (cho camera và Zoom), "Kinh Thánh". Mẫu mặc định của thư viện lưu trong `library.json` (`defaultThemeID`, `defaultScriptureThemeID`).

## 4. `ServicePlan` (chương trình buổi nhóm)

```json
{
  "schemaVersion": 1,
  "id": "UUID",
  "title": "Chúa Nhật 30/11/2026",
  "date": "2026-11-30",
  "plannedStart": "09:00",
  "items": [
    { "id": "UUID", "type": "header", "title": "Thờ phượng", "plannedDuration": null },
    { "id": "UUID", "type": "presentation", "presentationID": "UUID", "arrangementID": null, "themeID": null, "plannedDuration": 300 },
    { "id": "UUID", "type": "scripture", "reference": "Giăng 3:16-18", "translation": "vi1925", "themeID": null, "plannedDuration": 120 },
    { "id": "UUID", "type": "media", "mediaID": "sha256-12", "plannedDuration": null },
    { "id": "UUID", "type": "note", "text": "Mời Hội Thánh đứng", "plannedDuration": null }
  ]
}
```

`plannedDuration` tính bằng giây. `themeID` ở mục đè mẫu của bộ trình chiếu chỉ trong chương trình này.

Lớp chiếu của mục media (2026-12-03): mục `media` có thể mang trường tuỳ chọn `layer` (`background`, `clip`, `overlay`). Có trường: bấm mục thì media ghim vào lớp đó, trang chữ đang chiếu giữ nguyên, cảnh của mục (`lookID`) đổi cùng lúc; sang mục bằng phím kế tiếp lần hai (media còn trên lớp) thì bỏ qua mục. Thiếu trường: chiếu thay trang như trước. Hệ thống không ghi trường khi thiếu, tệp cũ đọc được (cùng `schemaVersion` 1, không cần bước chuyển đổi). Mục media mới thêm từ thư viện, khung Media mặc định `clip`.

Khi phát hết của mục media (T1.19 PR 3b, 2026-12-17): trường tuỳ chọn `advanceOnEnd: true` là "Sang mục kế" khi video của mục chạy tới cuối (trần chờ là thời lượng cộng 2 giây, chưa biết thời lượng thì 3.600 giây; video hỏng hẳn thì sang sau 8 giây). Thiếu trường là "Dừng ở khung cuối" như trước. Chỉ áp cho mục chiếu thay trang (không có `layer`) và media là video. Hệ thống chỉ ghi trường khi bật, tệp cũ đọc và ghi lại y nguyên (cùng `schemaVersion` 1).

Nhạc của mục (T1.18): mục `presentation`, `scripture`, `media` có thể mang trường tuỳ chọn `audio`:

```json
{ "id": "UUID", "type": "presentation", "presentationID": "UUID", "audio": { "mediaID": "sha256-12", "autoPlay": false, "loop": false } }
```

`autoPlay` (mặc định `false`): tự phát khi mục lên màn, mờ dần khi rời mục. Trường thiếu là mục không có nhạc; Hệ thống không ghi trường khi không có nhạc, nên tệp cũ đọc và ghi lại không đổi (cùng `schemaVersion` 1, không cần bước chuyển đổi).

Vòng trước giờ nhóm (TD.6): mục `presentation` có thể mang trường tuỳ chọn `atPlannedStart`, việc làm khi tới giờ bắt đầu (`date` + `plannedStart`) mà mục này đang chiếu:

```json
{ "id": "UUID", "type": "presentation", "presentationID": "UUID", "atPlannedStart": "wait" }
```

| Giá trị | Nghĩa |
| --- | --- |
| `wait` | Vòng chạy tiếp, màn điều khiển báo "Đã tới giờ nhóm" |
| `stop` | Huỷ tự sang trang, nhạc mờ dần 3 giây, hình giữ nguyên |
| `goNext` | Sang mục kế tiếp chiếu được, như bấm tay (đang Đóng băng thì hoãn tối đa 60 giây) |

Thiếu là mục thường; giá trị lạ (bản Hệ thống mới hơn ghi) hoặc sai kiểu đọc thành thiếu, mục vẫn đọc được. Thay đổi cộng thêm: cùng `schemaVersion` 1, không cần bước chuyển đổi, tệp cũ ghi lại y nguyên. Bản thân vòng là một bộ trình chiếu thường (mỗi trang nền media, hành động `autoAdvance`, trang cuối `firstSlideOfItem`), mang nhãn `vong-truoc-gio-nhom` trong `tags`.

Hành động theo mục (TD.9): mục `presentation`, `scripture`, `media` có thể mang hai trường tuỳ chọn:

```json
{ "id": "UUID", "type": "presentation", "presentationID": "UUID", "lookID": "UUID",
  "entryActions": [ { "type": "setLayerMedia", "layer": "background", "media": "sha256-12" },
                    { "type": "playAudio", "media": "sha256-12", "loop": true },
                    { "type": "startItemCountdown", "slot": 2 } ],
  "restoreOnLeave": true }
```

- `entryActions`: hành động chạy khi mục lên màn (cùng danh sách kiểu ở mục 14, trừ `autoAdvance` bị bỏ khi đọc), tối đa 16. Đọc khoan dung như hành động theo trang: phần tử lạ hoặc hỏng bị bỏ từng cái, trường sai kiểu là rỗng. Chỉ ghi khi khác rỗng.
- `restoreOnLeave`: rời mục thì trả lại những gì mục đã đổi (Cảnh từng đầu ra, media từng lớp, Zoom, phụ đề, thông báo màn hình nhắc, tắt tiếng), trừ thứ người trực đã tự tay đổi. Vắng là `true` khi có `entryActions`, `false` khi không (mục cũ chỉ có `lookID` chạy như trước). Chỉ ghi khi có giá trị.
- Thứ tự khi vào mục: `lookID`, `audio`, `entryActions`, rồi hành động của trang đầu; cái sau thắng. Chiếu trần (`⌥`) và công tắc tổng `runSlideActions` tắt cả hai cấp hành động.
- Thay đổi cộng thêm: cùng `schemaVersion` 1, không cần bước chuyển đổi, tệp cũ ghi lại y nguyên. Bản Hệ thống cũ đọc tệp mới bỏ qua hai trường; chỉ khi bản cũ lưu lại chương trình thì hành động của mục bị mất.

## 5. Bản dịch Kinh Thánh (`bibles/<code>.sqlite`)

Nhập từ OSIS, USFM hoặc Zefania một lần, sau đó chỉ đọc.

```sql
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
-- key: code, name, language, source, license, importedAt, schemaVersion; abbreviation (không bắt buộc, tên viết tắt ghi trên trang: TT1925)
CREATE TABLE verses(
  book TEXT NOT NULL,        -- mã sách OSIS: Gen, Exod, ..., John, ..., Rev
  chapter INTEGER NOT NULL,
  verse INTEGER NOT NULL,
  text TEXT NOT NULL,        -- NFC, đã bỏ chú thích và thẻ
  PRIMARY KEY(book, chapter, verse)
) WITHOUT ROWID;
CREATE TABLE books(osis TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, name TEXT NOT NULL, chapters INTEGER NOT NULL);
```

Tìm kiếm nội dung câu nằm ở chỉ mục chung (`.cache/index.sqlite`), không nằm trong tệp bản dịch.

## 6. Chỉ mục tìm kiếm (`.cache/index.sqlite`)

Dựng lại hoàn toàn từ các tệp được. Khi `indexVersion` trong bảng `meta` khác hằng số trong code, xoá và dựng lại.

```sql
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE items(
  id TEXT PRIMARY KEY,           -- UUID, mã media, hoặc "bible:<code>:<book>.<c>.<v>"
  kind TEXT NOT NULL,            -- presentation | theme | plan | media | verse
  title TEXT NOT NULL,
  subtitle TEXT,                 -- số thánh ca, tác giả, địa chỉ câu
  path TEXT,
  modifiedAt TEXT
);
CREATE VIRTUAL TABLE items_fts USING fts5(
  id UNINDEXED, kind UNINDEXED,
  title_f, subtitle_f, body_f,   -- đã gộp dấu bằng VietText.fold
  tokenize = 'unicode61'
);
```

Truy vấn: chuỗi người dùng gõ cũng gộp dấu, mỗi từ thêm `*` để khớp tiền tố. Xếp hạng `bm25(items_fts, 0.0, 0.0, 10.0, 5.0, 1.0)`: trọng số của `bm25` tính theo thứ tự mọi cột của bảng FTS, kể cả hai cột `UNINDEXED` đứng đầu, nên hai số 0 đầu dành cho `id` và `kind`; tên nặng 10, phụ đề 5, nội dung 1. (Bản đầu ghi `bm25(items_fts, 10.0, 5.0, 1.0)`, cách đó làm phụ đề và nội dung cùng nặng 1, sửa ở T1.1.)

`rowid` của `items_fts` luôn bằng `rowid` của `items`. Câu Kinh Thánh nằm trong dải `rowid >= 2^40`, các loại khác nằm dưới dải đó, để tìm không gồm câu chỉ quét phần chỉ mục dưới dải câu (FTS5 đẩy điều kiện `rowid` xuống danh sách tài liệu) và không chậm đi vì hàng chục nghìn câu.

## 7. Gói mang đi (`.tcbundle`)

Tệp ZIP chứa `manifest.json` (loại: `plan` hoặc `presentation`, `schemaVersion`, danh sách tệp), cùng các tệp JSON và media liên quan theo đúng cấu trúc thư mục ở mục 1. Mở gói: chép vào thư viện, bỏ qua media đã có (cùng SHA-256), hỏi khi trùng `id` mà nội dung khác ("Giữ cả hai", "Thay bản trong thư viện", "Bỏ qua").

```json
{ "schemaVersion": 1, "kind": "plan", "createdAt": "2026-11-27T01:00:00Z", "rootIDs": ["UUID"],
  "files": ["media/0cd0bf930677.jpg", "media/0cd0bf930677.json", "plans/UUID.json", "presentations/UUID.json", "themes/UUID.json"],
  "bibleTranslations": ["vi1925"] }
```

Chi tiết (T1.3): JSON nén deflate, media lưu nguyên. Chỉ đọc đường dẫn liệt kê trong `files` và đúng cấu trúc thư viện; vị trí ghi tính từ mã đã kiểm, không từ đường dẫn trong ZIP. Media nhập từ gói được kiểm lại SHA-256 khớp mã. Trùng `id` mà nội dung giống hệt thì bỏ qua, không hỏi. "Giữ cả hai" cấp mã mới cho bản trong gói, thêm " (bản sao)" vào tên, và sửa tham chiếu tới nó trong các tài liệu cùng gói; "Thay bản trong thư viện" chuyển bản cũ vào thùng rác trước.

Gói `plan` mang theo mọi Cảnh đầu ra tự tạo của thư viện (`looks/`, TB.1), để máy nhận dựng màn LED giống máy gửi; trùng mã khác nội dung thì hỏi như tài liệu khác. Gói `presentation` không chứa `looks/`.

## 8. Nhật ký buổi nhóm (`logs/*.json`)

```json
{ "schemaVersion": 1, "planID": "UUID hoặc null", "startedAt": "...", "events": [
  { "at": "2026-11-30T09:01:12.120Z", "type": "goLive", "itemID": "UUID", "presentationID": "UUID", "slideID": "UUID" },
  { "at": "...", "type": "clearLayer", "layer": "slide" },
  { "at": "...", "type": "setLook", "target": "program", "lookID": "UUID", "lookName": "Chữ toàn màn, phụ đề dải dưới" },
  { "at": "...", "type": "captionsStart" },
  { "at": "...", "type": "captionsPause", "enabled": true }
] }
```

`goLive` ngoài chương trình (L6, 25/12): Kinh Thánh chiếu nhanh ghi thêm `reference` (địa chỉ chuẩn hoá, ví dụ `"Giăng 3:16"`), media chiếu thẳng ghi thêm `mediaID`. Báo cáo buổi nhóm dùng hai trường này để tách đoạn và đặt tên; nhật ký cũ không có thì vẫn đọc như trước.

`setLook` (TB.1): đổi Cảnh đầu ra của một đầu ra; `target` là `program` hoặc `broadcast`. Trường thêm vào đều tuỳ chọn, nên tệp cũ đọc như trước.

`captionsStart`, `captionsStop`, `captionsPause` (TP.1): bật, tắt, tạm dừng (`enabled: true`) hoặc tiếp tục (`enabled: false`) phiên dịch. Chỉ ghi khi trạng thái thật sự đổi. Nhật ký **không** ghi nội dung phụ đề.

`inputLive` (TZ.3): bật (`enabled: true`) hoặc tắt nguồn vào làm nền; trường `inputID` là mã nguồn, ví dụ `"zoom-window"`.

`mediaMuted` (T1.15): tắt (`enabled: true`) hoặc bật lại (`enabled: false`) tiếng media đang phát; hình không đổi.

`lock` (TD.2): bật (`enabled: true`) hoặc tắt (`enabled: false`) Khoá khi đang nhóm. Chỉ ghi khi trạng thái đổi.

`audioPlay` (T1.18): bắt đầu phát một bản ở lớp Âm thanh; `mediaID` là bản, `itemID` là mục chương trình khi nhạc của mục tự phát. Bản tự lên từ hàng chờ cũng ghi. `audioStop`: người điều khiển dừng lớp Âm thanh (F4, `⇧F4`); `mediaID` là bản đang phát. Xoá tất cả (F1) ghi `clearAll` như trước.

`layerMedia` (T1.17): ghim media vào lớp từ khung Media; `layer` là `background` hoặc `overlay`, `mediaID` là media, thiếu `mediaID` là bỏ ghim. Nền ghim tự nhả khi sang mục có nền riêng cũng ghi `layerMedia` không `mediaID`.

`mediaEnd` (T1.19): một video phát hết hoặc hỏng hẳn. `layer` là nơi chạy (`background`, `overlay`; `slide` là phần tử video trong trang), `mediaID` là video, `endAction` là việc đã làm (như mục 16; "Phát tiếp…" không chạy được ghi `hold`), `failed: true` khi hỏng (khi đó không có `endAction`).

`layerSeek` (T1.24): tua video ghim ở `layer` (`background`, `clip`, `overlay`); `mediaID` là video, `position` là đích (giây từ đầu clip, đã kẹp về 0 nếu âm), `fromPosition` là vị trí lúc bấm (chưa quấn vòng). Nhật ký cũ không có loại này; bản đọc cũ bỏ qua dòng lạ.

`fromSlide` (TD.4, tuỳ chọn, mọi loại sự kiện): `true` khi sự kiện do hành động theo trang, Thao tác nhanh gắn vào trang hay tự sang trang gây ra (ví dụ `goLive` của lần tự sang trang, `audioPlay` của hành động "Phát nhạc"). Vắng là người điều khiển bấm tay (Thao tác nhanh bấm từ Bảng lệnh cũng vắng). Hành động bị bỏ qua vì lỗi không ghi nhật ký, chỉ cảnh báo ở màn điều khiển.

Ghi theo lô mỗi 5 giây và khi đóng ứng dụng. Giai đoạn 1 chỉ ghi, chưa có màn xem lại.

## 9. Bảng thuật ngữ dịch (`glossary.json`)

Tệp mới từ TP.1, `schemaVersion` 1, không cần migration. Không có tệp thì dùng bảng mặc định trong gói (`LiveCaption/Resources/glossary-default.json`, 102 mục theo Bản Truyền Thống 1925 và thuật ngữ Tin Lành). Đọc ghi tệp làm ở TP.3.

```json
{ "schemaVersion": 1, "entries": [
  { "id": "8F477E46-F614-59E0-8CF4-55DED860CBD7", "vi": "Jêsus Christ", "en": "Jesus Christ" },
  { "id": "BE237CA2-1959-5C9B-A7DF-49259BDA43B8", "vi": "Đức Giê-hô-va", "en": "the LORD", "note": "Cựu Ước" }
] }
```

- `id`: UUID của mục. Mục mặc định có `id` cố định (UUID phiên bản 5 băm từ chữ tiếng Việt), để bản của Hội Thánh ghi đè đúng mục.
- `vi`, `en`: cách viết cố định ở hai tiếng; `note` không bắt buộc.
- Tên 66 sách không chép vào tệp: danh sách từ riêng gửi bộ nhận dạng tự lấy từ danh mục sách.
- So khớp: tiếng Việt bỏ dấu, theo ranh giới âm tiết; tiếng Anh không phân biệt hoa thường, theo ranh giới từ; mục dài khớp trước mục ngắn.

## 10. Cảnh đầu ra (`looks/<uuid>.json`)

Tệp mới từ TB.1, `schemaVersion` 1, không cần migration (loại tài liệu `look` đã đăng ký với `DocumentMigration`). Bốn bố cục dựng sẵn nằm trong mã (`OutputLook.builtIns(canvas:)`, mã cố định băm từ `look:builtin:<tên>`), không ghi ra đĩa. `LibraryStore` đọc, ghi, theo dõi, xoá vào thùng rác như `themes/` (TB.1 PR 2); cảnh đầu ra không vào chỉ mục tìm kiếm.

```json
{ "schemaVersion": 1, "id": "UUID", "name": "Chúa Nhật · Zoom bên trái", "canvasSize": [3840, 2160], "builtIn": false,
  "regions": [
    { "id": "UUID", "component": { "type": "background" }, "frame": [0, 0, 1, 1], "locked": true },
    { "id": "UUID", "component": { "type": "input", "source": "zoom-window" }, "frame": [0.03, 0.05, 0.62, 0.62] },
    { "id": "UUID", "component": { "type": "slide" }, "frame": [0.67, 0.05, 0.3, 0.62], "fit": "fit" },
    { "id": "UUID", "component": { "type": "captions" }, "frame": [0.03, 0.74, 0.94, 0.18], "visible": false }
  ] }
```

- `canvasSize`: điểm ảnh thật của đầu ra, `[rộng, cao]`.
- `regions`: thứ tự mảng là thứ tự vẽ, dưới lên trên. `component.type` là `background`, `slide`, `captions`, `input` (kèm `source`, mã nguồn vào), và từ TB.3: `foreground` (nơi Lớp phủ của chế độ Trực tiếp hiện ra), `image` (kèm `media`, mã ảnh trong thư viện), `color` (kèm `color`, chuỗi `#RRGGBBAA`), và từ 2026-12-03: `clip` (nơi lớp Clip hiện ra, trên chữ, dưới lớp phủ; nhân bản được; `fit` mặc định; tệp có vùng này không đọc được bằng bản dựng trước đó). `frame` là `[x, y, rộng, cao]` theo tỉ lệ khung vẽ (0...1).
- Trường tuỳ chọn của vùng: `visible` (mặc định `true`), `locked` (`false`, chỉ trình soạn dùng), `fit` (`fit` cho `slide`, `captions`, `foreground`, `image`; `fill` cho `background`, `input`, `color`), `opacity` (1; vẽ từ TB.3 PR 2). Hệ thống luôn ghi đủ các trường này.
- Từ TB.3 (cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi): `name` (tên người dùng đặt; không có thì không ghi) và `filters` (bộ lọc; không lọc gì thì không ghi). `filters` là đối tượng, khoá thiếu lấy mặc định, Hệ thống chỉ ghi khoá khác mặc định: `crop` (`[trên, phải, dưới, trái]`, phần cắt bỏ mỗi cạnh theo tỉ lệ, 0...0,45, mặc định 0), `brightness` (-1...1, 0), `contrast` (0...2, 1), `saturation` (0...2, 1; 0 là đen trắng), `blurRadius` (0...40 điểm ảnh ở khung vẽ cao 1080, 0), `cornerRadius` (0...0,5 theo cạnh ngắn của vùng, 0), `flipHorizontal` (`false`). Tệp cũ đọc và ghi lại không đổi một byte. Tệp có vùng `foreground`, `image` hoặc `color` **không đọc được bằng bản dựng trước TB.3** (thành phần lạ thì báo lỗi), còn `name` và `filters` thì bản cũ bỏ qua.
- Ví dụ vùng TB.3: `{ "id": "UUID", "component": { "type": "image", "media": "logo-hoi-thanh" }, "frame": [0.77, 0.03, 0.2, 0.2], "name": "Logo góc phải", "filters": { "cornerRadius": 0.2 } }`.
- Từ TB.4 (cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi): khoá vùng `bleed` ("Tràn xuống phần khuất"; thiếu là mặc định của thành phần: `true` cho `background`, `false` cho mọi thành phần khác; chỉ có nghĩa với `background`, `color`, `image`, `input`; Hệ thống chỉ ghi khi khác mặc định) và khoá cảnh `usesBlindZone` ("Dùng cả phần khuất", thiếu là `false`, chỉ ghi khi `true`). Tệp cũ đọc và ghi lại không đổi một byte; bản dựng trước TB.4 bỏ qua hai khoá. Toạ độ `frame` của vùng tính theo **vùng xem chính** của đầu ra (phần khuất phía dưới là cài đặt của đầu ra, không nằm trong tệp); đầu ra không có phần khuất, hoặc cảnh `usesBlindZone`, thì như cũ: theo cả khung vẽ. Vùng tràn mà mép dưới chạm đáy (`y + cao >= 0,999`) thì kéo tới đáy khung vẽ.
- Từ TB.7 (cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi): khoá cảnh `stageBlocks`, danh sách khối màn nhắc `{ "id", "block", "frame", "visible"?, "scale"? }`. `block` là một trong `title`, `clock`, `countdown`, `clip`, `next`, `notes` (chữ trang đang chiếu dùng vùng `slide` của cảnh, không phải khối); `frame` theo tỉ lệ khung vẽ như vùng thường, kẹp vào khung vẽ; `visible` thiếu là `true` (chỉ ghi khi `false`); `scale` là cỡ chữ riêng, kẹp `0,5...2`, thiếu hay không phải số là 1. Đọc khoan dung: phần tử lạ, hỏng hay `current` bị bỏ riêng; mỗi `block` một khối (giữ cái đầu). Rỗng thì không ghi khoá. Chỉ màn hình nhắc dùng; LED, Cửa sổ phát, hình gửi Zoom, máy con bỏ qua. Bản dựng trước TB.7 bỏ qua khoá, cảnh vẫn đọc được.
- Từ TV.2 (cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi): khoá vùng `textLayout` ("Chữ dàn theo vùng", giá trị duy nhất hiện có là `"band"`). Chỉ có nghĩa với vùng `slide`; vùng khác có khoá này thì Hệ thống bỏ khi đọc (ghi một dòng sửa). Thiếu khoá hoặc giá trị lạ là co cả trang như cũ; Hệ thống chỉ ghi khi có, nên tệp cũ đọc và ghi lại không đổi một byte. Bản dựng trước TV.2 bỏ qua khoá và co cả trang vào vùng. Vùng `input` có mã bắt đầu bằng `camera-` (kể cả bí danh `camera-main`, Camera chính) luôn vẽ khi máy có camera đó, không cần ghim, ở mọi đầu ra kể cả hình gửi Zoom.
- Từ TV.5 (cộng thêm, cùng `schemaVersion` 1, không cần bước chuyển đổi): khoá vùng `cutout` ("Tách nền", giá trị duy nhất hiện có là `"person"`: giữ người, bỏ phông). Chỉ có nghĩa với vùng `input` là camera (`camera-…` hoặc `camera-main`); vùng khác có khoá này thì Hệ thống bỏ khi đọc (ghi một dòng sửa). Thiếu khoá hoặc giá trị lạ là nguyên khung; chỉ ghi khi có, nên tệp cũ đọc và ghi lại không đổi một byte. Chỉ thành thật khi camera của máy bật "Tách nền" (cài đặt ứng dụng, không theo thư viện); bản dựng trước TV.5 bỏ qua khoá và vẽ camera nguyên khung. Hai bố cục dựng sẵn mới: `person-beside-text` ("Người cạnh chữ"), `person-over-slide` ("Người trước trang chiếu").
- Tệp mang `builtIn: true`: thư viện bỏ cờ dựng sẵn khi đọc. Lưu, hoặc nhập từ gói, một cảnh mang mã của bố cục dựng sẵn thì bị bỏ qua. Bản đã sửa chỉ ghi xuống đĩa khi bạn lưu lại cảnh đó.
- Ràng buộc khi đọc (sửa và ghi log, không từ chối tệp): `background`, `slide`, `captions`, `foreground` tối đa một vùng, vùng trùng sau bị bỏ (`input`, `image`, `color` lặp lại thì được, kể cả cùng `source`); `filters` kẹp trong khoảng, `slide` và `captions` bỏ `blurRadius` và `flipHorizontal`; `frame` kẹp trong 0...1, rộng và cao tối thiểu 0,02; `opacity` kẹp trong 0...1; khung vẽ nhỏ hơn 16 điểm ảnh thì thành 1920x1080; mã vùng trùng thì cấp mã mới.
- Dựng cảnh: trang soạn trên khung vẽ của mẫu được co theo `k = min(rộng vùng / rộng mẫu, cao vùng / cao mẫu)` (`fill` dùng `max`) và căn giữa trong vùng; chữ dựng lại ở cỡ điểm ảnh đích (cỡ chữ, giãn chữ, viền, bóng, nền chữ nhân `k`), toạ độ làm tròn tới 1/1000 điểm ảnh.

## 11. Chương trình mẫu (`plan-templates/<uuid>.json`)

Tệp mới từ TD.1, `schemaVersion` 1, không cần migration (loại tài liệu `planTemplate` đã đăng ký với `DocumentMigration`). Ba mẫu dựng sẵn ("Chúa Nhật thường", "Tiệc Thánh", "Giáng Sinh") nằm trong mã (`PlanTemplate.builtIns`, mã cố định băm từ `plan-template:builtin:<tên>`), không ghi ra đĩa; lưu một mẫu mang mã dựng sẵn thì bị bỏ qua. `LibraryStore` đọc, ghi, theo dõi, xoá vào thùng rác như `looks/`; mẫu không vào chỉ mục tìm kiếm và **không** đi theo gói mang đi (mẫu là của thư viện, không phải của một buổi; gói có thư mục `plan-templates/` thì bỏ qua).

```json
{ "schemaVersion": 1, "id": "UUID", "name": "Chúa Nhật thường", "plannedStart": "09:00",
  "items": [
    { "type": "header", "id": "UUID", "title": "Ca ngợi và thờ phượng", "plannedDuration": 1200 },
    { "type": "note", "id": "UUID", "text": "Bài hát", "plannedDuration": 300 },
    { "type": "presentation", "id": "UUID", "presentationID": "UUID" }
  ] }
```

- `items`: cùng dạng mục của `ServicePlan` (mục 4). Không có `date`.
- "Lưu thành mẫu" không giữ nội dung: bài hát, Kinh Thánh, media thành ghi chú giữ chỗ "Bài hát", "Kinh Thánh", "Video" mang cùng thời lượng.
- Tạo chương trình từ mẫu: mọi mục nhận mã mới, giữ thứ tự và thời lượng; `plannedStart` chép sang. Tên mặc định `"<tên mẫu> <dd/MM/yyyy>"`, ngày mặc định là Chúa Nhật gần nhất tính từ hôm nay (hôm nay là Chúa Nhật thì là hôm nay).

## 12. Sổ trạng thái buổi nhóm (`Journal/show.json`, `Journal/session.json`)

Tệp mới từ TR.2, **không** nằm trong thư mục thư viện: ứng dụng Mac đặt ở `Application Support/TrinhChieu/Journal/`. Dùng để mở lại đúng buổi nhóm sau khi Hệ thống thoát đột ngột (crash, buộc thoát, mất điện). Không đi theo gói mang đi, không vào chỉ mục. Không chứa chữ phụ đề hay âm thanh.

- `show.json`: ảnh chụp mới nhất (`ShowSnapshot`), ghi nguyên tử (tệp tạm, `fsync`, đổi tên đè). Trước mỗi lần ghi, bản cũ đổi tên thành `show.prev.json`; đọc thấy `show.json` hỏng, rỗng hay mất thì lấy `show.prev.json`. Ghi gộp: chậm nhất 100 ms sau thay đổi, cách nhau tối thiểu 400 ms; nhạc đang phát thì ghi lại mỗi 2 giây để vị trí khi mở lại sát lúc crash.
- `session.json`: dấu thoát. `markLaunched` đặt `cleanExit = false` (lần trước thoát không sạch thì thêm mốc vào `uncleanExits`, giữ 5 mốc gần nhất); thoát bình thường đặt `cleanExit = true`.

```json
{ "version": 1, "savedAt": 812345678.9, "appBuild": "142",
  "activePlanID": "UUID", "selected": { "type": "planItem", "planID": "UUID", "itemID": "UUID" },
  "live": { "source": { "type": "planItem", "planID": "UUID", "itemID": "UUID" }, "slideIndex": 2,
            "slideID": "UUID", "wentLiveAt": 812345600.0 },
  "layers": { "background": { "type": "media", "mediaID": "abcdef012345", "startedAt": 812345500.0 },
              "slide": { "type": "slide", "slideID": "UUID" } },
  "backgroundUnderInput": { "type": "background", "background": { "kind": "color", "color": "..." }, "origin": "UUID" },
  "pinnedInput": null, "settings": { "advanceToNextItem": true, "audioFadeDuration": 1.5, "clearFadeDuration": 0.5,
                                    "runSlideActions": true },
  "looks": { "broadcast": "UUID" }, "captionsVisible": ["broadcast"], "captionLanguages": { "broadcast": "en" },
  "captionStyles": { "broadcast": "block" }, "mediaMuted": false, "isLocked": true,
  "audio": { "mediaID": "fedcba987654", "playbackID": "UUID", "startedAt": 812345640.0, "offset": 12,
             "loop": false, "isPaused": false },
  "audioQueue": ["0123456789ab"],
  "timers": { "1": { "setup": { "type": "countdown", "duration": 1500 }, "startedAt": 812345600.0,
                     "accumulated": 30 },
              "2": { "setup": { "type": "countdownTo", "hour": 9, "minute": 30 }, "accumulated": 0 } },
  "autoAdvance": { "slideID": "UUID", "dueAt": 812345690.0, "remaining": 8, "then": "firstSlideOfItem",
                   "isPausedByUser": false } }
```

```json
{ "launchedAt": 812345000.0, "cleanExit": false, "uncleanExits": [812344000.0] }
```

Lớp Zoom (T1.25, 2026-12-15): nguồn vào đang ghim nằm ở khoá `layers.zoom` (`{ "type": "input", ... }`), `pinnedInput` là cùng nguồn đó; `backgroundUnderInput` từ nay chỉ là nền theo trang nằm dưới media ghim ở lớp nền. Ảnh chụp ghi trước T1.25 để nguồn vào ở `layers.background` và nền dưới nó ở `backgroundUnderInput`: khi khôi phục, nguồn chuyển sang lớp Zoom, nền dưới trở lại lớp nền (media ghim dưới Zoom thành media ghim ở lớp nền). Vẫn `version` 1: bản cũ đọc ảnh chụp mới bỏ khoá lớp lạ `zoom` (chỉ mất Zoom khi khôi phục), không cần `.bak` vì ảnh chụp ghi đè mỗi lần đổi trạng thái. Tệp tài liệu (bài hát, chương trình, Cảnh đầu ra) không đổi; hành động trang `clearLayer` nhận thêm giá trị `zoom`, bản cũ đọc hành động đó thì bỏ riêng hành động đó.

- Mốc giờ là số giây tính từ 2001-01-01 (mặc định của `JSONEncoder`). Lớp: `type` là `background`, `slide`, `input`, `media`.
- Giải mã khoan dung: trường lạ, lớp lạ, đầu ra lạ, kiểu phụ đề lạ bỏ qua; trường thiếu lấy mặc định; chỉ `version` và `savedAt` bắt buộc. `version` lớn hơn bản đang chạy hiểu (hiện là 1) hoặc nhỏ hơn 1: không đọc (không đoán), mở màn trống.
- Đồng hồ (`timers`, từ TD.5): khoá là khe `1` đến `4`; chỉ lưu mốc `startedAt` (vắng là đang dừng) và giây đã chạy `accumulated`, nên mở lại thì đồng hồ đang chạy chạy tiếp đúng giờ, tính cả lúc máy tắt. Khe lạ, kiểu lạ, thời lượng ngoài 1 đến 86.400 giây hay `accumulated` âm: bỏ đồng hồ đó. Tệp cũ không có `timers`: không có đồng hồ.
- Tự sang trang (`autoAdvance`, từ TD.4): trang đặt hẹn giờ, mốc tới hạn `dueAt` (vắng là đang tạm dừng), giây còn lại lúc tạm dừng `remaining`, đích `then`. Mở lại: chỉ giữ khi đúng trang đó vẫn đang chiếu, ở trạng thái **tạm dừng** với phần còn lại tính tới `savedAt`; người trực bấm chạy tiếp. `remaining` âm, không hữu hạn hay quá 3.600 giây: bỏ. Tệp cũ không có: không có hẹn giờ. `settings.runSlideActions` (công tắc tổng "Chạy hành động theo trang") vắng là `true`.
- Tới giờ bắt đầu (`plannedStartEvent`, từ TD.6): lần tới giờ đã xử lý (`planID`, `itemID`, `startAt`, `at`, `outcome` là `waiting`, `stopped`, `wentNext`, `deferred`, `expired`, `missed` hoặc `noNextItem`) để mở lại không làm lại; `deferred` (đang hoãn vì Đóng băng) mở lại thành `expired`. Hỏng thì bỏ.
- Trang chương trình đang dở (`planResume`, từ TD.7): vị trí (`source`, `slideIndex`, `slideID`, `wentLiveAt`) của mục chương trình đang chiếu dở khi người trực bấm ô Bảng bấm nhanh sang trang ngoài chương trình; hết trang thì trở về đây. Chỉ khôi phục khi thuộc chương trình đang chọn. Hỏng thì bỏ.
- Khi phát hết (từ T1.19): `layerEndOverride` (khoá `background`, `overlay`; giá trị như `endAction` ở mục 16) là đổi ý tại chỗ của lớp, chỉ khôi phục cho lớp còn media ghim; `endedLayers` (mảng tên lớp) là lớp có clip ghim đã phát hết lúc ghi: mở lại **không** phát lại clip đó (nền về theo trang, lớp phủ trống). Hai trường chỉ ghi khi khác rỗng. `autoAdvance` thêm `onMediaEnd`, `mediaEnded` (chỉ ghi khi `true`; mở lại thì `mediaEnded` về `false` vì video của trang phát lại từ đầu). Giá trị hỏng bỏ từng cái.
- Trả lại khi rời mục (`itemRestore`, từ TD.9): `planID`, `itemID` của mục đã chạy hành động khi vào mục và `changes`, mỗi phần tử gồm `key` (Cảnh một đầu ra, media một lớp, nguồn vào, phụ đề một đầu ra, thông báo màn hình nhắc, tắt tiếng), `before` và `after`. Mở lại giữ nguyên, **không** chạy lại hành động; sang mục khác thì trả từng thứ còn đúng giá trị `after` về `before`. Hỏng hoặc vắng: không có gì để trả. Chỉ ghi khi có. Trường tuỳ chọn `light` (TL.8): `baseBefore` (Cảnh đèn nền lúc vào mục), `baseSet` (Cảnh đèn nền mục đặt), `overlaysStarted` (cảnh chồng mục đã bật); sổ cũ không có là không trả đèn.
- Trả Cảnh khi tắt Zoom (`zoomLookRestore`, Phuoc 2026-12-16): `previousLookID` (Cảnh Màn LED trước khi bật Zoom, vắng là Cảnh mặc định) và `lookID` (Cảnh khi bật Zoom). Chỉ khôi phục khi nguồn Zoom vẫn ghim. Thiết lập trình chiếu thêm `zoomLookID` (vắng: bật Zoom không đổi Cảnh). Chỉ ghi khi có.
- Cảnh đi kèm đang mượn Màn LED (`attachedLooks`, T1.31): mảng theo thứ tự lên màn, mỗi phần tử gồm `owner` (nguồn chiếu hoặc tên lớp), `previousLookID` (Cảnh trước đó, vắng là Cảnh mặc định) và `lookID` (Cảnh đã đặt). Mở lại giữ nguyên để trả đúng khi thứ đó rời màn; lớp không còn media (clip đã hết, tệp mất) thì trả ngay. Phần tử hỏng bỏ riêng; chỉ ghi khi có.
- Nhịp trang đang theo (`pageTiming`, TA.6 PR 2): `trackID`, `presentationID`, `playbackID` (lần phát của lớp Âm thanh) và `player` (trạng thái bộ phát: `status`, `staleCues`, mốc còn dùng, mốc vừa trả). Chỉ khôi phục khi lớp Âm thanh khôi phục đúng lần phát đó, luôn ở trạng thái `pausedByUser`. Thiết lập trình chiếu thêm `followPageTiming` (vắng: tắt). Chỉ ghi khi có; trường hỏng thì bỏ riêng trường này.
- Phông Zoom (Phuoc 2026-12-16): thiết lập trình chiếu thêm `zoomBackdrop` (Bool, vắng là `true`): Zoom trên Màn LED thì Nền mờ, tối; Trang chiếu cũng mờ, tối khi khung Zoom phủ từ 85% khung vẽ. Không lưu vào cảnh, tính lại mỗi lần dựng.
- Không lưu: Đóng băng, Tập dượt, chữ phụ đề, phiên dịch đang chạy hay tạm dừng, mốc xoá có mờ, media vừa tự nhả, cảnh báo hành động lỗi, cảnh báo "Phát tiếp…" không chạy được (`ShowSnapshot.notRestoredFields`).
- Khi mở (`ShowJournal.loadForRecovery`): lần trước thoát sạch, chưa có `session.json` hoặc ảnh chụp lệch giờ máy quá 12 giờ thì mở màn trống; 2 lần thoát không sạch trong 60 giây thì vào chế độ an toàn (`RecoveryDecision.safeMode`); còn lại thì khôi phục. Khôi phục đối chiếu thư viện: trang tra lại trong bài (đã sửa thì lấy trang cùng chỉ số), media, nhạc hay Cảnh đầu ra không còn thì bỏ và ghi một cảnh báo; nhạc mở lại ở trạng thái tạm dừng đúng vị trí; video nền chạy lại từ đầu.

## 13. Thẻ chữ động (trong chữ của ô chữ)

Từ TD.5. **Không phải tệp mới và không đổi lược đồ:** thẻ nằm ngay trong chuỗi `text` của `TextElement` (mục 2), ghi chú trang và chữ trên màn hình nhắc. Khi dựng cảnh, Hệ thống thay thẻ bằng giá trị lúc đó. Bản Hệ thống chưa biết thẻ thì hiện nguyên văn. Bảng dưới là **hợp đồng**: tên thẻ ASCII, cố định, không dịch; thêm thẻ mới được, đổi hay bỏ thẻ cũ thì không.

| Thẻ | Giá trị | Ví dụ | Đổi mỗi |
| --- | --- | --- | --- |
| `{{clock}}`, `{{clock:HH:mm}}` | Giờ hiện tại, giờ:phút | `09:27` | phút |
| `{{clock:HH:mm:ss}}` | Giờ hiện tại có giây | `09:27:05` | giây |
| `{{date}}` | Thứ, ngày/tháng/năm (thứ theo cách Hội Thánh gọi) | `Chúa Nhật, 06/12/2026` | ngày |
| `{{countdown}}` | Đếm ngược tới giờ bắt đầu (`date` + `plannedStart`) của chương trình đang chạy | `04:12` | giây |
| `{{timer:1}}` đến `{{timer:4}}` | Đồng hồ 1 đến 4 | `24:59`, `-01:20` | giây |
| `{{video}}` | Video đang phát còn lại | `01:07` | giây |
| `{{audio}}` | Nhạc ở lớp Âm thanh còn lại | `02:40` | giây |
| `{{item}}`, `{{next}}` | Tên mục đang chiếu, mục kế tiếp lên màn được | `Thánh ca 12` | khi đổi mục |
| `{{ref}}` | Địa chỉ câu Kinh Thánh đang chiếu | `Giăng 3:16` | khi đổi trang |
| `{{slide}}` | Trang đang chiếu trên tổng số | `3/7` | khi đổi trang |

- Thời lượng: từ 1 giờ trở lên `H:MM:SS`, dưới thì `MM:SS`. Đếm ngược làm tròn lên (còn 0,4 giây vẫn hiện `00:01`), đếm lên làm tròn xuống. `{{countdown}}`, `{{video}}`, `{{audio}}` hết thì dừng ở `00:00`; Đồng hồ đếm ngược quá giờ có dấu trừ (`-01:20`).
- Giá trị chưa có (không có video, chương trình không có giờ bắt đầu, đồng hồ chưa đặt): chuỗi rỗng, không hiện tên thẻ.
- Thẻ lạ, sai hoa thường, có khoảng trắng, tên dài quá 32 ký tự hay hở ngoặc: giữ nguyên văn. `\{{` là hai dấu ngoặc thật.
- Giờ và ngày theo múi giờ của máy chạy Hệ thống.

## 14. Hành động theo trang (`Slide.actions`) và Thao tác nhanh (`macros/<uuid>.json`)

Từ TD.4. **Thay đổi cộng thêm, không tăng `schemaVersion`, không có bước chuyển đổi:** `actions` là trường tuỳ chọn của trang (thiếu là rỗng), `macros/` là thư mục mới. Bản Hệ thống cũ đọc tệp mới vẫn chạy (bỏ qua trường lạ); chỉ khi bản cũ lưu lại bài thì hành động bị mất, như mọi trường tương lai.

Mỗi hành động là một đối tượng có `type`. Danh sách đóng, **không có lệnh điều hướng** (lên trang, trang sau, trang trước, đổi chương trình), nên hành động không tạo được vòng lặp:

| `type` | Trường | Việc làm |
| --- | --- | --- |
| `setLook` | `target` (`program`, `broadcast`, `stage`), `look` (UUID) | Áp Cảnh đầu ra cho một đầu ra |
| `clearLayer` | `layer` | Xoá một lớp |
| `setLayerMedia` | `layer` (`background`, `clip`, `overlay`; `clip` từ TD.10, trước đó bị bỏ khi đọc), `media` (vắng: bỏ ghim) | Ghim media vào nền, lớp Clip hoặc lớp phủ |
| `playAudio` | `media`, `loop` | Phát ở lớp Âm thanh |
| `stopAudio` | `fade` (giây, kẹp 0...30) | Dừng lớp Âm thanh |
| `setTimer` | `slot` (1...4), `setup` (như `TimerSetup`, mục 12) | Đặt Đồng hồ |
| `startTimer`, `pauseTimer`, `resetTimer` | `slot` | Chạy, dừng, đặt lại Đồng hồ |
| `runMacro` | `macro` (UUID) | Chạy một Thao tác nhanh |
| `autoAdvance` | `after` (giây, kẹp 1...3600), `then` (`next` hoặc `firstSlideOfItem`; vắng là `next`), `onMediaEnd` (T1.19; chỉ ghi khi `true`, vắng hay sai kiểu là `false`) | Tự sang trang sau thời gian đó; có `onMediaEnd` thì sang khi video của trang phát hết, `after` thành trần chờ |
| `setInputLive` (TD.9) | `input` (mã nguồn, ví dụ `zoom-window`), `enabled` | Đưa nguồn vào lên lớp nền hoặc hạ xuống |
| `setCaptionsVisible` (TD.9) | `target`, `enabled` | Hiện, ẩn phụ đề dịch trên một đầu ra (không bật, tắt phiên dịch) |
| `setStageMessage` (TD.9) | `text` (vắng: xoá; cắt còn 200 ký tự) | Thông báo trên màn hình nhắc |
| `setMediaMuted` (TD.9) | `enabled` | Tắt, mở tiếng media |
| `startItemCountdown` (TD.9) | `slot` (1...4) | Đặt Đồng hồ đếm ngược bằng `plannedDuration` của mục đang chiếu rồi chạy; mục không có thời lượng thì bỏ qua |
| `sendDeviceCommand` (N11) | `device` (mã thiết bị ngoài của máy), `command`: `{"type":"osc","message":{"address":"/ch/01/mix/on","arguments":[{"type":"int","value":0}]}}`, `{"type":"pjlink","pjlink":{"type":"powerOn"}}` (`powerOff`, `shutter` + `closed`, `input` + `input` 11...99), `{"type":"midi","midi":{"kind":"note","channel":0,"number":36,"value":127}}` | Gửi lệnh ra thiết bị ngoài. Không đổi trạng thái trình chiếu, không gửi khi Tập dượt; thiết bị không có trên máy thì bỏ và báo. OSC tối đa 8 tham số, chuỗi 200 ký tự; lệnh hỏng bị bỏ khi đọc |
| `runLightScene` (TL.8) | `scene` (mã Cảnh đèn), `fade` (giây, tuỳ chọn, 0...300; chỉ ghi khi có) | Chạy một Cảnh đèn. Cảnh nền thay cảnh nền đang sáng, cảnh chồng bật lên trên. Không có `fade` là theo thời gian mờ của chính cảnh. Không đổi trạng thái trình chiếu, không chạy khi Tập dượt; điều khiển đèn tắt trên máy thì bỏ im lặng; cảnh không còn thì bỏ và báo |
| `releaseLightScene` (TL.8) | `scene`, `fade` như trên | Nhả một Cảnh đèn chồng. Trỏ tới Cảnh đèn nền thì bỏ và báo (lệnh nhả không làm tối hội trường) |
| `setLedCountdown` (TB.5) | `slot` (1...4, thiếu là gỡ khối), `style` (mã Kiểu đếm ngược, thiếu là kiểu máy chọn cho khe) | Đưa khối đếm ngược của khe lên LED hoặc gỡ khối đang lên. Khe chưa đặt đồng hồ hay kiểu không có trên máy thì bỏ và báo. Mục bật trả lại thì rời mục trả khối về như trước. Bản cũ đọc tệp mới: bỏ hành động này, phần còn lại giữ nguyên |
| `startRecording` (TG.2) | `maxMinutes` (phút, 10...480; thiếu hay sai kiểu là 180, ngoài khoảng thì kẹp) | Bắt đầu ghi hình; tới trần thì tự dừng sạch. Đang ghi (tay hay tự ghi) thì không làm gì. Không chạy khi Tập dượt. Không trả lại khi rời mục. Bản cũ đọc tệp mới: bỏ hành động này |
| `stopRecording` (TG.2) | không có | Dừng bản ghi do `startRecording` mở, không hỏi lại. Không dừng bản ghi bấm tay |
| `showSlide` (TD.10, **chỉ Thao tác nhanh**) | `document` (bài hát hay bộ trình chiếu), `slide` (UUID), `runActions` (chỉ ghi khi `false`; vắng là `true`) | Đưa đúng trang đó lên như bấm thẻ (không đổi chương trình hay mục đang chọn); `runActions` thì chạy cả hành động riêng của trang, trừ `runMacro` (không lồng). Trang hay bài không còn thì bỏ và báo, các bước khác vẫn chạy. Trong `Slide.actions` và hành động của mục thì bị bỏ khi đọc (hành động theo trang không điều hướng). Bản cũ đọc tệp mới: bỏ bước này, phần còn lại giữ nguyên |

- Đọc khoan dung: phần tử có `type` lạ (bản Hệ thống mới hơn ghi) hoặc hỏng bị bỏ từng cái, phần còn lại vẫn đọc. Giá trị không hữu hạn bị bỏ.
- Mỗi trang tối đa 16 hành động và một `autoAdvance` (giữ cái đầu tiên); phần thừa bị bỏ khi đọc.

```json
{ "schemaVersion": 1, "id": "UUID", "name": "Bắt đầu giảng",
  "steps": [ { "type": "setLook", "target": "program", "look": "UUID" },
             { "type": "setTimer", "slot": 1, "setup": { "type": "countdown", "duration": 1800 } },
             { "type": "startTimer", "slot": 1 } ] }
```

- Thao tác nhanh: tối đa 32 bước; bước `runMacro` (không lồng nhau) và `autoAdvance` bị bỏ khi đọc. Bước `showSlide` chỉ có ở đây (TD.10); chạy trong lúc đang chạy hành động của trang thì bị bỏ, nên không tạo vòng lặp.
- Là của thư viện: không đi theo gói mang đi, không vào chỉ mục tìm kiếm; xoá vào thùng rác như tài liệu khác.

## 15. Bảng bấm nhanh (`quick-board.json`)

Từ TD.7. **Tệp mới ở gốc thư viện, không tăng `schemaVersion`, không có bước chuyển đổi.** Thư viện chưa có tệp thì bảng rỗng và Hệ thống không tạo tệp cho tới khi bạn ghim ô đầu tiên. Ghi nguyên tử, hoãn 1 giây như tài liệu khác.

```json
{ "schemaVersion": 1,
  "pinned": [ { "id": "UUID", "title": "Logo Hội Thánh", "target": { "type": "media", "media": "0123456789ab", "layer": "overlay" } },
              { "id": "UUID", "target": { "type": "slide", "document": "UUID", "slide": "UUID" } },
              { "id": "UUID", "target": { "type": "document", "document": "UUID" } },
              { "id": "UUID", "title": "Đếm ngược 5 phút", "target": { "type": "macro", "macro": "UUID" } } ] }
```

| `target.type` | Trường | Bấm ô |
| --- | --- | --- |
| `media` | `media`, `layer` (`background`, `overlay`, `audio`) | Ghim lên nền hoặc lớp phủ, hay phát lặp ở lớp Âm thanh. Bấm lần hai ô lớp phủ hoặc ô nhạc đang phát thì tắt |
| `slide` | `document` (bộ trình chiếu hoặc bài hát), `slide` | Lên đúng trang đó; không đổi chương trình hay mục đang chọn |
| `document` | `document` | Lên trang đầu (trang bật đầu tiên) của bài |
| `macro` | `macro` | Chạy Thao tác nhanh (mục 14) |
| `ledCountdown` | `slot` (khe Đồng hồ 1–4) | TB.5: đưa khối đếm ngược của khe lên LED với kiểu đã chọn cho khe; bấm lại khi khối đang hiện khe đó thì gỡ. Khe ngoài 1–4 thì bỏ riêng ô đó khi đọc; bản Hệ thống cũ cũng bỏ riêng ô này |
| `zoomRibbon` | (không) | TB.6: đưa Dải Zoom lên dưới LED, bấm lại thì gỡ. Chưa vào phòng Zoom bằng Cầu nối thì không làm gì. Bản Hệ thống cũ bỏ riêng ô này |

- `title` tuỳ chọn: vắng là lấy tên của đích.
- Thứ tự `pinned` là thứ tự ô; 9 ô đầu giữ phím `⌃1` đến `⌃9`. Ô còn trống được lấp bằng media của chương trình đang chạy (không ghi vào tệp).
- Đọc khoan dung: ô có `type` lạ, thiếu trường hay sai kiểu bị bỏ từng ô; mã ô trùng thì giữ ô đầu; quá 27 ô thì phần thừa bị bỏ; số ô bị bỏ ghi cảnh báo vào log.
- Tệp hỏng, cụt, 0 byte, hay do phiên bản Hệ thống mới hơn tạo: bảng rỗng, báo trong danh sách vấn đề của thư viện, bản trên đĩa được giữ ở `quick-board.json.bak` (đã có thì `quick-board.json.<thời điểm>.bak`); tệp gốc chỉ bị thay khi bạn lưu bảng.
- Tệp đổi ngoài Hệ thống (iCloud Drive, Dropbox) thì nạp lại; khi còn thay đổi chưa ghi thì giữ bản của bạn và ghi bản trên đĩa thành `quick-board.conflict-<thời điểm>.json`.
- Đích bị xoá khỏi thư viện: ô vẫn ở chỗ cũ, hiện mờ kèm dấu cảnh báo, bấm không làm gì.
- Là của thư viện: không đi theo gói mang đi, không vào chỉ mục tìm kiếm.

## 16. Khi phát hết (`media/<id>.json`, trường `endAction` và `hasAudio`)

Từ T1.19. **Thay đổi cộng thêm, không tăng `schemaVersion`, không có bước chuyển đổi:** hai trường tuỳ chọn của thông tin media; thiếu là `null`, `null` thì không ghi ra, nên tệp cũ đọc rồi ghi lại y nguyên. Bản Hệ thống cũ đọc tệp mới bỏ qua hai khoá lạ.

```json
{ "schemaVersion": 1, "id": "0123456789ab", "kind": "video", "originalName": "Dem-nguoc.mp4", "fileExtension": "mp4",
  "duration": 300, "hasAudio": true, "tags": [], "importedAt": "2026-12-02T10:00:00Z", "origin": { "kind": "copied" },
  "endAction": { "type": "cue", "mediaID": "fedcba987654" } }
```

| `endAction.type` | Trường | Khi video ghim ở Nền hoặc Lớp phủ phát hết |
| --- | --- | --- |
| `loop` | | Lặp (nền chuyển động) |
| `hold` | | Dừng ở khung cuối |
| `clear` | | Trả lớp: lớp mờ dần theo thời lượng xoá lớp; nền về theo trang, lớp phủ trống |
| `cue` | `mediaID` | Phát tiếp media này trên cùng lớp |

- `endAction` vắng: mặc định gợi ý, tính lúc chạy (không ghi xuống tệp). Video có tiếng hoặc dài hơn 90 giây: `hold`; còn lại (kể cả media nhập trước T1.19, chưa biết có tiếng): `loop`.
- `hasAudio`: video có rãnh tiếng, do Hệ thống đo khi nhập; vắng là chưa biết.
- Đọc khoan dung: `type` lạ (bản Hệ thống mới hơn ghi), thiếu `mediaID` hay sai kiểu thì `endAction` là `null`; `hasAudio` sai kiểu là `null`; tệp media vẫn đọc. `cue` trỏ về chính media đó là `loop`.
- Chỉ áp cho media ghim vào Nền hoặc Lớp phủ. Nền và phần tử video trong trang dùng `loop` sẵn có của chúng.
- `lookID` (T1.31, Cảnh đi kèm; cộng thêm như hai khoá trên): mã Cảnh đầu ra cho Màn LED khi media này lên Nền, Clip, Lớp phủ hoặc chiếu thẳng; media rời màn thì trả Cảnh trước. Thiếu hay hỏng là không có; chỉ ghi khi có. Media chỉ có tiếng không dùng khoá này.

## 17. Danh sách phát của khung Media (`media-playlists/<uuid>.json`)

Từ T1.21. **Thư mục mới, không tăng `schemaVersion`.** Bản Hệ thống cũ không đọc thư mục này; thư viện vẫn mở bình thường.

```json
{ "schemaVersion": 1, "id": "UUID", "name": "Nền thờ phượng", "defaultLayer": "background", "endBehavior": "perMedia",
  "items": [ "0123456789ab", "fedcba987654", "l-0123456789" ] }
```

| Trường | Giá trị |
| --- | --- |
| `name` | Tên, gọn khoảng trắng, tối đa 60 ký tự. Giao diện thêm số khi trùng tên danh sách khác **cùng ngăn** ("Nền 2"); ngăn khác trùng tên được |
| `defaultLayer` | **Ngăn của danh sách** (từ 2026-12-29): `background`, `clip`, `overlay`, `audio`. Danh sách chỉ hiện ở ngăn đó của khung Media. Vắng: danh sách rỗng chưa có ngăn (nhóm rỗng cũ), hiện ở mọi ngăn, thêm media đầu tiên thì nhận ngăn của media. (Trước 2026-12-29 trường này là "lớp mặc định" của công tắc "Bấm để lên", đã bỏ ở T1.23) |
| `endBehavior` | `perMedia` (theo Khi phát hết của từng media, mục 16), `playNext` (phát tiếp mục kế, hết danh sách thì dừng), `loopAll` (lặp cả danh sách). Vắng: `playNext` nếu `defaultLayer` là `audio`, còn lại `perMedia` |
| `items` | Mã media theo thứ tự, không trùng, tối đa 500 |

- Một media nằm trong nhiều danh sách được. Xoá danh sách (vào `.trash/`, có Hoàn tác) không xoá media. Media bị xoá khỏi thư viện thì mục vẫn giữ chỗ; khung Media hiện "Thiếu tệp", phát tiếp bỏ qua mục đó (và mục thiếu tệp trên đĩa) mà không dừng cả danh sách.
- Đọc khoan dung: `defaultLayer` hay `endBehavior` lạ (bản Hệ thống mới hơn ghi) thành mặc định; mục sai kiểu, trùng hay quá 500 bị bỏ từng mục, số mục bị bỏ ghi cảnh báo vào log; tệp gốc chỉ bị thay khi bạn lưu danh sách. Thiếu `name` hay `id`, JSON hỏng, `schemaVersion` mới hơn: tệp được báo trong danh sách vấn đề của thư viện, các danh sách khác vẫn đọc.
- **Chuyển "Nhóm" cũ (thẻ `tags` của media, T1.17):** lần đầu mở thư viện chưa có thư mục `media-playlists/`, mỗi tên thẻ thành một danh sách cùng tên, thứ tự theo tên tệp gốc (so như Finder); nhóm chỉ có âm thanh được lớp mặc định `audio`. Chỉ ghi tệp mới, không sửa `media/<mã>.json` (thẻ giữ nguyên) nên không có `.bak`. `id` tất định (`UUID(hashing: "media-playlist:<id thư viện>:<tên>")`), nên hai máy dùng chung thư viện đồng bộ cùng chuyển thì ra cùng tệp, không nhân đôi. Tệp được ghi vào thư mục tạm `.media-playlists.converting/` rồi đổi tên cả thư mục thành `media-playlists/`, nên lần mở bị ngắt giữa chừng thì lần sau chuyển lại đủ. Đã có thư mục thì không chuyển lại (xoá danh sách đã chuyển không làm nó quay về).
- **Tách theo ngăn (Phuoc 2026-12-29, `MediaPlaylistSplit`):** không đổi định dạng, không tăng `schemaVersion`; chỉ ghi lại `defaultLayer` và `items`. Lần đầu mở khung Media sau bản này, mỗi danh sách lẫn nhiều loại (hoặc chưa có ngăn mà có media) được tách một lần (cờ `media.playlists.splitByTab.<id thư viện>` trong cài đặt máy): danh sách giữ `id`, tên, `endBehavior`, ở lại ngăn đã đặt nếu còn media của ngăn đó, không thì ngăn có nhiều media nhất (bằng nhau thì ngăn có media đứng trước); media của mỗi ngăn khác chuyển sang danh sách **cùng tên** ở ngăn đó (đã có thì nối cuối, chưa có thì tạo với `id` tất định `UUID(hashing: "media-playlist-split:<id cũ>:<ngăn>")`), giữ thứ tự. Mục trỏ tới media đã xoá ở lại danh sách cũ. Danh sách đích đầy thì mục ở lại danh sách cũ. Trước khi ghi đè, bản cũ được giữ ở `media-playlists/<uuid>.json.bak` (bỏ qua khi đọc và khi theo dõi tệp); ghi bản sao lỗi thì không tách gì, lần mở sau thử lại. Ảnh chưa xếp ngăn trong các danh sách được đọc kênh trong suốt trước để ảnh logo vào Lớp phủ. Về sau, media đổi ngăn (hay thả, nhập nhầm ngăn) thì dời sang danh sách cùng tên ở ngăn mới theo cùng luật, không giữ `.bak` (chỉ dời, không mất mục).
- Tệp đổi ngoài Hệ thống (iCloud Drive, Dropbox) thì nạp lại; còn thay đổi chưa ghi thì giữ bản của bạn và ghi bản trên đĩa thành `<uuid>.conflict-<thời điểm>.json`, như tài liệu khác.
- Là của thư viện: không đi theo gói mang đi, không vào chỉ mục tìm kiếm.

## 18. Tệp cấu hình mang đi (`*.tccfg`, TC.1)

Tệp do "Xuất cấu hình…" tạo, không nằm trong thư viện. Lõi: `Packages/TrinhChieuCore/Sources/SettingsTransfer`.

- **Phần đầu** (JSON đọc được): `format` = `trinhchieu.settings`, `version` = 1, `kdf` = `PBKDF2-HMAC-SHA256`, `iterations` (mặc định 600.000; khi đọc chỉ nhận 100.000 đến 5.000.000), `salt` (16 byte, base64), `cipher` = `AES-256-GCM`, `nonce` (12 byte), `payload` (bản mã nối thẻ 16 byte).
- **Xác thực kèm (AAD):** `format|version|kdf|iterations|salt|cipher`, nên sửa tay phần đầu cũng làm hỏng thẻ.
- **Mật khẩu** chuẩn hoá NFC trước khi dẫn khoá, ít nhất 8 ký tự.
- **Thân** (sau giải mã): `SettingsBundle` JSON gồm `version`, `createdAt`, `sourceDevice`, `appVersion`, `entries`. Mỗi mục có `id` ổn định (`secret.<tên khoá>`, `defaults.<khoá UserDefaults>`, `app.<trường AppSettings>`), `group`, `title`, `value` (`string`, `bool`, `number`, `stringMap`, `json`) và `isSecret`. Mục hỏng hay mã lạ (bản mới hơn) bị bỏ riêng mục đó.
- **Không xuất** phần gắn với máy: màn gán vai, thư mục thư viện, thiết bị âm thanh, vị trí cửa sổ, cảnh đầu ra theo màn.
- **Khi nhập:** bảng chữ (bối cảnh buổi nhóm theo chương trình) gộp vào bảng đang có, tệp thắng; mẫu chữ gộp theo tên. Trước khi ghi, cấu hình hiện tại được xuất (cùng mật khẩu) vào `~/Library/Application Support/TrinhChieu/Sao lưu cấu hình/`.
- **Chỉ trong gói gửi máy dự phòng** (`GET /node/standby/settings`, không ra `.tccfg`): mục `standby.deviceSteps` là `{ "steps": [{ "device": UUID, "command": …, "delaySeconds"? }], "devices": […] }`. Thứ tự gửi là thứ tự mảng. `delaySeconds` (2026-12-22, cả trong `AppSettings.nodeHost.standby.deviceSteps`): 0, 1, 2, 3, 5 hay 10 giây chờ trước khi gửi lệnh đó; thiếu, hỏng là 0; số khác kẹp về lựa chọn kế trên; bằng 0 thì không ghi. Bản cũ bỏ qua trường này và gửi ngay, không cần chuyển đổi.
- Tăng `version` phần đầu khi đổi cách mã hoá; tăng `version` thân khi đổi nghĩa một mục cũ. Thêm mục mới không cần tăng.

## 19. Bố cục sân khấu đã lưu (`stage-presets.json`)

Từ TZ.10. **Tệp mới ở gốc thư viện, không tăng `schemaVersion`, không có bước chuyển đổi.** Thư viện chưa có tệp thì danh sách trống và Hệ thống không tạo tệp cho tới khi bạn lưu bố cục đầu tiên. Ghi nguyên tử, hoãn 1 giây như tài liệu khác.

```json
{ "schemaVersion": 1,
  "presets": [ { "id": "UUID", "name": "Phỏng vấn", "layout": "sideBySide", "stripEdge": "bottom",
                 "order": ["Mục sư An", "Bình"], "hidden": [], "spotlit": ["Mục sư An", "Bình"],
                 "hidesNoVideo": false, "followsSpeaker": false } ] }
```

| Trường | Ý nghĩa |
| --- | --- |
| `layout` | `grid` (Lưới), `spotlight` (Tiêu điểm), `spotlightStrip` (Tiêu điểm kèm dải), `sideBySide` (Cạnh nhau), `shareWithSpeaker` (Chia sẻ kèm người nói) |
| `stripEdge` | Cạnh của dải nhỏ: `bottom`, `right`, `top` |
| `order`, `hidden`, `spotlit` | **Tên hiện** của người dự (mã người dự đổi mỗi lần vào phòng). Tối đa 200 tên; `spotlit` tối đa 4 |
| `hidesNoVideo`, `followsSpeaker` | Ẩn người tắt camera; tiêu điểm tự theo người nói |
| `rowsNoVideo` | (2026-12-11, có thể thiếu) Người tắt camera ở Lưới: thiếu hoặc `true` là hàng thẻ tên ở mép dưới (mặc định), `false` là trong lưới như mọi người. Chỉ ghi `false`. Thay đổi cộng thêm, không tăng `schemaVersion` |
| `displayNames` | (TZ.12 đợt 2, có thể thiếu) Tên hiện người trực đặt, theo tên Zoom: `{ "iPhone của Lan": "Chị Lan" }`. Tối đa 200 cặp, mỗi tên tối đa 80 ký tự; cặp rỗng hay trùng nhau bị bỏ. Bản cũ không có trường này đọc thành rỗng; trường rỗng không ghi ra tệp |
| `motion` | (2026-12-10, có thể thiếu) Chuyển động và dáng ô lúc lưu: `{ "pace": "fast" \| "smooth" \| "slow", "style": "glide" \| "crossfade" \| "cut", "gap": "narrow" \| "medium" \| "wide", "corner": "square" \| "soft" \| "round" }`. Giá trị lạ về mặc định của trường đó (`smooth`, `glide`, `narrow`, `soft`). Thiếu là `null`, không ghi ra tệp; gọi lại bố cục không có trường này giữ chuyển động đang dùng. Thay đổi cộng thêm, không tăng `schemaVersion` |

- Gọi bố cục: người có tên trong bố cục mà chưa vào phòng thì giữ chỗ, vào sau về đúng chỗ và đúng ẩn hiện. Đang khoá sân khấu thì người mới vào không hiện.
- Tên bố cục: tối đa 80 ký tự, rỗng thành "Bố cục sân khấu", trùng thì thêm số ("Phỏng vấn 2"). Tối đa 50 bố cục.
- Đọc khoan dung: bố cục thiếu `id` hoặc sai kiểu bị bỏ từng cái; mã trùng giữ bố cục đầu; `layout` lạ (do bản mới hơn thêm) về Lưới; danh sách tên sai kiểu thành rỗng.
- Tệp hỏng, cụt, 0 byte, hay do phiên bản Hệ thống mới hơn tạo: danh sách trống, báo trong danh sách vấn đề của thư viện, bản trên đĩa được giữ ở `stage-presets.json.bak` (đã có thì `stage-presets.json.<thời điểm>.bak`); tệp gốc chỉ bị thay khi bạn lưu.
- Tệp đổi ngoài Hệ thống (iCloud Drive, Dropbox) thì nạp lại; khi còn thay đổi chưa ghi thì giữ bản của bạn và ghi bản trên đĩa thành `stage-presets.conflict-<thời điểm>.json`.
- Là của thư viện: không đi theo gói mang đi, không vào chỉ mục tìm kiếm.

## 20. Ngăn media (`media/<id>.json`, trường `role`)

Từ T1.23. **Thay đổi cộng thêm, không tăng `schemaVersion`, không có bước chuyển đổi, không cần `.bak`:** trường tuỳ chọn của thông tin media; thiếu là `null`, `null` thì không ghi ra, nên tệp cũ đọc rồi ghi lại y nguyên. Bản Hệ thống cũ đọc tệp mới bỏ qua khoá lạ.

```json
{ "schemaVersion": 1, "id": "0123456789ab", "kind": "image", "originalName": "Thong-bao.png", "fileExtension": "png",
  "tags": [], "importedAt": "2026-12-11T10:00:00Z", "origin": { "kind": "copied" }, "role": "clip" }
```

| `role` | Ngăn trong khung Media | Bấm thẻ thì lên |
| --- | --- | --- |
| `background` | Nền | Nền, dưới chữ, ghim qua các trang |
| `clip` | Clip | Clip, phủ kín trên chữ |
| `overlay` | Lớp phủ | Lớp phủ, trên cùng |

- `role` vắng: ngăn gợi ý, tính lúc chạy (không ghi xuống tệp). Ảnh có kênh trong suốt: `overlay`; ảnh khác: `background`; video có tiếng hoặc dài hơn 90 giây: `clip`; video còn lại: `background`.
- Âm thanh không có ngăn; `role` trong tệp âm thanh bị bỏ qua.
- Đọc khoan dung: giá trị lạ (bản Hệ thống mới hơn ghi) hoặc sai kiểu thì `role` là `null`; tệp media vẫn đọc.

## 21. Đèn (`lighting/`)

Từ TL.1 (target `Lighting`, `LightingCodec`). Từ TL.3, `LightingStore` (actor trong `Lighting`) đọc ghi thư mục này, không đi qua `LibraryStore`.

```
<thư viện>/lighting/rig.json                    LightRig: Giàn đèn
<thư viện>/lighting/profiles/<uuid>.json        FixtureProfile do người dùng tạo hoặc nhập (loại dựng sẵn không ghi ra tệp)
<thư viện>/lighting/scenes/<uuid>.json          LightScene: Cảnh đèn (TL.3)
<thư viện>/lighting/scenes/.trash/              Cảnh đã xoá, giữ 20 tệp mới nhất
```

Sổ trạng thái đèn (TL.3) không nằm trong thư viện mà theo máy, cùng thư mục với sổ buổi nhóm `show.json`: `~/Library/Application Support/TrinhChieu/Journal/lighting.json`, bản trước ở `lighting.prev.json` (bản thử dùng `Journal-<bundle id>`). Chỉ đọc ghi khi công tắc "Dùng điều khiển đèn" bật (TL.5).

Bản gọn (TL.5) không dùng `rig.routes`: đường xuất do máy quyết (dây USB-DMX lưu trong `AppSettings.lighting`, khoá `app.settings.v1`), luôn là Đường DMX 1. `rig.routes` trong tệp được giữ nguyên, không ghi đè.

JSON khoá sắp xếp, thụt lề, như các tài liệu khác. Mỗi loại tệp có `schemaVersion` riêng, hiện là 1, khung chuyển đổi `LightingMigration` (chưa có bước nào).

**`rig.json`** (rút gọn):

```json
{ "schemaVersion": 1, "id": "…", "name": "Hội trường chính",
  "fixtures": [ { "id": "…", "number": 1, "name": "RGB 1", "profileID": "6C1A0000-0000-4000-8000-000000000003",
                  "modeID": "6C1A0000-0000-4000-8001-000000030002", "address": { "universe": 1, "channel": 1 },
                  "invertPan": false, "invertTilt": false, "swapPanTilt": false, "keepsOnBlackout": false,
                  "plot": { "x": 0.25, "y": 0.1, "rotation": 180 } } ],
  "groups": [ { "id": "…", "name": "RGB", "members": [ { "fixtureID": "…" } ] } ],
  "routes": [ { "id": "…", "universe": 1, "isEnabled": true, "destination": { "kind": "enttecPro", "serial": "EN000001", "port": 1 } } ] }
```

| Trường | Ý nghĩa |
| --- | --- |
| `fixtures[].number` | Số đèn người dùng gõ, 1 trở lên, nên duy nhất (trùng là lỗi Nên sửa) |
| `fixtures[].address` | Đường DMX 1…63999 và kênh đầu 1…512; vắng là chưa gán địa chỉ (soạn được, không ra đèn) |
| `fixtures[].keepsOnBlackout` | Đèn hội trường: Tắt đèn không đụng tới |
| `fixtures[].plot` | Vị trí trên Sơ đồ sân khấu, x và y 0…1; vắng là chưa đặt |
| `groups[].members[].head` | Vắng là cả đèn; 0, 1… là một đầu của đèn nhiều đầu |
| `routes[].destination.kind` | `sacn` (`universe`, `unicastHost` tuỳ chọn, `priority` 0…200, mặc định 100), `artNet` (`host`, `portAddress` 0…32767), `enttecPro` (`serial`, `port` 1 hoặc 2) |

**`profiles/<uuid>.json`**: `schemaVersion`, `id`, `manufacturer`, `name`, `source` (`{ "kind": "user" }`, `builtIn`, `openFixtureLibrary` kèm `key`, `gdtf` kèm `fixtureTypeID`), `notes`, `modes[]`. Mỗi chế độ: `id`, `name`, `channelCount` 1…512, `headCount` 1 trở lên, `channels[]`. Mỗi kênh: `attribute` (chuỗi, ví dụ `dimmer`, `red`, `warmWhite`, `pan`), `head` (tuỳ chọn), `offset` (0 là kênh đầu), `fineOffset` (tuỳ chọn, kênh mịn 16 bit), `defaultValue` 0…1, `highlightValue` (tuỳ chọn), `snaps`, `inverted`, `ranges[]` (`from`, `to` 0…255, `name`, `kind` `fixed` hoặc `continuous`; rỗng thì không ghi).

- **Loại đèn dựng sẵn** (`BuiltInProfiles`, 11 loại, 22 chế độ) có mã cố định `6C1A0000-0000-4000-8000-0000000000NN`, chế độ `6C1A0000-0000-4000-8001-0000NNNNMMMM`. Không bao giờ đổi mã cũ, chỉ thêm loại mới vào cuối; có test ảnh chụp.
- **Đọc khoan dung:** phần tử hỏng của một danh sách (đèn, nhóm, đường xuất, chế độ, kênh) bị bỏ riêng phần tử đó; trường sai kiểu lấy mặc định; số ngoài khoảng bị kẹp. Mỗi chỗ tự sửa thành một `LightingDecodeNote` (đường dẫn trong tệp, lời tiếng Việt) để ghi nhật ký. Thiếu trường bắt buộc ở cấp tệp (`id`) thì cả tệp lỗi.
- **Thuộc tính lạ** (`attribute` bản mới hơn thêm) giữ nguyên chuỗi; **trường lạ ở cấp tệp** giữ lại khi ghi. Loại đích xuất lạ thì bỏ đường xuất đó kèm ghi chú.
- **Tệp của bản mới hơn** (`schemaVersion` lớn hơn bản hiểu được): báo lỗi "tệp của bản Hệ thống mới hơn", không đọc nửa chừng, không ghi đè. Thiếu `schemaVersion` thì coi là 1 kèm ghi chú. Khi đã có bước chuyển đổi, người gọi giữ bản `.bak` trước khi ghi đè (`LightingDecoded.migratedFrom`).
- JSON lồng quá 64 tầng bị từ chối trước khi phân tích (chống tràn ngăn xếp).

**`scenes/<uuid>.json`** (TL.3, `schemaVersion` 1):

```json
{ "fadeIn": 2,
  "fixtures": [ { "fixtureID": "…", "intensity": 0 } ],
  "groups": [ { "groupID": "…", "intensity": 0.8, "tone": { "white": 0.35 } },
              { "groupID": "…", "intensity": 0.4, "tone": { "color": { "blue": 0.2, "green": 0.6, "red": 1 } } } ],
  "id": "…", "name": "Giảng luận", "position": 2, "schemaVersion": 1, "stacking": "base" }
```

| Trường | Ý nghĩa |
| --- | --- |
| `stacking` | `base` (Cảnh đèn nền, mặc định) hoặc `overlay` (Cảnh đèn chồng); chuỗi lạ đọc thành `base` kèm ghi chú |
| `groups[]` | Một dòng mỗi Nhóm đèn, ghi phẳng `groupID`, `intensity` 0…1, `tone`; dòng trùng giữ dòng sau. Nhóm không nhắc tới thì giữ nguyên |
| `fixtures[]` | Sửa riêng một đèn (`fixtureID`, `head` tuỳ chọn), thắng dòng nhóm |
| `tone` | `{"color": {…}}` cho đèn màu, `{"white": t}` là Sắc trắng 0 ấm, 0,5 trung tính, 1 lạnh |
| `fadeIn`, `fadeOut` | Giây, 0…300; `fadeOut` vắng là bằng `fadeIn` |
| `rigID` | Giàn lúc soạn, chưa dùng để lọc |

Tệp cảnh hỏng chỉ mất đúng cảnh đó: tệp giữ dưới tên `<tên>.bak`, các cảnh khác vẫn nạp.

**`Journal/lighting.json`** (sổ, không phải tài liệu người dùng): `schemaVersion` 1, `savedAt` (ISO 8601), `rigID`, `base` và `overlays[]` (mỗi mục `sceneID`, `name`, `values[]` là mảng sắp xếp `{fixtureID, head, attribute, level | color}`, giá trị đã tính), `grandMaster`, `blackout`. Sổ ghi giá trị đã tính, không chỉ mã cảnh, nên khôi phục không phụ thuộc tệp cảnh. Không ghi cảnh nền cũ đang mờ ra, Xem thử trên đèn, Cảnh đèn chồng đang nhả. Ghi gộp trong 0,5 giây, ghi lại mỗi 15 phút khi đang có nguồn. Mở lại dưới 12 giờ: tự gửi lại trạng thái cuối, không mờ từ 0; cũ hơn hoặc ghi "ở tương lai" quá 5 phút: chỉ mời chạy lại. Tệp hỏng thì đọc `lighting.prev.json`.


## 22. Nền chuyển động (`media/<mã>.tcbg`, N7)

Một Nền chuyển động là một media loại `video` có tệp mô tả `media/<mã>.tcbg` thay cho tệp video. `media/<mã>.json` ghi như mọi media chép (`kind: "video"`, `fileExtension: "tcbg"`, `hasAudio: false`, `role: "background"`). Thay đổi chỉ cộng thêm: không tăng `schemaVersion` của tệp nào, không cần bước chuyển đổi, không cần `.bak`. Bản Hệ thống cũ gặp tệp này chỉ báo "không giải mã được" ở đúng lớp đó.

```json
{
  "dim" : 0.2,
  "depth" : 0.5,
  "grain" : 0.3,
  "palette" : [ "#0B1A2EFF", "#123B5CFF", "#1F6F8BFF" ],
  "schemaVersion" : 1,
  "seed" : 2,
  "speed" : 0.5,
  "stillOnBroadcast" : true,
  "style" : "drift"
}
```

| Khoá | Kiểu | Giá trị |
| --- | --- | --- |
| `style` | chuỗi | `drift` (Chuyển màu chậm), `glow` (Vầng sáng), `silk` (Vân lụa), `dust` (Bụi sáng). Kiểu lạ đọc thành `drift` |
| `palette` | mảng màu | 2 đến 4 màu, màu đầu là màu nền chính; rỗng dùng bộ màu mặc định, thừa thì cắt, kênh alpha bỏ qua |
| `speed` | số | 0...2, mặc định 0,5; 0 là đứng yên |
| `depth` | số | 0...1, mặc định 0,5 |
| `dim` | số | 0...0,8, mặc định 0,2 |
| `grain` | số | 0...1, mặc định 0,3 |
| `seed` | số nguyên không âm | mặc định 0 |
| `stillOnBroadcast` | bool | mặc định `true`: đứng yên (giây 12) trên Cửa sổ phát và hình gửi Zoom |

Giải mã khoan dung: khoá thiếu hoặc sai kiểu lấy mặc định, số ngoài biên bị kẹp. Tệp 0 byte, không phải đối tượng JSON, hoặc lớn hơn 64 KB là hỏng: thư viện vẫn mở, nền đó không có thông số và lớp của nó trống khi chiếu. Sáu nền dựng sẵn có mã cố định `7cb900000001` đến `7cb900000006` (`GeneratedBackground.builtIns`); thêm lại bộ dựng sẵn không ghi đè tệp đã có.

## 23. Mốc trên video (`media/<id>.json`, trường `cues`, N3b)

Trường tuỳ chọn `cues` của tệp media: tối đa 32 mốc. Không có mốc thì không ghi khoá. Chỉ cộng thêm: không tăng `schemaVersion`, không cần chuyển đổi hay `.bak`.

```json
"cues" : [
  { "id" : "…", "at" : 30, "fromEnd" : true, "label" : "Còn 30 giây", "enabled" : true,
    "effect" : { "type" : "stageMessage", "text" : "Ban hát chuẩn bị", "hold" : 10 } },
  { "id" : "…", "at" : 4, "label" : "", "enabled" : true, "everyLoop" : true,
    "effect" : { "type" : "runMacro", "macroID" : "…" } }
]
```

| Khoá | Ý nghĩa |
| --- | --- |
| `at` | Giây tính từ đầu clip; có `fromEnd: true` thì tính lùi từ cuối (cần thời lượng) |
| `label` | Nhãn trên dải tua, tối đa 60 ký tự |
| `effect.type` | `stageMessage` (`text` tối đa 200 ký tự, `hold` 3...120 giây, mặc định 10), `runMacro` (`macroID`), `nextSlide`, `nextItem` |
| `enabled` | Mặc định `true` |
| `everyLoop` | Clip lặp: chạy ở mọi vòng; không có khoá là chỉ vòng đầu |

Giải mã khoan dung: mốc hỏng hay kiểu việc lạ (bản Hệ thống mới hơn ghi) bị bỏ riêng, mốc khác giữ; thừa 32 mốc thì cắt. Mốc chạy theo đồng hồ trạng thái trong `ShowController` (`MediaCueRunner`), không vào sổ trạng thái: khôi phục sau crash thì mốc đã qua không chạy lại.

## 24. Nhịp trang (`timings/<uuid>.json`)

Thêm 2026-12-17 (TA.6, ĐC17). Loại tài liệu mới, không đổi tệp có sẵn nên không cần chuyển đổi; `schemaVersion` bắt đầu ở phiên bản hiện hành (1). Kiểu `PageTimingTrack`.

| Trường | Kiểu | Ghi chú |
| --- | --- | --- |
| `schemaVersion`, `id` | số, UUID | Bắt buộc |
| `presentationID` | UUID | Bộ trình chiếu của nhịp. Xoá bộ trình chiếu thì nhịp vào thùng rác cùng |
| `arrangementID` | UUID, không bắt buộc | Thứ tự hát lúc ghi |
| `mediaID` | mã media | Bản nhạc; Dọn media coi là đang dùng |
| `mediaDuration` | số, không bắt buộc | Giây; dùng để quấn vòng khi bản nhạc phát lặp |
| `cues` | mảng `{at, slideID, occurrence}` | `at` giây từ đầu bản nhạc (đã trừ độ trễ bấm), `occurrence` lần thứ mấy trang xuất hiện trong thứ tự hát (0 trở lên) |
| `recordedAt` | ngày giờ | |
| `name` | chuỗi, không bắt buộc | Tối đa 120 ký tự |

Đọc khoan dung: mốc có `at` âm, không phải số hay thiếu trường bị bỏ; mốc được sắp lại theo `at` (ổn định); quá 2 000 mốc thì cắt. Không vào chỉ mục tìm kiếm. Gói mang đi chứa nhịp của các bộ trình chiếu trong gói và bản nhạc của nhịp; nhập thì nhịp đi theo bộ trình chiếu (bộ được cấp mã mới thì nhịp trỏ theo), nhịp cùng mã khác nội dung được cấp mã mới.

