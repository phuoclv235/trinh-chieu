# App/Agent: Kết nối Claude, phần ứng dụng

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** `agent`.

## Việc

Tầng Mac của TY.1 (`plans/giai-doan-5/TY.1-ket-noi-claude-mcp.md`, PR 2): `AgentLinkService` mở `AgentSocketServer` (lõi `AgentLink`) ở `~/Library/Application Support/TrinhChieu/agent/`, mỗi kết nối một `AgentSession`; `AppAgentToolHost` chuyển lời gọi sang luồng chính. Công cụ thư viện chạy ở lõi `AgentLibrary` (chương trình đang mở đi qua `editPlan`, nên có `⌘Z`); công cụ trình chiếu ở `AgentShowTools` đi cùng đường phím (`send`, `perform(_:origin: .agent)`), Xem trước là `selectItem`, Màn LED không đổi. Cầu `trinhchieu-mcp` dựng ở `App/project.yml` (target `trinhchieu-mcp`, chép vào `Contents/Helpers`).

PR 2 chưa có giao diện: bật bằng `-agentLink YES` lúc mở app, khách được cho phép luôn. PR 3: `AppSettings.agentLink`, thẻ "Claude muốn kết nối", Cài đặt › Claude theo mẫu `design/settings-claude.html`.

## Kiểu chính

`AgentLinkService`, `AppAgentToolHost`, `AgentShowTools`

## Tệp nguy hiểm

`AgentShowTools.swift`: mọi việc đổi Màn LED phải đi qua `send`/`perform` (Khoá, Tập dượt áp như phím); quyền "Lên Màn LED" do phiên kiểm trước.

## Test

Lõi: `Packages/TrinhChieuCore/Tests/AgentLinkTests/AgentSocketServerTests.swift` (ổ cắm thật), `Tests/AgentLibraryTests/`. Mac: thử tay mục 10 của đặc tả.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AgentLinkService.swift` | `AgentLinkService`, `AppAgentToolHost`: Kết nối Claude (TY.1 PR 2): mở ổ cắm Unix `agent/agent.sock` cho cầu `trinhchieu-mcp`, chạy công cụ trên thư viện và trình chiếu. |
| `AgentShowTools.swift` | `AgentShowTools`: Công cụ trình chiếu của Kết nối Claude (TY.1 PR 2): tình trạng, đưa lên Xem trước, lên Màn LED, sang trang. |

<!-- /ban-do:tep -->
