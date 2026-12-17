import CoreModel
import Foundation
import Metal
import Synchronization
import Testing

@testable import RenderEngine

/// Camera giả (TV.1 PR 2b): đổi danh sách thiết bị giữa chừng để thử cắm, rút, đổi cổng mà không cần camera thật.
private final class FakeCameras: CameraDeviceProviding {
    private let list = Mutex<[CameraCandidate]>([])

    func set(_ candidates: [CameraCandidate]) {
        list.withLock { $0 = candidates }
    }

    func candidates() -> [CameraCandidate] {
        list.withLock { $0 }
    }

    func formats(uniqueID: String) -> [CameraFormat] {
        candidates().contains { $0.uniqueID == uniqueID } ? [.preferred] : []
    }
}

/// Giám sát camera với bản giả: các nhánh không cần mở phiên thật (chưa cắm, chưa được phép, liệt kê).
@MainActor
@Suite("Camera: giám sát với thiết bị giả", .enabled(if: hasMetal))
struct CameraSupervisorTests {
    private let fx30 = CameraCandidate(uniqueID: "usb-1", modelID: "UVC 054c:0d9f", name: "Sony FX30")

    private func make(_ fake: FakeCameras, authorized: Bool) throws -> CameraCaptureSupervisor {
        let device = try #require(MTLCreateSystemDefaultDevice())
        return CameraCaptureSupervisor(hub: InputFrameHub(), device: device, provider: fake, authorized: { authorized })
    }

    private func cameraList(_ identity: CameraIdentity) -> (InputSourceList, InputSourceID) {
        let id = InputSource.newCameraID()
        let source = InputSource(id: id, name: "Camera bục giảng", kind: .camera(identity))
        return (InputSourceList(sources: [source]), id)
    }

    /// Chờ tới khi `condition` đúng (tối đa 2 giây): việc bắt đầu chạy trong một Task riêng.
    private func wait(_ condition: () -> Bool) async {
        for _ in 0..<40 where !condition() {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test("Liệt kê đi qua bản giả: rút hết thì rỗng")
    func listsThroughProvider() async throws {
        let fake = FakeCameras()
        fake.set([fx30])
        let supervisor = try make(fake, authorized: true)
        #expect(await supervisor.candidates() == [fx30])
        fake.set([])
        #expect(await supervisor.candidates().isEmpty)
    }

    @Test("Camera cần mà chưa cắm: chờ vì chưa có thiết bị, không treo, không có định dạng đang chạy")
    func unpluggedWaits() async throws {
        let fake = FakeCameras()
        let supervisor = try make(fake, authorized: true)
        let (list, id) = cameraList(fx30.identity)
        supervisor.sources = list
        supervisor.setDemand([id])
        await wait { supervisor.status(of: id) == .waiting(.noTarget) }
        #expect(supervisor.status(of: id) == .waiting(.noTarget))
        #expect(supervisor.runningFormat(of: id) == nil)
        await supervisor.stopAll()
    }

    @Test("Chưa được phép dùng camera: báo chưa được phép, kể cả khi thiết bị có cắm")
    func notPermitted() async throws {
        let fake = FakeCameras()
        fake.set([fx30])
        let supervisor = try make(fake, authorized: false)
        let (list, id) = cameraList(fx30.identity)
        supervisor.sources = list
        supervisor.setDemand([id])
        await wait { supervisor.status(of: id) == .waiting(.notPermitted) }
        #expect(supervisor.status(of: id) == .waiting(.notPermitted))
        await supervisor.stopAll()
    }

    @Test("Thôi cần camera đang chờ: trạng thái được gỡ")
    func demandDropped() async throws {
        let fake = FakeCameras()
        let supervisor = try make(fake, authorized: true)
        let (list, id) = cameraList(fx30.identity)
        supervisor.sources = list
        supervisor.setDemand([id])
        await wait { supervisor.status(of: id) == .waiting(.noTarget) }
        supervisor.setDemand([])
        await wait { supervisor.status(of: id) == nil }
        #expect(supervisor.status(of: id) == nil)
        await supervisor.stopAll()
    }
}
