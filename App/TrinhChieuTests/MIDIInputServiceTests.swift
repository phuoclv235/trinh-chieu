import Foundation
import Testing

@testable import TrinhChieu

@Suite("Mở bàn MIDI ở nền")
struct MIDIInputServiceTests {
    @Test("start trả về ngay, không chờ midiserver trên luồng gọi")
    @MainActor func startReturnsImmediately() {
        let service = MIDIInputService(handler: { _ in })
        let began = ProcessInfo.processInfo.systemUptime
        service.start()
        let took = ProcessInfo.processInfo.systemUptime - began
        // Chỉ xếp việc vào hàng: rộng tay cho máy CI bận, vẫn xa mức 0,5 đến 1,5 giây khi gọi đồng bộ.
        #expect(took < 0.1)
        service.stop()
        #expect(!service.isOpenAfterPendingWork)
    }

    @Test("Bật tắt dồn dập: chạy đúng thứ tự, cuối cùng đóng hẳn, không sập")
    @MainActor func rapidToggleEndsClosed() {
        let service = MIDIInputService(handler: { _ in })
        for _ in 0..<20 {
            service.start()
            service.start()
            service.stop()
        }
        #expect(!service.isOpenAfterPendingWork)
        service.start()
        // Máy không có dịch vụ MIDI thì client không mở được; có thì phải mở đúng một lần, gọi lại không đổi.
        let opened = service.isOpenAfterPendingWork
        service.start()
        #expect(service.isOpenAfterPendingWork == opened)
        service.stop()
        #expect(!service.isOpenAfterPendingWork)
    }
}
