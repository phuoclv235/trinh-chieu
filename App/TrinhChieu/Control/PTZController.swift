import AppKit
import CoreModel
import Foundation
import ImageIO
import Observation
import UniformTypeIdentifiers
import os

/// Trạng thái camera PTZ trên màn điều khiển (TV.4 mục 7): vị trí nhớ vừa gọi (viền cam đất), camera đang mở bảng
/// Điều khiển camera, hình thu nhỏ đã đọc từ đĩa.
@MainActor
@Observable
final class PTZState {
    /// Vị trí nhớ gọi gần nhất theo camera (chỉ trong phiên; camera có thể bị quay tay ở chỗ khác).
    var lastPreset: [UUID: Int] = [:]
    /// Camera đang mở bảng Điều khiển camera.
    var controlling: PTZControlRequest?
    @ObservationIgnored private var images: [String: NSImage] = [:]
    /// P5: hẹn dừng của camera đang quay, phóng (đặc tả: không nhận lệnh dừng trong 5 giây thì tự dừng).
    @ObservationIgnored var moveWatch: [UUID: Task<Void, Never>] = [:]

    /// Thư mục hình thu nhỏ vị trí nhớ.
    nonisolated static func directory() -> URL {
        let support =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("TrinhChieu/PTZ", isDirectory: true)
    }

    @ObservationIgnored private var loading: Set<String> = []
    @ObservationIgnored private var missing: Set<String> = []
    /// Tăng mỗi lần một hình đọc xong ở nền, để ô vị trí vẽ lại.
    private(set) var imagesLoaded = 0

    /// Hình thu nhỏ đã lưu; đọc một lần rồi giữ. Tệp thiếu, hỏng: `nil` (ô vị trí hiện biểu tượng).
    /// P28: lần đầu đọc tệp ở nền (không đọc đĩa trên luồng chính), trả `nil` tới khi đọc xong.
    func image(_ fileName: String?) -> NSImage? {
        _ = imagesLoaded
        guard let fileName else { return nil }
        if let cached = images[fileName] { return cached }
        guard !loading.contains(fileName), !missing.contains(fileName) else { return nil }
        loading.insert(fileName)
        let url = Self.directory().appendingPathComponent(fileName)
        Task { [weak self] in
            let data = await Task.detached(priority: .utility) { try? Data(contentsOf: url) }.value
            guard let self else { return }
            loading.remove(fileName)
            guard let data, let image = NSImage(data: data) else {
                missing.insert(fileName)
                return
            }
            images[fileName] = image
            imagesLoaded &+= 1
        }
        return nil
    }

    func forget(_ fileName: String) {
        images[fileName] = nil
        missing.remove(fileName)
    }
}

/// Yêu cầu mở bảng Điều khiển camera cho camera `deviceID`.
struct PTZControlRequest: Identifiable, Equatable {
    let id = UUID()
    let deviceID: UUID
}

extension AppEnvironment {
    /// Camera PTZ đã khai ở Cài đặt › Thiết bị.
    var ptzCameras: [ExternalDevice] {
        settings.value.externalDevices.filter(\.isPTZCamera)
    }

    /// Camera PTZ gắn với Nguồn vào `id`.
    func ptzCamera(for id: InputSourceID) -> ExternalDevice? {
        ptzCameras.first { $0.inputSourceID == id }
    }

    /// Camera đang không trả lời (lần gửi cuối báo lỗi): hàng vị trí nhớ mờ, dòng chữ vàng.
    func ptzIsDown(_ id: UUID) -> Bool {
        devices.status[id]?.ok == false
    }

    /// Gửi một lệnh camera; lệnh của một camera xếp hàng nối tiếp, lỗi báo nhẹ (không chặn gì).
    func ptzSend(_ command: VISCACommand, to id: UUID) {
        _ = devices.send(.visca(command), to: id)
        // P5: quay, phóng thì hẹn tự dừng sau 5 giây; lệnh dừng gửi thêm một lần sau 0,3 giây phòng gói UDP mất.
        ptz.moveWatch[id]?.cancel()
        ptz.moveWatch[id] = nil
        switch command {
        case .move, .zoom:
            ptz.moveWatch[id] = Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self else { return }
                ptz.moveWatch[id] = nil
                _ = devices.send(.visca(.stop), to: id)
            }
        case .stop:
            ptz.moveWatch[id] = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let self else { return }
                ptz.moveWatch[id] = nil
                _ = devices.send(.visca(.stop), to: id)
            }
        default:
            break
        }
        if case .recallPreset(let number) = command { ptz.lastPreset[id] = number }
        if case .home = command { ptz.lastPreset[id] = nil }
    }

    /// Lưu góc hiện tại thành vị trí nhớ `name` (chỉ ở máy điều khiển, TV.4 mục 6): gửi lệnh lưu cho camera, chụp hình
    /// thu nhỏ từ Nguồn vào gắn với camera (nếu đang chạy), ghi vào cài đặt. Trả vị trí đã lưu; `nil` khi đã đủ 128.
    @discardableResult
    func savePTZPreset(name: String, on id: UUID) -> PTZPreset? {
        guard let device = ptzCameras.first(where: { $0.id == id }) else { return nil }
        let probe = PTZPreset.saving(name: name, thumbnail: nil, into: device.ptzPresets)
        guard let number = probe?.preset.number else { return nil }
        // Ghi vị trí trước, không chờ ảnh; hình thu nhỏ mã hoá và ghi đĩa ở nền rồi mới gắn vào vị trí (dò lỗi 25/12, D24:
        // trước đây mã hoá JPEG và ghi ngay trên luồng chính).
        guard let saved = PTZPreset.saving(name: name, thumbnail: nil, into: device.ptzPresets) else {
            return nil
        }
        var list = settings.value.externalDevices
        guard let index = list.firstIndex(where: { $0.id == id }) else { return nil }
        list[index].ptzPresets = saved.list
        setExternalDevices(list)
        ptzSend(.savePreset(saved.preset.number), to: id)
        ptz.lastPreset[id] = saved.preset.number
        if let source = device.inputSourceID,
            let image = captureSources.snapshot(of: source, hub: zoomSource.hub)
        {
            let candidate = PTZPreset.thumbnailFileName(device: id, number: number)
            let url = PTZState.directory().appendingPathComponent(candidate)
            let box = PTZImageBox(image: image)
            Task { [weak self] in
                let written = await Task.detached(priority: .utility) { Self.writeJPEG(box.image, to: url) }.value
                guard written, let self else { return }
                self.attachPTZThumbnail(candidate, number: number, on: id)
            }
        }
        return saved.preset
    }

    /// Gắn hình thu nhỏ vừa ghi xong vào vị trí nhớ (nếu vị trí còn đó).
    private func attachPTZThumbnail(_ fileName: String, number: Int, on id: UUID) {
        var list = settings.value.externalDevices
        guard let index = list.firstIndex(where: { $0.id == id }),
            let slot = list[index].ptzPresets.firstIndex(where: { $0.number == number })
        else { return }
        list[index].ptzPresets[slot].thumbnail = fileName
        setExternalDevices(list)
        ptz.forget(fileName)
    }

    /// Xoá vị trí nhớ khỏi danh sách (camera vẫn giữ góc đó trong máy, không sao).
    func removePTZPreset(_ number: Int, on id: UUID) {
        var list = settings.value.externalDevices
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        if let file = list[index].ptzPresets.first(where: { $0.number == number })?.thumbnail {
            try? FileManager.default.removeItem(at: PTZState.directory().appendingPathComponent(file))
            ptz.forget(file)
        }
        list[index].ptzPresets.removeAll { $0.number == number }
        setExternalDevices(list)
        if ptz.lastPreset[id] == number { ptz.lastPreset[id] = nil }
    }

    /// Ghi JPEG ở nền gọn (ảnh nhỏ 320 px). Lỗi: `false`, vị trí vẫn được lưu, chỉ thiếu hình.
    nonisolated static func writeJPEG(_ image: CGImage, to url: URL) -> Bool {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            return false
        }
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination)
    }
}

/// Ảnh chụp một lần, chỉ đọc, chuyển sang luồng nền để mã hoá JPEG.
private struct PTZImageBox: @unchecked Sendable {
    let image: CGImage
}
