@preconcurrency import AVFoundation
import CoreMedia
import CoreModel
import Foundation

/// Liệt kê camera của máy (TV.1 PR 2). Có bản giả trong test để CI không cần camera thật (cắm, rút, đổi cổng, bị
/// chiếm, hai camera cùng kiểu).
public protocol CameraDeviceProviding: Sendable {
    /// Các camera đang cắm, đã loại camera ảo của chính Hệ thống. Gọi ngoài luồng chính.
    func candidates() -> [CameraCandidate]
    /// Định dạng camera `uniqueID` khai; rỗng khi không còn thiết bị.
    func formats(uniqueID: String) -> [CameraFormat]
}

/// Camera thật qua phiên dò của AVFoundation: ngoài (USB, card thu), sẵn trong máy, iPhone qua Camera Liền mạch.
public struct CameraDevices: CameraDeviceProviding {
    /// Tên camera ảo của Hệ thống (`Extensions/VirtualCamera/Shared/VirtualCameraIdentity.swift`): chọn nó làm nguồn
    /// là vòng lặp gương vô hạn.
    // giữ tiếng Việt: tên thiết bị camera ảo, dùng để nhận ra thiết bị
    public static let ownVirtualCameraName = "Hệ thống: Camera ảo"
    /// Hãng của camera ảo của Hệ thống.
    public static let ownVirtualCameraManufacturer = "TrinhChieu"

    public init() {}

    public func candidates() -> [CameraCandidate] {
        Self.devices().compactMap { device in
            guard !Self.isOwnVirtualCamera(name: device.localizedName, manufacturer: device.manufacturer) else {
                return nil
            }
            return CameraCandidate(uniqueID: device.uniqueID, modelID: device.modelID, name: device.localizedName)
        }
    }

    public func formats(uniqueID: String) -> [CameraFormat] {
        guard let device = AVCaptureDevice(uniqueID: uniqueID) else { return [] }
        return Self.formats(of: device).map(\.format)
    }

    /// Camera ảo của chính Hệ thống (theo tên hoặc hãng).
    public static func isOwnVirtualCamera(name: String, manufacturer: String) -> Bool {
        name == ownVirtualCameraName || manufacturer == ownVirtualCameraManufacturer
    }

    static func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .builtInWideAngleCamera, .continuityCamera], mediaType: .video,
            position: .unspecified
        ).devices
    }

    /// Một định dạng của thiết bị kèm đối tượng gốc để đặt lên thiết bị.
    struct Option {
        let format: CameraFormat
        let native: AVCaptureDevice.Format
    }

    /// Mọi cặp (cỡ, tần số nguyên) thiết bị khai, không trùng; giữ định dạng gốc đầu tiên cho mỗi cặp.
    static func formats(of device: AVCaptureDevice) -> [Option] {
        var seen: Set<CameraFormat> = []
        var result: [Option] = []
        for native in device.formats {
            for range in native.videoSupportedFrameRateRanges {
                for rate in Self.rates(in: range) {
                    let format = describe(native, frameRate: rate)
                    if format.isValid, seen.insert(format).inserted {
                        result.append(Option(format: format, native: native))
                    }
                }
            }
        }
        return result
    }

    /// Các tần số quen dùng nằm trong dải (kể cả hai đầu dải, làm tròn).
    private static func rates(in range: AVFrameRateRange) -> [Int] {
        let common = [15, 24, 25, 30, 50, 60]
        let low = range.minFrameRate - 0.01
        let high = range.maxFrameRate + 0.01
        var rates = common.filter { Double($0) >= low && Double($0) <= high }
        let top = Int(range.maxFrameRate.rounded())
        if top > 0, !rates.contains(top) {
            rates.append(top)
        }
        return rates
    }

    /// Mô tả một định dạng; `frameRate` `nil` thì lấy tần số lớn nhất của nó.
    static func describe(_ native: AVCaptureDevice.Format, frameRate: Int?) -> CameraFormat {
        let size = CMVideoFormatDescriptionGetDimensions(native.formatDescription)
        let rate =
            frameRate ?? Int((native.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30).rounded())
        return CameraFormat(width: Int(size.width), height: Int(size.height), frameRate: rate)
    }
}
