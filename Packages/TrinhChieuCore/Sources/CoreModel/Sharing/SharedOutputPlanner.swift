import Foundation

/// Một Hình chia sẻ đã chuẩn hoá, sẵn để ứng dụng gắn đầu ra bề mặt và máy chủ Syphon (TX.1).
public struct SharedOutputPlan: Sendable, Hashable {
    /// Mã đầu ra bề mặt, cố định theo vị trí: `share-1`, `share-2`.
    public var outputID: String
    /// Tên máy chủ Syphon (app nhận hiện kèm tên ứng dụng).
    public var serverName: String
    public var target: OutputTarget
    public var fill: SharedOutputFill
    public var pixelSize: PixelSize
    public var frameRate: Int
}

/// Chuẩn hoá cài đặt Chia sẻ hình thành danh sách ``SharedOutputPlan`` (TX.1 mục 3.5). Thuần, không phụ thuộc máy.
public enum SharedOutputPlanner {
    /// Độ dài tên tối đa (ký tự).
    public static let maxNameLength = 40
    /// Cạnh lớn nhất được phép khi chọn "Bằng khung vẽ" (khung vẽ lạ lớn hơn thì thu về 4K, giữ tỉ lệ).
    public static let maxDimension = 3840

    /// Kế hoạch gắn: rỗng khi công tắc tắt. Bỏ hình thứ ba trở đi; tên rỗng lấy tên mặc định; tên trùng thêm số.
    /// `canvas(target)` trả cỡ khung vẽ hiện tại của vai, dùng cho ``SharedOutputSettings/Size/sameAsOutput``.
    public static func plans(
        for settings: SharedOutputSettings, canvas: (OutputTarget) -> PixelSize
    ) -> [SharedOutputPlan] {
        guard settings.enabled else { return [] }
        var used: Set<String> = []
        var result: [SharedOutputPlan] = []
        for (index, output) in settings.outputs.prefix(SharedOutputSettings.maxOutputs).enumerated() {
            let base = cleanName(output.name, index: index)
            var name = base
            var suffix = 2
            while used.contains(name.lowercased()) {
                name = "\(base) \(suffix)"
                suffix += 1
            }
            used.insert(name.lowercased())
            result.append(
                SharedOutputPlan(
                    outputID: "share-\(index + 1)", serverName: name, target: output.target, fill: output.fill,
                    pixelSize: pixelSize(output.size, canvas: canvas(output.target)), frameRate: output.frameRate))
        }
        return result
    }

    /// Tên đã cắt khoảng trắng, bỏ ký tự điều khiển, tối đa ``maxNameLength`` ký tự; rỗng thì tên mặc định.
    public static func cleanName(_ raw: String, index: Int) -> String {
        let scalars = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        var name = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        if name.count > maxNameLength {
            name = String(name.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
        }
        if name.isEmpty {
            let defaults = SharedOutputSettings.defaultNames
            return index < defaults.count ? defaults[index] : UIText.s("Hình chia sẻ %@", "\(index + 1)")
        }
        return name
    }

    /// Số nguyên chẵn gần nhất (làm tròn xuống), ít nhất 2.
    static func even(_ value: Double) -> Double {
        let whole = Int(max(2, value.rounded(.down)))
        return Double(max(2, whole - whole % 2))
    }

    /// Cỡ điểm ảnh của một lựa chọn cỡ. Cạnh luôn chẵn và ít nhất 2 (đệm hình cần chẵn).
    public static func pixelSize(_ size: SharedOutputSettings.Size, canvas: PixelSize) -> PixelSize {
        switch size {
        case .hd1080:
            return PixelSize(width: 1920, height: 1080)
        case .uhd2160:
            return PixelSize(width: 3840, height: 2160)
        case .sameAsOutput:
            var width = max(2, canvas.width.isFinite ? canvas.width : 2)
            var height = max(2, canvas.height.isFinite ? canvas.height : 2)
            let longest = max(width, height)
            if longest > Double(maxDimension) {
                let scale = Double(maxDimension) / longest
                width *= scale
                height *= scale
            }
            return PixelSize(width: even(width), height: even(height))
        }
    }
}
