import Foundation
import Testing

@testable import CoreModel

struct ZoomJoinErrorTests {
    @Test("Lỗi 63 (phòng của tài khoản Zoom khác, 1/1/2027): nói rõ nguyên nhân, việc cần làm, không bảo thử nối lại")
    func externalMeeting() throws {
        let text = try #require(ZoomSessionStatus.failed(.sdk(code: 63)).message)
        #expect(text.contains("tài khoản Zoom khác"))
        #expect(text.contains("Client ID"))
        #expect(!text.contains("Thử nối lại"))
        #expect(text.hasSuffix("(lỗi 63)"))
    }

    @Test("Mã vào phòng hay gặp đều có lời riêng kèm số; mã lạ giữ lời chung có số")
    func knownCodes() {
        for code in [50, 60, 61, 62, 63, 64, 82, 88, 89, 500, 501, 502, 503, 504, 505, 506, 1143] {
            let text = ZoomJoinError.message(for: code)
            #expect(text?.hasSuffix("(lỗi \(code))") == true, "mã \(code)")
            #expect(text?.contains("  ") == false, "mã \(code)")
        }
        #expect(ZoomJoinError.message(for: 7777) == nil)
        #expect(ZoomSessionStatus.failed(.sdk(code: 7777)).message == "Zoom báo lỗi 7777. Thử nối lại.")
    }

    @Test("Mã dưới 35 trùng số giữa hai bảng lỗi SDK: không đoán, giữ lời chung")
    func ambiguousLowCodes() {
        for code in 0..<35 {
            #expect(ZoomJoinError.message(for: code) == nil, "mã \(code)")
        }
    }
}
