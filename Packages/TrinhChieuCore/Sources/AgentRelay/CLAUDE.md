# AgentRelay: cầu `trinhchieu-mcp`

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống; lỗi in ra stderr (khách MCP hiện ở nhật ký máy chủ của họ), không bao giờ in mã.

## Việc

Chương trình nhỏ Claude Desktop, Claude Code chạy như máy chủ MCP stdio (TY.1 mục 4.12). Chỉ là vòng đọc stdin quanh `AgentRelayClient` (target `AgentLink`, test được trên Linux): nối `agent.sock`, gửi dòng mã `AgentHello`, chép dòng hai chiều; nối lại thì phát lại `initialize` của khách (K5); ổ cắm đóng khi còn yêu cầu chờ thì trả `-32000` (K19); Hệ thống báo `busy` thì lỗi "Đã đủ … kết nối" (K14). Kiểm ổ cắm là ổ cắm thật của đúng người dùng, tệp mã chỉ chủ đọc được. Chưa nối được: trả lỗi `-32000` cho từng yêu cầu (`AgentRelayLogic.unavailableReply`). Biến `TRINHCHIEU_AGENT_DIR` đổi thư mục để thử. Đóng gói vào `Contents/Helpers` ở PR 2.

## Kiểu chính

Không có kiểu riêng; cầu dùng AgentRelayClient của module AgentLink.

## Test

`AgentLinkTests/AgentRelayClientTests.swift`: cầu với máy chủ ổ cắm thật (nối lại, quá trần, đóng giữa chừng) và sổ `AgentRelayState`; `AgentTransportTests.relayRepliesOnlyToRequests`. Thử tay trên Linux: dựng ổ cắm giả bằng Python, chạy `swift run --package-path Packages/TrinhChieuCore trinhchieu-mcp` với `TRINHCHIEU_AGENT_DIR`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `main.swift` | Vòng đọc stdin chuyển từng dòng cho `AgentRelayClient`, ghi stdout từng dòng trọn. |

<!-- /ban-do:tep -->
