# App/Agent: Kết nối Claude, phần ứng dụng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `agent`.

## Việc

Tầng Mac của TY.1 (`plans/giai-doan-5/TY.1-ket-noi-claude-mcp.md`, PR 2): `AgentLinkService` mở `AgentSocketServer` (lõi `AgentLink`) ở `~/Library/Application Support/TrinhChieu/agent/`, mỗi kết nối một `AgentSession`; `AppAgentToolHost` chuyển lời gọi sang luồng chính. Công cụ thư viện chạy ở lõi `AgentLibrary` (chương trình đang mở đi qua `editPlan`, nên có `⌘Z`; chương trình mới, bài mới, chương trình không mở ghi vào `AgentUndo`, cũng `⌘Z`); công cụ trình chiếu ở `AgentShowTools` đi cùng đường phím (`send`, `perform(_:origin: .agent)`), Xem trước là `selectItem`, Màn LED không đổi. Cầu `trinhchieu-mcp` dựng ở `App/project.yml` (target `trinhchieu-mcp`, chép vào `Contents/Helpers`).

Bật tắt, nhóm quyền, khách "Luôn cho phép" ở `AppSettings.agentLink` (không ra `.tccfg`), sửa ở Cài đặt › Claude (`App/TrinhChieu/Settings/AgentSettingsTab.swift`, mẫu `design/settings-claude.html` phương án A, Phuoc duyệt 2026-12-23). Khách mới: `AgentLinkService.approval` trả `.pending` và đặt `pendingClient` (khách mới khác đến lúc thẻ đang hỏi thì vào hàng `waitingClients`, hiện ngay sau khi bạn trả lời thẻ trước), màn điều khiển hiện `AgentApprovalCard` (nổi, không chặn phím); Cho phép một lần giữ tới khi thoát, "Luôn cho phép" ghi vào cài đặt. Nút "Thêm vào Claude Desktop" ghi `claude_desktop_config.json` (giữ `.bak`) qua `AgentClientConfig`.

## Kiểu chính

`AgentLinkService`, `AppAgentToolHost`, `AgentShowTools`, `AgentUndo`

## Tệp nguy hiểm

`AgentShowTools.swift`: mọi việc đổi Màn LED phải đi qua `send`/`perform` (Khoá, Tập dượt áp như phím); quyền "Lên Màn LED" do phiên kiểm trước. `go_live` chỉ đưa đúng `lastPreview` (K18).

## Test

Lõi: `Packages/TrinhChieuCore/Tests/AgentLinkTests/AgentSocketServerTests.swift` (ổ cắm thật), `Tests/AgentLibraryTests/`. Mac: thử tay mục 10 của đặc tả.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AgentApprovalCard.swift` | `AgentApprovalCard`: Thẻ "… muốn kết nối" ở góc trên bên phải màn điều khiển (TY.1 PR 3, mẫu `design/settings-claude.html` tình huống "Thẻ cho phép"). |
| `AgentLinkService.swift` | `AgentLinkService`, `AppAgentToolHost`: Kết nối Claude (TY.1): mở ổ cắm Unix `agent/agent.sock` cho cầu `trinhchieu-mcp`, chạy công cụ trên thư viện và trình chiếu. |
| `AgentShowTools.swift` | `AgentShowTools`: Công cụ trình chiếu của Kết nối Claude (TY.1 PR 2): tình trạng, đưa lên Xem trước, lên Màn LED, sang trang. |
| `AgentUndo.swift` | `AgentUndo`, `AppEnvironment` (mở rộng): Thay đổi gần nhất Claude làm ngoài chương trình đang mở (K7): chương trình mới, bài mới, sửa một chương trình không mở; `⌘Z` ở Trực tiếp gỡ qua `UndoSlot.agent`, không gỡ thứ đang lên Màn LED, không đè bước sửa của bạn sau đó. |
| `WindowOverflowReader.swift` | `WindowOverflowReader`: đo phần màn Trực tiếp tràn quá mép phải cửa sổ, để thẻ xin kết nối lùi vào cho nút Cho phép không bị cắt ở bề rộng 1180. |

<!-- /ban-do:tep -->
