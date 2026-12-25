# AgentLink: Kết nối Claude (máy chủ MCP), phần thuần

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không tự ghi; ứng dụng ghi `agent` (sự kiện của `AgentSocketServer` qua `onEvent`).

## Việc

Máy chủ MCP không qua mạng (TY.1, `plans/giai-doan-5/TY.1-ket-noi-claude-mcp.md`): Claude Desktop hay Claude Code chạy cầu `trinhchieu-mcp` (target `AgentRelay`), cầu nối ổ cắm Unix của ứng dụng; mỗi dòng JSON-RPC đi qua `AgentSession`. Phiên lo bắt tay (`2025-11-25`, `2025-06-18`, `2025-03-26`) và đời không bắt tay `2026-07-28`, kiểm theo thứ tự: công tắc tổng, bạn cho phép khách, công cụ có, nhóm quyền bật, hạn mức, đối số theo lược đồ, Khoá; rồi mới gọi `AgentToolHost` (ứng dụng cài đặt). Giao thức và công cụ: `docs/giao-thuc-ket-noi-claude.md`.

Độ bền: không ném lỗi ra ngoài, mọi bộ đệm có trần (dòng 1 MiB, độ lồng JSON 32, kết quả 64 KiB), dòng hỏng nhận lỗi JSON-RPC chứ không đóng phiên.

## Kiểu chính

`AgentSession`, `AgentSocketServer`, `AgentToolHost`, `AgentCall`, `AgentToolCatalog`, `AgentTool`, `AgentToolGroup`, `AgentShape`, `AgentLinkSettings`, `AgentGate`, `AgentToolOutcome`, `AgentRateLimiter`, `AgentHello`, `AgentHelloGuard`, `AgentToken`, `AgentLineFramer`, `AgentClientConfig`, `AgentJSON`, `AgentRelayClient`, `AgentRelayState`

## Tệp nguy hiểm

`AgentTool.swift`: tên công cụ và lược đồ là hợp đồng với khách; nhóm của công cụ quyết định quyền (đừng đưa công cụ đổi Màn LED vào nhóm khác `live`). `AgentSession.swift`: thứ tự kiểm quyền; đổi thì chạy `AgentGateTests`. `AgentHello.swift`: so mã thời gian hằng, chặn dò mã. `AgentRelayClient.swift`: cầu phát lại bắt tay khi nối lại và trả lỗi cho yêu cầu chờ; đổi thì chạy `AgentRelayClientTests`. `AgentSocketServer.swift`: quyền thư viện, ổ cắm, mã và kiểm người nối.

## Test

`Packages/TrinhChieuCore/Tests/AgentLinkTests/`: bắt tay, đời không bắt tay, JSON hỏng, quyền, Khoá, hạn mức với đồng hồ giả, gỡ mục chỉ của phiên, đối số sai từng kiểu, ghép cấu hình Claude Desktop, chuỗi rác hạt giống cố định.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `AgentCall.swift` | `AgentPlanItemRequest`, `AgentPreviewTarget`, `AgentCall`: Lời gọi công cụ đã kiểm đối số, có kiểu. |
| `AgentHello.swift` | `AgentHello`, `AgentToken`, `AgentHelloGuard`, `AgentLineFramer`: Dòng mã mở đầu kết nối ổ cắm, dòng từ chối `busyLine` khi đủ kết nối, mã 64 hex so thời gian hằng, chặn dò mã (5 lần sai thì ngưng 1 phút), tách dòng có trần 1 MiB. |
| `AgentInstall.swift` | `AgentPaths`, `AgentClientConfig`, `AgentRelayLogic`: Đường `agent/agent.sock`, `agent/token`; ghép mục `trinhchieu` vào cấu hình Claude Desktop không đụng mục khác; lệnh Claude Code; phần thuần của cầu. |
| `AgentJSON.swift` | `AgentJSON`: Giá trị JSON tuỳ ý của Kết nối Claude (TY.1): thân JSON-RPC, đối số công cụ, lược đồ. |
| `AgentLimits.swift` | `AgentRateLimiter`, `AgentLimits`, `AgentActivityEntry`, `AgentActivityLog`: Hạn mức theo cửa sổ trượt (20 lệnh/10 giây, Soạn 30/phút, Lên Màn LED 2/giây), hằng số trần, Hoạt động gần đây. |
| `AgentLinkText.swift` | `AgentLinkText`: Chữ của Kết nối Claude: lời báo cho Claude đọc lại cho bạn, chữ ở Cài đặt › Claude (PR 3). |
| `AgentLinkUIText.swift` | `AgentLinkUIText`: Chữ giao diện sinh ở `AgentLink` theo ngôn ngữ giao diện (TQ.1). |
| `AgentProtocol.swift` | `AgentProtocolVersion`, `AgentMetaKey`, `AgentRPCCode`, `AgentRPC`, `AgentClientInfo`, `AgentServerInfo`: Phiên bản giao thức MCP mà Kết nối Claude phục vụ (TY.1 mục 5). |
| `AgentRelayClient.swift` | `AgentRelayState`, `AgentRelayClient`: Cầu `trinhchieu-mcp` (phần chạy trên Linux được): nối ổ cắm (kiểm chủ, quyền tệp mã), lời chào, chép dòng hai chiều; nối lại thì phát lại `initialize` của khách và nuốt lời đáp (K5); ổ cắm đóng khi còn yêu cầu chờ thì trả `-32000` (K19), chữ "Đã đủ kết nối" khi Hệ thống báo `busy` (K14). |
| `AgentSchema.swift` | `AgentFieldKind`, `AgentField`, `AgentShape`, `AgentArgumentError`, `AgentDates`: Lược đồ đối số: một nguồn cho `inputSchema` gửi khách và bộ kiểm (khoá lạ bị từ chối, chuỗi có trần, UUID, ngày, giờ). |
| `AgentSession.swift` | `AgentSession`: Một kết nối MCP (TY.1 mục 5): đọc từng dòng JSON-RPC, trả các dòng trả lời. |
| `AgentSocketServer.swift` | `AgentSocketServer`, `ResultBox`, `AgentSessionExecutor`: Máy nghe ổ cắm Unix (TY.1 PR 2): thư mục 0700, ổ cắm và mã 0600, kiểm người nối cùng người dùng, lời chào có mã, tối đa 4 kết nối (quá trần gửi dòng `busy` rồi đóng), luồng nhận không thoát vì lỗi `accept` thoáng qua (K15), mỗi kết nối một luồng và một phiên. |
| `AgentTool.swift` | `AgentToolGroup`, `AgentToolName`, `AgentTool`, `AgentToolCatalog`: Nhóm quyền (Đọc, Soạn, Xem trước, Lên Màn LED tắt sẵn), tên và danh mục 15 công cụ kèm lược đồ, `annotations`. |
| `AgentToolHost.swift` | `AgentLinkSettings`, `AgentGate`, `AgentApproval`, `AgentToolOutcome`, `AgentPlanItemRef`, `AgentToolHost`: Cài đặt (tắt sẵn), cổng trước mỗi lệnh, lời cho phép khách, kết quả công cụ, giao thức `AgentToolHost` ứng dụng cài đặt. |

<!-- /ban-do:tep -->
