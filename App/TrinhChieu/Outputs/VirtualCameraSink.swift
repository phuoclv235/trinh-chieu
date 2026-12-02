import CoreMedia
import CoreMediaIO
import CoreVideo
import Foundation
import os

/// Phía ứng dụng của camera ảo (TZ.2): tìm thiết bị "Hệ thống: Camera ảo" bằng API C của CoreMediaIO, mở luồng nhận và
/// đẩy khung của vòng vẽ bề mặt vào hàng đợi của luồng đó.
///
/// Mọi trạng thái nằm sau `lock`. Không có hàm nào chạy trên luồng chính: `poll()` gọi từ hàng đợi nền mỗi giây,
/// `send(_:time:)` gọi từ hàng đợi của `SurfaceLoop`. Tiện ích tắt hay gỡ giữa chừng thì lần `poll()` sau tự mở lại.
final class VirtualCameraSink: @unchecked Sendable {
    /// Kết quả một lần dò.
    struct Probe: Equatable, Sendable {
        /// Thiết bị có trong danh sách camera của hệ thống.
        var devicePresent: Bool
        /// Số phần mềm đang mở camera (theo thuộc tính tuỳ biến của tiện ích).
        var clients: Int
    }

    private let lock = NSLock()
    private var deviceID: CMIOObjectID?
    private var streamID: CMIOStreamID?
    private var queue: CMSimpleQueue?
    private var droppedFrames = 0
    /// Mốc (nano giây, `DispatchTime`) khung cuối được nhận vào hàng đợi, và lần cuối hàng đợi đầy.
    private var lastAccepted: UInt64 = 0
    private var lastFull: UInt64 = 0
    /// Hàng đợi đầy liên tục quá thời hạn này mà không nhận khung nào: tiện ích không lấy khung (ví dụ tiện ích vừa
    /// khởi động lại và bỏ lỡ lệnh mở luồng), nên đóng và mở lại luồng nhận.
    static let stallAfterNanoseconds: UInt64 = 2_000_000_000
    private let logger = Logger(subsystem: "app.trinhchieu.TrinhChieu", category: "VirtualCamera")

    /// Dò thiết bị, mở luồng nhận nếu chưa mở, đọc số phần mềm đang dùng.
    func poll() -> Probe {
        guard let device = Self.findDevice() else {
            disconnect()
            return Probe(devicePresent: false, clients: 0)
        }
        let clients = VirtualCameraFeed.clients(
            from: Self.stringProperty(device, VirtualCameraIdentity.clientsSelector))
        let now = DispatchTime.now().uptimeNanoseconds
        let (connected, stalled) = lock.withLock {
            (
                deviceID == device && queue != nil,
                Self.isStalled(lastAccepted: lastAccepted, lastFull: lastFull, now: now)
            )
        }
        if stalled {
            logger.error("Camera ảo không lấy khung; mở lại luồng nhận")
        }
        if !connected || stalled {
            connect(device)
        }
        return Probe(devicePresent: true, clients: clients)
    }

    /// Đẩy một khung vào luồng nhận. Hàng đợi đầy (tiện ích chưa lấy kịp) thì bỏ khung, không chờ.
    func send(_ buffer: CVPixelBuffer, time: CMTime) {
        guard let queue = lock.withLock({ self.queue }) else { return }
        let now = DispatchTime.now().uptimeNanoseconds
        guard CMSimpleQueueGetCount(queue) < CMSimpleQueueGetCapacity(queue) else {
            lock.withLock {
                droppedFrames += 1
                lastFull = now
                if lastAccepted == 0 { lastAccepted = now }
            }
            return
        }
        guard let sample = Self.sampleBuffer(buffer, time: time) else { return }
        let element = Unmanaged.passRetained(sample).toOpaque()
        if CMSimpleQueueEnqueue(queue, element: element) != noErr {
            Unmanaged<CMSampleBuffer>.fromOpaque(element).release()
        } else {
            lock.withLock { lastAccepted = now }
        }
    }

    /// Hàng đợi vừa đầy và đã quá thời hạn chưa nhận khung nào. Thuần, test được.
    static func isStalled(lastAccepted: UInt64, lastFull: UInt64, now: UInt64) -> Bool {
        guard lastFull > 0, now >= lastFull, now - lastFull < 1_000_000_000 else { return false }
        return lastFull > lastAccepted && lastFull - lastAccepted >= stallAfterNanoseconds
    }

    /// Đóng luồng nhận (khi thoát hoặc gỡ camera).
    func disconnect() {
        let (device, stream) = lock.withLock { () -> (CMIOObjectID?, CMIOStreamID?) in
            defer {
                deviceID = nil
                streamID = nil
                queue = nil
            }
            return (deviceID, streamID)
        }
        if let device, let stream {
            CMIODeviceStopStream(device, stream)
        }
    }

    private func connect(_ device: CMIOObjectID) {
        disconnect()
        guard let stream = Self.sinkStream(of: device) else {
            logger.error("Không thấy luồng nhận của camera ảo")
            return
        }
        var unmanaged: Unmanaged<CMSimpleQueue>?
        let status = CMIOStreamCopyBufferQueue(stream, { _, _, _ in }, nil, &unmanaged)
        guard status == noErr, let queue = unmanaged?.takeRetainedValue() else {
            logger.error("Không mở được hàng đợi của camera ảo: \(status)")
            return
        }
        let started = CMIODeviceStartStream(device, stream)
        guard started == noErr else {
            logger.error("Không bắt đầu được luồng nhận: \(started)")
            return
        }
        lock.withLock {
            deviceID = device
            streamID = stream
            self.queue = queue
            lastAccepted = 0
            lastFull = 0
        }
        logger.info("Đã nối camera ảo")
    }

    // MARK: - CoreMediaIO

    private static func address(_ selector: UInt32) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(selector),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private static func objectList(_ object: CMIOObjectID, _ selector: UInt32) -> [CMIOObjectID] {
        var address = address(selector)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var list = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, &list) == noErr else { return [] }
        return Array(list.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    private static func stringProperty(_ object: CMIOObjectID, _ selector: UInt32) -> String? {
        var address = address(selector)
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr,
            size == UInt32(MemoryLayout<CFString?>.size)
        else { return nil }
        var value: Unmanaged<CFString>?
        var used: UInt32 = 0
        let status = withUnsafeMutablePointer(to: &value) {
            CMIOObjectGetPropertyData(object, &address, 0, nil, size, &used, $0)
        }
        guard status == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func uint32Property(_ object: CMIOObjectID, _ selector: UInt32) -> UInt32? {
        var address = address(selector)
        var value: UInt32 = 0
        var used: UInt32 = 0
        guard
            CMIOObjectGetPropertyData(
                object, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &value) == noErr
        else { return nil }
        return value
    }

    /// Tìm thiết bị theo định danh bền; không thấy thì theo tên (phòng khi hệ thống đổi cách đặt mã).
    static func findDevice() -> CMIOObjectID? {
        let devices = objectList(CMIOObjectID(kCMIOObjectSystemObject), UInt32(kCMIOHardwarePropertyDevices))
        let uid = VirtualCameraIdentity.deviceID.uuidString
        if let match = devices.first(where: { stringProperty($0, UInt32(kCMIODevicePropertyDeviceUID)) == uid }) {
            return match
        }
        return devices.first {
            stringProperty($0, UInt32(kCMIOObjectPropertyName)) == VirtualCameraIdentity.deviceName
        }
    }

    /// Luồng nhận: hướng 0 (dữ liệu đi ra thiết bị). Không đọc được hướng thì lấy luồng thứ hai như tiện ích khai.
    private static func sinkStream(of device: CMIOObjectID) -> CMIOStreamID? {
        let streams = objectList(device, UInt32(kCMIODevicePropertyStreams))
        if let sink = streams.first(where: { uint32Property($0, UInt32(kCMIOStreamPropertyDirection)) == 0 }) {
            return sink
        }
        return streams.count > 1 ? streams[1] : nil
    }

    private static func sampleBuffer(_ buffer: CVPixelBuffer, time: CMTime) -> CMSampleBuffer? {
        var format: CMVideoFormatDescription?
        guard
            CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescriptionOut: &format) == noErr,
            let format
        else { return nil }
        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: VirtualCameraIdentity.frameRate), presentationTimeStamp: time,
            decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard
            CMSampleBufferCreateReadyWithImageBuffer(
                allocator: kCFAllocatorDefault, imageBuffer: buffer, formatDescription: format,
                sampleTiming: &timing, sampleBufferOut: &sample) == noErr
        else { return nil }
        return sample
    }
}
