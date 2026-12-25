# Giao thức Kết nối Claude (máy chủ MCP, TY.1)

Claude Desktop hay Claude Code chạy cầu `trinhchieu-mcp` như một máy chủ MCP stdio. Cầu nối ổ cắm Unix của Hệ thống; mọi việc MCP nằm ở `AgentSession` (target `AgentLink`). Không có cổng mạng nào. Đặc tả: `plans/giai-doan-5/TY.1-ket-noi-claude-mcp.md`.

Tên công cụ, tên trường và mã lý do dưới đây là hợp đồng với khách MCP. Thêm được; đổi tên là thay đổi phá vỡ.

## Đường nối

| Chặng | Khung | Bảo vệ |
| --- | --- | --- |
| Khách → `trinhchieu-mcp` | stdio, mỗi thông điệp JSON-RPC một dòng (UTF-8, `\n`) | Khách chạy cầu bằng quyền người dùng |
| Cầu → Hệ thống | `~/Library/Application Support/TrinhChieu/agent/agent.sock`, cùng khung dòng | Thư mục `0700`, ổ cắm `0600`, kiểm uid máy gọi; dòng đầu `{"agentLink":1,"token":"<64 hex>"}` lấy từ `agent/token` (`0600`) |

Dòng vào tối đa 1 MiB (quá thì đóng kết nối), JSON lồng tối đa 32 tầng (sâu hơn là `-32700`). Tối đa 4 kết nối cùng lúc: kết nối đúng mã mà quá trần nhận một dòng `{"agentLink":1,"error":"busy"}` rồi bị đóng; cầu không chuyển dòng này cho khách mà trả `-32000` "Đã đủ 4 kết nối Claude cùng lúc…" cho yêu cầu đang chờ. Sai mã, hay đang ngưng nhận: đóng im lặng. Sai mã 5 lần trong 1 phút: ngưng nhận 1 phút. Tắt công tắc: ổ cắm và tệp mã bị xoá, kết nối đóng; yêu cầu đang chờ nhận `-32000` ngay, cầu trả `-32000` cho từng yêu cầu tới khi nối lại được.

Nối lại: mỗi lần nối là một phiên mới ở Hệ thống. Cầu nhớ dòng `initialize` và `notifications/initialized` của khách và gửi lại trước yêu cầu đầu tiên của lần nối mới; `initialize` phát lại mang `id` `"trinhchieu-mcp-replay-N"` và lời đáp của nó không tới khách. Khách không phải khởi động lại sau khi tắt bật công tắc, Đổi mã hay mở lại app.

## Phiên bản

| Đời | Phiên bản | Cách mở |
| --- | --- | --- |
| Bắt tay | `2025-11-25`, `2025-06-18`, `2025-03-26` | `initialize` rồi `notifications/initialized`. Bản khách xin không có: trả `2025-11-25` |
| Không bắt tay | `2026-07-28` | Mỗi yêu cầu mang `_meta["io.modelcontextprotocol/protocolVersion"]`; có `server/discover`; kết quả mang `"resultType":"complete"`. Bản lạ: `-32022` kèm `data.supported`, `data.requested` |

## Phương thức

| Phương thức | Trả |
| --- | --- |
| `initialize` | `protocolVersion`, `capabilities: {"tools":{"listChanged":false}}`, `serverInfo` (`trinhchieu`), `instructions`. Lần hai: `-32600` |
| `ping` | `{}` (được gọi trước `initialize`) |
| `server/discover` | `supportedVersions`, `capabilities`, `instructions`, `_meta.serverInfo` |
| `tools/list` | Công cụ của các nhóm đang bật |
| `tools/call` | `content` (một khối chữ tiếng Việt), `structuredContent`, `isError` |
| Thông báo (`notifications/…`) | Không trả lời |
| Khác | `-32601` |

`tools/list`, `tools/call` trước `initialize` (đời bắt tay): `-32600`. Mảng (batch): `-32600`. JSON hỏng: `-32700` với `id: null`.

### Lỗi giao thức và lỗi công cụ

| Trường hợp | Trả |
| --- | --- |
| Công tắc tổng tắt | `-32000` "Hệ thống chưa mở hoặc chưa bật Kết nối Claude…" |
| Đang chờ bạn bấm Cho phép / bạn đã Từ chối | `-32000` kèm lời báo |
| Công cụ không có | `-32602` |
| Nhóm quyền tắt | `isError: true`, `structuredContent.reason = "permission"` |
| Quá hạn mức (20 lệnh/10 giây; Soạn 30/phút; Lên Màn LED 2/giây) | `isError: true`, `reason = "rate-limited"` |
| Đối số sai lược đồ | `isError: true`, `reason = "bad-arguments"`, lời báo chỉ trường sai (`items[2].id: bắt buộc`) |
| Đang Khoá (mọi nhóm trừ Đọc) | `isError: true`, `reason = "locked"` |
| Gỡ mục không do phiên thêm | `isError: true`, `reason = "not-added-here"` |
| Hệ thống không làm (đích không còn…) | `isError: true`, `reason` do ứng dụng đặt (`unavailable`, `not-found`) |
| `go_live` khi Xem trước không còn là nội dung Claude vừa đưa lên bằng `preview` | `isError: true`, `reason = "preview-changed"` |

Chữ trong `content` tối đa 64 KiB; `structuredContent` quá 256 KiB thì thay bằng `{"truncated":true}`.

## Công cụ

| Tên | Nhóm | Đối số |
| --- | --- | --- |
| `get_status` | Đọc | không |
| `search_library` | Đọc | `query` (≤ 200), `kinds` (`song`, `media`, `theme`, `plan`), `limit` (1–50, mặc định 20) |
| `get_song` | Đọc | `id` |
| `get_scripture` | Đọc | `reference` (≤ 80), `translation`. Gửi tối đa 60 câu đầu |
| `list_plans` | Đọc | `from`, `to` (`yyyy-MM-dd`). Không có cả hai: hôm nay tới 30 ngày tới theo giờ máy |
| `get_plan` | Đọc | `id` |
| `create_plan` | Soạn | `title` (≤ 120), `date`, `start` (`HH:mm`) |
| `add_plan_items` | Soạn | `planID`, `items` (1–30; `kind`: `song` + `id`, `scripture` + `reference`/`translation`, `media` + `mediaID`, `header` + `text`, `note` + `text`; `minutes` 1–180 trừ `note`), `position` |
| `move_plan_item` | Soạn | `planID`, `itemID`, `position` |
| `remove_plan_item` | Soạn | `planID`, `itemID` (chỉ mục phiên này thêm) |
| `create_song` | Soạn | `title`, `lyrics` (≤ 20 000; dòng `//` ngăn Việt, Anh), `author` |
| `preview` | Xem trước | `target`: `kind` `plan_item` + `planID`, `itemID`; `song` + `id`; `scripture` + `reference`; `media` + `mediaID` |
| `go_live` | Lên Màn LED | `slideIndex` (từ 0). Chỉ đưa đúng nội dung Claude vừa `preview`; người trực đổi Xem trước thì `preview-changed` |
| `next_slide`, `previous_slide` | Lên Màn LED | không |

Mọi lược đồ có `additionalProperties: false`; trường không dùng với `kind` đã chọn cũng bị từ chối. Mọi công cụ có `annotations.destructiveHint: false`, `openWorldHint: false`; nhóm Đọc có `readOnlyHint: true`.

## Cấu hình khách

Claude Desktop (`~/Library/Application Support/Claude/claude_desktop_config.json`, Hệ thống ghi giúp sau khi hỏi và giữ bản `.bak`):

```json
{ "mcpServers": { "trinhchieu": { "command": "/Applications/TrinhChieu.app/Contents/Helpers/trinhchieu-mcp", "args": [] } } }
```

Claude Code: `claude mcp add trinhchieu -- /Applications/TrinhChieu.app/Contents/Helpers/trinhchieu-mcp`.
