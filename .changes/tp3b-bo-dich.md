minor
Phiên dịch: bộ dịch Claude Haiku (`ClaudeTranslator`) gọi API Messages của Anthropic, thời hạn 3 giây mỗi cụm, tối đa 4 yêu cầu cùng lúc, hàng đợi bỏ cụm cũ khi dồn ứ, thử lại khi 429 hoặc lỗi máy chủ, tự nối lại khi mất mạng, báo khoá sai; đồng hồ chi phí theo token; công cụ thử tay `translate-probe`.
