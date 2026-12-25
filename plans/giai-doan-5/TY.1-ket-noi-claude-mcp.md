# TY.1 Kết nối Claude (máy chủ MCP)

Đặc tả code. Người viết: Opus 5.5 theo khung đã thống nhất với coordinator, 22/12/2026. Trạng thái: **dự thảo, chờ Phuoc duyệt mẫu giao diện** (`design/settings-claude.html`). PR 1 lõi Linux làm ngay, không đụng giao diện.

## 1. Kết luận

Hệ thống mở một máy chủ MCP (Model Context Protocol) **không qua mạng**: một chương trình nhỏ đi kèm ứng dụng (`trinhchieu-mcp`) được Claude Desktop hay Claude Code chạy qua stdio, và chỉ nói chuyện với Hệ thống qua một ổ cắm Unix trong thư mục riêng của người dùng. Claude tìm bài, đọc Kinh Thánh, soạn chương trình buổi nhóm và đưa mục lên **Xem trước**. Mặc định **tắt hẳn**; khi bật, Claude **không bao giờ** đưa gì lên Màn LED trừ khi bạn bật riêng quyền "Lên Màn LED", và quyền đó vẫn bị Khoá chặn.

Nguồn yêu cầu: khuyến nghị số 3 trong bản so sánh phần mềm hàng đầu ngày 20/12 (thread so sánh); coordinator giao 22/12 kèm ràng buộc "tắt sẵn, không tự đưa lên LED, bảo mật tốt nhất, repo công khai, tìm mã nguồn mở trước".

## 2. Mã nguồn mở đã xét

| Lựa chọn | Giấy phép | Kết quả |
| --- | --- | --- |
| SDK Swift chính thức `modelcontextprotocol/swift-sdk` (cập nhật 22/12/2026, ~75 000 dòng) | MIT, đang chuyển Apache 2.0 | **Không dùng ở đợt này.** Cần `swift-tools-version 6.2.3` (CI và container đang 6.1.3), kéo theo 5 gói ngoài (swift-nio, swift-crypto, swift-log, swift-system, Yams) chưa có trong danh sách duyệt ở `docs/kien-truc.md` mục 6. Ta chỉ cần 6 phương thức JSON-RPC qua stdio |
| Máy chủ MCP viết bằng TypeScript hay Python (SDK chính thức) | MIT | Không dùng: phải nhúng Node hay Python vào gói ứng dụng đã ký và notarize, thêm bề mặt tấn công và dung lượng |
| Tự viết theo đặc tả MCP, đối chiếu SDK Swift | Mã của dự án | **Chọn.** Khoảng 1 200 dòng trong target lõi `AgentLink`, không thêm thư viện. Danh sách phiên bản giao thức, mã lỗi, khoá `_meta` lấy đúng như `Sources/MCP/Base/Versioning.swift`, `MetaKeys.swift`, `Error.swift` của SDK để khớp khách thật |

Khi CI lên Swift 6.2 và Phuoc duyệt thêm thư viện, có thể thay phần giao thức bằng SDK chính thức mà không đổi `AgentToolHost` (mục 5).

## 3. Ba phương án kết nối

| Phương án | Ưu | Khuyết |
| --- | --- | --- |
| **A. Cầu stdio + ổ cắm Unix (chọn)** | Không mở cổng mạng nào. Ổ cắm quyền `0600` trong thư mục `0700`, kiểm uid máy gọi, thêm mã bí mật. Claude Desktop và Claude Code đều chạy được máy chủ stdio | Chỉ dùng được trên chính máy Mac đang chạy Hệ thống |
| B. Đường `/mcp` (Streamable HTTP) trên máy chủ web nội bộ cổng 8717 | Dùng được từ máy khác | Máy chủ web đang nghe cả mạng nội bộ; phải thêm kiểm `Origin`, chống DNS rebinding, mã Bearer; ai nghe lén Wi-Fi lấy được mã |
| C. Đường `/mcp` chỉ nghe `127.0.0.1` cổng riêng | Không ra mạng | Mọi tiến trình trên máy, kể cả trang web mở trong trình duyệt (DNS rebinding), gõ được cổng; vẫn cần mã |

Khuyến nghị A. B, C ghi vào `docs/de-xuat.md` cho khi cần điều khiển từ máy khác.

## 4. Bảo mật và phạm vi mạng

1. **Không mạng.** Không cổng TCP hay UDP, không Bonjour. `trinhchieu-mcp` không gọi mạng.
2. **Tắt sẵn.** Công tắc "Cho Claude kết nối" mặc định tắt. Khi tắt: không có ổ cắm, không có tệp mã, mọi kết nối đang mở bị đóng ngay.
3. **Ổ cắm.** `~/Library/Application Support/TrinhChieu/agent/agent.sock`. Thư mục tạo với quyền `0700`; ổ cắm `0600`. Trước khi `bind`: nếu đường đó là liên kết mềm hay không thuộc uid hiện tại thì từ chối và báo. Máy nghe kiểm uid máy gọi bằng `getpeereid` (`LOCAL_PEERCRED`), khác uid thì đóng.
4. **Mã bí mật.** 32 byte ngẫu nhiên (`SecRandomCopyBytes`), 64 chữ số hex, ở `agent/token` quyền `0600`. Đổi mã mỗi lần bật công tắc và khi bấm "Đổi mã". Dòng đầu tiên của mỗi kết nối phải là `{"agentLink":1,"token":"<mã>"}`; so bằng phép so thời gian hằng; sai thì đóng, không trả lời gì; sai 5 lần trong 1 phút thì ngừng nhận 1 phút. Mã không vào nhật ký, không vào `.tccfg`, không vào repo.
5. **Người dùng duyệt khách.** Lần đầu một khách (`clientInfo.name` như "claude-ai", "claude-code") kết nối trong một lần mở ứng dụng, màn điều khiển hiện thẻ "Claude muốn kết nối" với Cho phép / Từ chối; trong lúc chờ mọi lệnh trả lỗi `-32000` "Chờ bạn cho phép trên máy". Ô "Luôn cho phép khách này" lưu danh sách ở `AppSettings.agentLink.trustedClients`. Tên khách do khách tự khai, chỉ để bạn thấy, không phải ranh giới bảo mật; ranh giới là uid và mã.
6. **Quyền theo nhóm** (mỗi công cụ thuộc một nhóm, mục 6):

| Nhóm | Mặc định khi bật | Cho làm |
| --- | --- | --- |
| Đọc | Bật | Tìm thư viện, đọc bài, Kinh Thánh, chương trình, trạng thái |
| Soạn | Bật | Tạo chương trình mới, thêm, dời mục; tạo bài hát mới từ lời; gỡ mục chỉ khi chính khách đó thêm trong lần kết nối này |
| Xem trước | Bật | Đưa một mục lên Xem trước (`ShowCommand.selectItem`), không đổi Màn LED |
| Lên Màn LED | **Tắt** | Lên màn trang đang xem trước, sang trang, lùi trang. Không có Xoá lớp, Xoá hết |

7. **Khoá thắng tất cả.** Đang Khoá: chỉ nhóm Đọc chạy; Soạn, Xem trước, Lên Màn LED trả `{"result":"ignored","reason":"locked"}`. Đang Tập dượt, Lên Màn LED chỉ đổi đầu ra tập dượt như bấm tay.
8. **Không bao giờ có công cụ** xoá hay sửa bài đã có, xoá chương trình, đổi Cài đặt, Zoom, đèn, phiên dịch, ghi hình, đọc đường dẫn tệp, đọc Keychain, chạy macro.
9. **Giới hạn.** Dòng vào tối đa 1 MiB (quá thì đóng kết nối). Tối đa 4 kết nối cùng lúc (sửa 25/12, trước là 2: Claude Desktop giữ hai cầu, thêm Claude Code là kết nối thứ ba bị treo); kết nối đúng mã mà quá trần nhận dòng `{"agentLink":1,"error":"busy"}` rồi bị đóng, cầu trả `-32000` "Đã đủ 4 kết nối Claude cùng lúc…" ngay cho yêu cầu đang chờ (sai mã vẫn đóng im lặng như mục 4). Mỗi kết nối 20 lệnh trong 10 giây; nhóm Soạn 30 lệnh mỗi phút; nhóm Lên Màn LED 2 lệnh mỗi giây. Kết quả tối đa 64 KiB chữ (cắt và ghi `truncated: true`). Mọi đối số kiểm theo lược đồ: khoá lạ bị từ chối, chuỗi có trần (tên 120, lời bài 20 000, truy vấn 200 ký tự), UUID phải đúng dạng.
10. **Hoàn tác và vết.** Mọi thay đổi của nhóm Soạn ghi một bước Hoàn tác "Hoàn tác: Claude thêm 3 mục". Mỗi lệnh ghi vào "Hoạt động gần đây" (200 dòng cuối, trong bộ nhớ) và nhật ký mã module `agent` (chỉ tên công cụ, kết quả, thời gian; không ghi lời bài hay câu truy vấn).
11. **Nội dung là dữ liệu.** Lời bài, ghi chú lấy từ web có thể chứa câu như lệnh. Hướng dẫn gửi cho Claude (`instructions`) nói rõ đó là dữ liệu; nhưng biện pháp thật là quyền Lên Màn LED tắt sẵn và không có công cụ phá huỷ.
12. **Cầu `trinhchieu-mcp`.** Nằm ở `TrinhChieu.app/Contents/Helpers/`, ký cùng Developer ID, hardened runtime. Chỉ chép dòng giữa stdin/stdout và ổ cắm; tự đọc mã từ tệp; trước khi nối kiểm ổ cắm thuộc uid hiện tại và không phải liên kết mềm. Hệ thống chưa mở hay chưa bật: mỗi yêu cầu nhận lỗi `-32000` "Hệ thống chưa mở hoặc chưa bật Kết nối Claude", cầu thử nối lại ở yêu cầu kế. Cầu nhớ dòng `initialize` và `notifications/initialized` của khách; nối lại (tắt bật công tắc, Đổi mã, mở lại app) thì gửi lại hai dòng đó trước yêu cầu đầu tiên (`id` của `initialize` phát lại là `trinhchieu-mcp-replay-N`, lời đáp bị cầu giữ lại), nên khách không phải khởi động lại. Hệ thống đóng ổ cắm khi còn yêu cầu chờ: từng yêu cầu nhận `-32000` ngay, không chờ hết hạn (sửa 25/12, K5, K14, K19).

## 5. Kiến trúc

```
Claude Desktop / Claude Code
   │ stdio, JSON-RPC từng dòng
trinhchieu-mcp (target AgentRelay)
   │ ổ cắm Unix 0600 + dòng mã
App: AgentLinkServer (App/TrinhChieu/Agent, PR 2)
   │ mỗi dòng
AgentSession (lõi AgentLink): bắt tay, phiên bản, kiểm quyền, giới hạn, kiểm đối số
   │
AgentToolHost (giao thức; ứng dụng cài đặt bằng LibraryStore, ShowController, ComposeAssistant)
```

Lõi `AgentLink` (Linux, test được) phụ thuộc `CoreModel`; không đụng mạng, không đụng tệp. Ứng dụng gọi `AgentSession.handle(line:) async -> [String]`.

### Giao thức

- Bắt tay (đời có `initialize`): `2025-11-25`, `2025-06-18`, `2025-03-26`. Khách xin bản khác thì trả bản mới nhất ta có (theo đặc tả). Trước `initialize`, mọi yêu cầu trừ `ping` trả `-32600`.
- Đời không bắt tay `2026-07-28`: yêu cầu mang `_meta["io.modelcontextprotocol/protocolVersion"]`; có `server/discover`; kết quả mang `resultType: "complete"`. Bản trong `_meta` không có trong danh sách: `-32022` kèm `data.supported`.
- Phương thức: `initialize`, `notifications/initialized`, `ping`, `server/discover`, `tools/list`, `tools/call`, `notifications/cancelled` (bỏ qua). Còn lại `-32601`. Mảng (batch) `-32600`.
- `tools/call` lỗi nghiệp vụ trả kết quả `isError: true` (Claude đọc được lý do), lỗi đối số theo lược đồ cũng vậy; lỗi giao thức mới dùng mã JSON-RPC.
- Kết quả công cụ có cả `content` (chữ tiếng Việt ngắn) và `structuredContent` (JSON), kèm `outputSchema` ở `tools/list`.
- `annotations`: `readOnlyHint` cho nhóm Đọc; `destructiveHint: false`, `idempotentHint` theo công cụ; `openWorldHint: false` cho mọi công cụ.

## 6. Công cụ

| Công cụ | Nhóm | Việc | Ánh xạ |
| --- | --- | --- | --- |
| `get_status` | Đọc | Đang mở chương trình nào, mục và trang đang Xem trước, đang lên Màn LED, Khoá, Đóng băng, Tập dượt, quyền đang bật | `ShowState`, `RemoteStateMapper` |
| `search_library` | Đọc | Tìm bài hát, media, mẫu trình bày, chương trình (không dấu, số thánh ca) | `LibraryStore.search(_:kinds:)` |
| `get_song` | Đọc | Tên, tác giả, các đoạn và chữ từng trang | `LibraryStore` |
| `get_scripture` | Đọc | Chữ một đoạn Kinh Thánh, mặc định bản 1925 (`vi1925`), tối đa 60 câu | `Scripture` |
| `list_plans` | Đọc | Chương trình từ ngày đến ngày (mặc định 30 ngày tới) | `LibraryStore` |
| `get_plan` | Đọc | Các mục của một chương trình | `ServicePlan` |
| `create_plan` | Soạn | Tạo chương trình mới (tên, ngày, giờ bắt đầu) | `LibraryStore.save(_:)` |
| `add_plan_items` | Soạn | Thêm tối đa 30 mục: bài hát, Kinh Thánh, media, tiêu đề, ghi chú; vị trí tuỳ chọn | `ServicePlanItem` |
| `move_plan_item` | Soạn | Dời một mục tới vị trí mới | |
| `remove_plan_item` | Soạn | Gỡ một mục **do khách này thêm trong lần kết nối này** | |
| `create_song` | Soạn | Tạo bài hát mới từ lời dán (chia trang như Trợ lý soạn, song ngữ bằng `//`), không bao giờ ghi đè bài cũ | `LyricsComposer.compose` |
| `preview` | Xem trước | Đưa một mục chương trình, bài hát, đoạn Kinh Thánh hay media lên Xem trước | `ShowCommand.selectItem` |
| `go_live` | Lên Màn LED | Lên màn trang số N của thứ đang Xem trước | `ShowCommand.goLive` |
| `next_slide`, `previous_slide` | Lên Màn LED | Sang trang, lùi trang | `ControlAction.next`, `.previous` |

Khi một nhóm tắt, công cụ của nhóm đó **không có** trong `tools/list` (Claude không thử), và nếu khách vẫn gọi thì trả `isError` "Bạn chưa bật quyền …". Đổi quyền khi đang nối: phiên dùng quyền mới ngay ở lệnh kế (không gửi `list_changed` ở đợt này, `listChanged: false`).

## 7. Giao diện (mẫu `design/settings-claude.html`, Phuoc duyệt A như mẫu 2026-12-23)

Mẫu xem được: https://claude.ai/artifact/2bnmyUAye9vEhKfXiizmDh (A thang quyền, đề xuất; B hai công tắc; C từng công cụ).

- Cài đặt › **Claude** (mục mới ở thanh bên, sau "Từ xa"): công tắc tổng; bốn hàng quyền (Lên Màn LED có viền cảnh báo và chữ "Claude sẽ đổi được thứ hội chúng thấy"); khách đã cho phép (tên, lần cuối thấy, Gỡ); "Thêm vào Claude Desktop" (ghi mục `trinhchieu` vào `claude_desktop_config.json` sau khi hỏi, giữ bản `.bak`), "Chép lệnh cho Claude Code" (`claude mcp add trinhchieu -- …/trinhchieu-mcp`); "Đổi mã"; Hoạt động gần đây.
- Thẻ "Claude muốn kết nối" trên màn điều khiển (Cho phép / Từ chối / ô Luôn cho phép).
- Chấm "Claude" trên thanh công cụ khi có khách đang nối, sáng nhẹ khi đang chạy lệnh; bấm mở bảng nhỏ: việc gần đây, Ngắt.
- Thay đổi Claude vừa làm ở Chương trình nháy viền tím một lần và có nhãn nhỏ "Claude" cạnh mục mới tới khi bạn bấm vào mục.

## 8. Chia PR

| PR | Nơi | Nội dung |
| --- | --- | --- |
| 1 | Linux | Target `AgentLink` (giao thức, phiên, công cụ, lược đồ, quyền, giới hạn, hoạt động, chữ hiển thị), target thực thi `AgentRelay` (`trinhchieu-mcp`), test với host giả và kịch bản bắt tay thật; `docs/giao-thuc-ket-noi-claude.md`; thuật ngữ |
| 2 | Linux + Mac | Lõi: `AgentSocketServer` (ổ cắm Unix, test bằng ổ cắm thật trên Linux), target `AgentLibrary` (công cụ thư viện chạy trên `LibraryStore`, test trên Linux). Mac: `App/TrinhChieu/Agent` (`AgentLinkService`, `AppAgentToolHost`, `AgentShowTools`), đóng gói `trinhchieu-mcp` vào `Contents/Helpers` (XcodeGen), khoá thử `-agentLink YES`. Lệch ban đầu có chủ ý: phần thư viện chuyển xuống lõi để test được trên Linux |
| 3 | Mac | Giao diện theo mẫu đã duyệt (Cài đặt › Claude, thẻ cho phép nổi góc trên phải, không chặn phím), `AppSettings.agentLink`, bỏ cờ `-agentLink`. Hoàn tác có sẵn từ PR 2 (`editPlan`) |
| 4 | Mac | Chấm "Claude" trên thanh công cụ và nhãn "Claude" cạnh mục mới ở Chương trình: mẫu chưa vẽ hai chỗ này, cần mẫu riêng trước khi code |

## 9. Test

- Bắt tay ba bản; bản lạ; đời `2026-07-28` có và thiếu `_meta`; batch; JSON hỏng; dòng quá trần; gọi trước `initialize`.
- Mỗi công cụ: đối số thiếu, thừa khoá, sai kiểu, chuỗi quá trần, UUID hỏng; nhóm tắt; Khoá; giới hạn tốc độ (đồng hồ giả).
- `remove_plan_item` từ chối mục không do phiên thêm.
- Chuỗi rác hạt giống cố định 500 dòng: không treo, không sập, luôn trả JSON hợp lệ hoặc im lặng với thông báo.
- Mã: so thời gian hằng, sai 5 lần thì chặn.

## 10. Thử tay (PR 2, PR 3)

1. Cài đặt › Claude: công tắc tắt; trong Terminal `ls ~/Library/Application\ Support/TrinhChieu/agent` không có `agent.sock`.
2. Bật công tắc, bấm "Thêm vào Claude Desktop", mở lại Claude Desktop: thấy máy chủ `trinhchieu`.
3. Hỏi Claude "Soạn chương trình Chúa Nhật này: thánh ca 1, Giăng 3:16, bài Ân điển diệu kỳ": thẻ cho phép hiện; bấm Cho phép; chương trình mới có 3 mục, nhãn "Claude".
4. ⌘Z: chương trình trở lại như trước.
5. Hỏi "đưa Giăng 3:16 lên xem trước": Xem trước đổi, Màn LED không đổi.
6. Hỏi "lên màn đi": Claude báo chưa có quyền; Màn LED không đổi.
7. Bật Khoá, hỏi thêm mục: Claude báo đang Khoá.
8. Tắt công tắc khi Claude đang nối: Claude Desktop báo lỗi ở lệnh kế; `agent.sock` và `token` biến mất.

## 11. Giả định (tự quyết, đổi được)

- Tên hiển thị "Claude" cho mục Cài đặt, dù khách MCP khác cũng nối được; tên trong code trung tính `AgentLink`.
- Nhóm Soạn và Xem trước bật sẵn khi bật công tắc tổng; chỉ Lên Màn LED tắt sẵn.
- Danh sách khách tin cậy lưu theo máy, không vào `.tccfg`.
- Chưa có Resources, Prompts, thông báo `list_changed`, tác vụ dài (tasks) của MCP.

## Cần xác nhận

- Phuoc duyệt mẫu `design/settings-claude.html` (cổng giao diện).
- Có giữ quyền "Lên Màn LED" không, hay bỏ hẳn khỏi đợt này.
