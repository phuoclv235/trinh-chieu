# AgentRelay: cầu `trinhchieu-mcp`

Bản đồ của module này. Tra theo triệu chứng ở `docs/ban-do-ma.md`. Thêm, xoá, đổi tên tệp thì chạy `scripts/ban-do.py --sync` rồi sửa mô tả.

**Mã nhật ký:** không ghi nhật ký hệ thống; lỗi in ra stderr (khách MCP hiện ở nhật ký máy chủ của họ), không bao giờ in mã.

## Việc

Chương trình nhỏ Claude Desktop, Claude Code chạy như máy chủ MCP stdio (TX.1 mục 4.12). Chỉ chép dòng giữa stdin/stdout và ổ cắm `agent.sock`; gửi dòng mã `AgentHello` trước. Kiểm ổ cắm là ổ cắm thật của đúng người dùng, tệp mã chỉ chủ đọc được. Chưa nối được: trả lỗi `-32000` cho từng yêu cầu (`AgentRelayLogic.unavailableReply`). Biến `TRINHCHIEU_AGENT_DIR` đổi thư mục để thử. Đóng gói vào `Contents/Helpers` ở PR 2.

## Kiểu chính

`Relay`

## Test

Phần thuần test ở `AgentLinkTests` (`AgentInstallTests.relayRepliesOnlyToRequests`). Thử tay trên Linux: dựng ổ cắm giả bằng Python, chạy `swift run --package-path Packages/TrinhChieuCore trinhchieu-mcp` với `TRINHCHIEU_AGENT_DIR`.

## Tệp

<!-- ban-do:tep -->

| Tệp | Nội dung |
| --- | --- |
| `main.swift` | `Relay`: Vòng đọc stdin, nối ổ cắm (kiểm chủ và quyền tệp), gửi dòng mã, luồng chép ổ cắm ra stdout, nối lại ở yêu cầu kế. |

<!-- /ban-do:tep -->
