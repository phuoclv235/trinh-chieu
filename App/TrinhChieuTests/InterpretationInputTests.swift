import Testing

@testable import TrinhChieu

@Suite("Nguồn tiếng phiên dịch")
struct InterpretationInputTests {
    @Test("Nhãn kênh: số từ 1, kèm tên kênh nếu thiết bị có khai")
    func channelTitles() {
        let device = AudioInputDevice(
            uniqueID: "wing", name: "WING", channelCount: 4, channelNames: ["", "", "Lời nói"])
        #expect(device.channelTitle(0) == "Kênh 1")
        #expect(device.channelTitle(2) == "Kênh 3 · Lời nói")
        #expect(device.channelTitle(3) == "Kênh 4")
    }

    @Test("Cảnh báo khi thiết bị đã chọn đang rút hoặc không có kênh đã chọn")
    @MainActor func sourceWarnings() {
        let fine = MicrophoneCapture.Status(deviceName: "WING", usesFallback: false, channelMissing: false)
        #expect(InterpretationController.sourceWarning(fine) == nil)
        let unplugged = MicrophoneCapture.Status(deviceName: "MacBook", usesFallback: true, channelMissing: false)
        let unpluggedText = InterpretationController.sourceWarning(unplugged) ?? ""
        #expect(unpluggedText.contains("đang không cắm"))
        let noChannel = MicrophoneCapture.Status(deviceName: "MacBook", usesFallback: false, channelMissing: true)
        let noChannelText = InterpretationController.sourceWarning(noChannel) ?? ""
        #expect(noChannelText.contains("kênh 1"))
    }

    @Test("Ghi nhớ thiết bị và kênh đã chọn")
    @MainActor func capturesDefaults() {
        let input = CaptureInput(deviceUID: "wing", channel: 2)
        #expect(input != CaptureInput(deviceUID: nil, channel: 2))
        #expect(input == CaptureInput(deviceUID: "wing", channel: 2))
    }

    @Test("Đỉnh của khối mẫu: giá trị tuyệt đối, Int16.min không tràn")
    func peaks() {
        #expect(InterpretationController.peak(of: []) == 0)
        #expect(InterpretationController.peak(of: [3, -7, 5]) == 7)
        #expect(InterpretationController.peak(of: [.min, 10]) == .max)
    }
}
