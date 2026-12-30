import Foundation
import Testing

@testable import MediaImport

@Suite("PPTXConverter (TN.1)")
struct PPTXConverterTests {
    @Test("Tiến trình con quá hạn bị dừng, trả kết quả hết hạn, không treo")
    func timesOut() async throws {
        let start = Date()
        let result = try await PPTXConverter.run(
            URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"], timeout: .milliseconds(300))
        #expect(result.timedOut)
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test("Tiến trình xong thì trả mã thoát và chữ in ra")
    func finishes() async throws {
        let result = try await PPTXConverter.run(
            URL(fileURLWithPath: "/bin/echo"), arguments: ["xin chào"], timeout: .seconds(10))
        #expect(!result.timedOut)
        #expect(result.status == 0)
        #expect(result.output.contains("xin chào"))
    }

    @Test("Tiến trình cháu còn giữ ống sau khi tiến trình thoát: vẫn trả mã thoát và chữ đã in, không treo")
    func grandchildHoldsPipe() async throws {
        let start = Date()
        let result = try await PPTXConverter.run(
            URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "echo xong; sleep 30 &"], timeout: .seconds(20))
        #expect(!result.timedOut)
        #expect(result.status == 0)
        #expect(result.output.contains("xong"))
        #expect(Date().timeIntervalSince(start) < 10)
    }

    @Test("Công cụ không có: lỗi chạy, không sập")
    func missingTool() async {
        await #expect(throws: (any Error).self) {
            _ = try await PPTXConverter.run(
                URL(fileURLWithPath: "/khong/co/cong-cu"), arguments: [], timeout: .seconds(1))
        }
    }

    @Test("Thông báo lỗi tiếng Việt có tên tệp và gợi ý")
    func messages() {
        #expect(PPTXConvertError.noConverter(filename: "a.pptx").message.contains("Keynote"))
        #expect(PPTXConvertError.permissionDenied(filename: "a.pptx", app: "Keynote").message.contains("Tự động hoá"))
        #expect(PPTXConvertError.timedOut(filename: "a.pptx", app: "Keynote").message.contains("a.pptx"))
    }
}
