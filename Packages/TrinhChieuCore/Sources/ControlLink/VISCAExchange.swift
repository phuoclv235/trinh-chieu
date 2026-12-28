import CoreModel
import Foundation

/// Luật một lượt gửi lệnh VISCA (TV.4 mục 5, 6), thuần để test trên Linux; bộ gửi mạng ở ứng dụng
/// (`App/TrinhChieu/Control/VISCALink.swift`) chỉ làm theo.
///
/// Một lệnh có thể là nhiều khung (``VISCACommand/stop`` là hai). Mỗi khung gửi đi rồi chờ lời đáp tới khi
/// ``step(after:retried:)`` trả ``Step/done``; không chờ "xong" (camera tới vị trí có khi vài giây).
public enum VISCAExchange {
    /// Việc kế tiếp sau một lời đáp.
    public enum Step: Sendable, Hashable {
        /// Camera đã nhận khung này: gửi khung kế.
        case done
        /// Kiểu Sony báo sai số thứ tự: gửi khung đặt lại, đưa số thứ tự về 0, gửi lại khung này một lần.
        case resetAndRetry
        /// Bỏ lượt này, báo lỗi.
        case failed(Failure)
        /// Lời đáp không liên quan (lời "xong" của lệnh trước, "đã đặt lại", rác): chờ tiếp tới hạn.
        case wait
    }

    /// Lỗi camera báo về, đã gom theo cách xử lý.
    public enum Failure: Sendable, Hashable {
        /// Sai cú pháp hay khung hỏng: thường là chọn nhầm hãng (kiểu khung) ở Cài đặt.
        case wrongFormat
        /// Camera đang bận (đầy bộ đệm, hay không làm được lúc này): thử lại sau.
        case busy
        /// Vẫn sai số thứ tự sau khi đã đặt lại.
        case sequence
        /// Mã lỗi khác.
        case rejected(code: UInt8)
    }

    /// Việc kế tiếp sau lời đáp `reply`. `retried`: khung này đã được gửi lại một lần sau khi đặt lại số thứ tự.
    public static func step(after reply: VISCAReply, retried: Bool) -> Step {
        switch reply {
        case .ack, .completion:
            return .done
        case .error(let code):
            switch code {
            // 04: lệnh bị huỷ (lệnh dừng cắt ngang lệnh quay): đúng ý, không phải lỗi.
            case 0x04: return .done
            case 0x02: return .failed(.wrongFormat)
            case 0x03, 0x41: return .failed(.busy)
            default: return .failed(.rejected(code: code))
            }
        case .sequenceError:
            return retried ? .failed(.sequence) : .resetAndRetry
        case .messageError:
            return .failed(.wrongFormat)
        case .controlAck, .unknown:
            return .wait
        }
    }

    /// Địa chỉ được phép gửi VISCA (không mật khẩu, không mã hoá): chỉ mạng nội bộ hay tên `.local` (TV.4 mục 6).
    public static func allows(host: String) -> Bool {
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.count <= 253 else { return false }
        return WebPagePolicy.isLocal(host: trimmed)
    }

    /// Câu báo (theo ngôn ngữ giao diện, ``UIText``) cho từng lỗi (Cài đặt › Thiết bị, cảnh báo nhẹ ở màn điều khiển).
    public static func message(for failure: Failure) -> String {
        switch failure {
        case .wrongFormat: return UIText.t("camera không hiểu lệnh (kiểm lại Hãng ở Cài đặt › Thiết bị)")
        case .busy: return UIText.t("camera đang bận, thử lại sau")
        case .sequence: return UIText.t("camera không nhận số thứ tự lệnh")
        case .rejected(let code): return UIText.s("camera báo lỗi %@", String(format: "%02X", code))
        }
    }
}
