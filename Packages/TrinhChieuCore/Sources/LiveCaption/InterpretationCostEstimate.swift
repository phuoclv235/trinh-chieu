import Foundation

/// Ước chi phí mỗi giờ phiên dịch cho Cài đặt › Phiên dịch › Dịch vụ (mẫu TP.4m `settings-translation.html`).
///
/// Hai phần khác nhau:
/// - **Nhận dạng tiếng nói** tính theo thời lượng tiếng gửi đi, nên lấy từ bảng giá công khai.
/// - **Dịch** tính theo số chữ, tuỳ buổi nói nhiều hay ít, nên đo từ buổi gần nhất (tiền token Claude chia thời lượng).
///
/// Số ước, không phải hoá đơn: không gồm thuế, phí ngân hàng, mức miễn phí hay giảm giá của tài khoản.
public enum InterpretationCostEstimate {
    /// Giá nhận dạng mỗi phút tiếng gửi đi, USD, theo model.
    ///
    /// Nguồn: bảng giá Gemini API, mục "Gemini 3.5 Transcribe Live", gói trả phí
    /// (https://aistudio.google.com/docs/pricing, tra ngày 2026-12-30): vào 3,50 USD mỗi triệu token (khoảng
    /// 0,005 USD mỗi phút tiếng), ra 21 USD mỗi triệu token (khoảng 0,004 USD mỗi phút chữ), tổng Google ghi
    /// "khoảng 0,009 USD mỗi phút". App gửi tiếng liên tục suốt lúc phiên dịch bật (cả lúc nghỉ dịch vì bài hát),
    /// nên lấy đủ 60 phút mỗi giờ. Model khác chưa có giá thì trả `nil` (giao diện ghi "chưa có giá").
    public static func recognitionUSDPerMinute(model: String) -> Double? {
        switch model {
        case "gemini-3.5-transcribe-live": 0.009
        default: nil
        }
    }

    /// Ngày tra giá nhận dạng ở trên, để giao diện ghi rõ.
    public static let recognitionPriceCheckedOn = "2026-12-30"

    public static func recognitionUSDPerHour(model: String) -> Double? {
        recognitionUSDPerMinute(model: model).map { $0 * 60 }
    }

    /// Buổi ngắn hơn mức này không đủ để ước theo giờ (vài câu thử làm số lệch xa).
    public static let minimumMeasuredDuration: TimeInterval = 10 * 60

    /// Tiền dịch mỗi giờ từ một buổi đã đo; `nil` khi buổi quá ngắn hay số không hợp lệ.
    public static func translationUSDPerHour(sessionCostUSD: Double, duration: TimeInterval) -> Double? {
        guard duration >= minimumMeasuredDuration, sessionCostUSD.isFinite, sessionCostUSD >= 0 else { return nil }
        return sessionCostUSD / duration * 3600
    }

    /// Cộng hai dịch vụ khi cả hai đã có số.
    public static func totalUSDPerHour(recognition: Double?, translation: Double?) -> Double? {
        guard let recognition, let translation else { return nil }
        return recognition + translation
    }
}
