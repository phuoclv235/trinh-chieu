/// Số dập "Ép tối" của ô Bảng bấm nhanh (Phuoc 2027-01-02 chọn hướng 1: "luôn nhìn rõ trong mọi màu, hoa văn, nhưng
/// dập chìm, có thể thay đổi màu nền để không cạnh tranh").
///
/// Hình của ô được ép về dải tối: giữ sắc (hue), giảm độ rực, độ sáng chỉ còn 10–22%. Số phím là màu sáng ngả theo sắc
/// chủ đạo của hình. Mẫu đo tương phản 4,7:1 đến 12,6:1 trên 8 nền khó (trắng, đỏ gắt, hoa văn dày, hình có chữ).
/// App dựng một bảng màu 3D từ ``tone(_:)`` và áp lên ảnh thu nhỏ một lần; các hàm ở đây là thuần, test được trên Linux.
public enum QuickPressedTone {
    public typealias RGB = (red: Double, green: Double, blue: Double)

    /// Độ rực tối đa giữ lại trước khi nhân ``saturationScale``.
    public static let saturationCap = 0.6
    public static let saturationScale = 0.78
    /// Độ sáng mới = ``lightnessFloor`` + độ sáng cũ × ``lightnessRange``, không quá ``lightnessCap``.
    public static let lightnessFloor = 0.1
    public static let lightnessRange = 0.2
    /// Trần độ sáng của hình đã ép (coordinator 2027-01-02): chỉ hình rất sáng (độ sáng gốc trên 0,6, như nền trắng)
    /// bị hạ thêm, để đỉnh số dập chìm vẫn đạt 4,5:1; hình tối giữ như cũ.
    public static let lightnessCap = 0.22
    /// Tương phản tối thiểu của thân số (WCAG AA cho chữ thường).
    public static let minimumContrast = 4.5
    /// Số phím: độ sáng và độ rực (so với sắc chủ đạo, đã chặn ở 0,5).
    public static let numberLightness = 0.8
    public static let numberSaturationScale = 0.22

    /// Ép một màu về dải tối, giữ sắc.
    public static func tone(_ rgb: RGB) -> RGB {
        let hsl = toHSL(rgb)
        return fromHSL(
            hue: hsl.hue, saturation: min(hsl.saturation, saturationCap) * saturationScale,
            lightness: min(lightnessFloor + hsl.lightness * lightnessRange, lightnessCap))
    }

    /// Mặt số dập chìm: đáy là màu số, đỉnh tối đi tối đa `maxDarkening` (nhân sRGB về đen) nhưng chỉ tới mức còn
    /// ``minimumContrast`` với điểm sáng nhất của hình đã ép (`brightest`, màu gốc chưa ép). Hình tối: đỉnh tối đủ
    /// `maxDarkening`; hình sáng: đỉnh tối ít hơn, tính riêng từng ô.
    public static func face(dominant: RGB, brightest: RGB, maxDarkening: Double) -> (top: RGB, bottom: RGB) {
        let bottom = number(dominant: dominant)
        let backdrop = tone(brightest)
        func darkened(_ amount: Double) -> RGB {
            (bottom.red * (1 - amount), bottom.green * (1 - amount), bottom.blue * (1 - amount))
        }
        let wanted = min(max(maxDarkening, 0), 1)
        guard wanted > 0, contrast(darkened(wanted), backdrop) < minimumContrast else {
            return (darkened(wanted), bottom)
        }
        var low = 0.0
        var high = wanted
        for _ in 0..<20 {
            let middle = (low + high) / 2
            if contrast(darkened(middle), backdrop) >= minimumContrast { low = middle } else { high = middle }
        }
        return (darkened(low), bottom)
    }

    /// Điểm ảnh sáng nhất sau khi ép (màu gốc của nó). Không có điểm nào: trắng, cho an toàn.
    public static func brightest<S: Sequence>(_ samples: S) -> RGB where S.Element == RGB {
        var best: RGB = (1, 1, 1)
        var bestLuminance = -1.0
        for sample in samples {
            let value = luminance(tone(sample))
            if value > bestLuminance {
                bestLuminance = value
                best = sample
            }
        }
        return best
    }

    /// Màu số phím theo sắc chủ đạo của hình.
    public static func number(dominant rgb: RGB) -> RGB {
        let hsl = toHSL(rgb)
        return fromHSL(
            hue: hsl.hue, saturation: min(hsl.saturation, 0.5) * numberSaturationScale, lightness: numberLightness)
    }

    /// Sắc chủ đạo: trung bình các điểm ảnh, điểm rực nặng hơn điểm xám (trọng số 0,05 + độ rực). Không có điểm nào thì
    /// trả màu trung tính.
    public static func dominant<S: Sequence>(_ samples: S) -> RGB where S.Element == RGB {
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var total = 0.0
        for sample in samples {
            let weight = 0.05 + toHSL(sample).saturation
            red += sample.red * weight
            green += sample.green * weight
            blue += sample.blue * weight
            total += weight
        }
        guard total > 0 else { return (0.5, 0.5, 0.5) }
        return (red / total, green / total, blue / total)
    }

    /// Độ chói tương đối (WCAG) của màu sRGB 0...1.
    public static func luminance(_ rgb: RGB) -> Double {
        func linear(_ value: Double) -> Double {
            value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(rgb.red) + 0.7152 * linear(rgb.green) + 0.0722 * linear(rgb.blue)
    }

    /// Tỉ lệ tương phản WCAG giữa hai màu.
    public static func contrast(_ first: RGB, _ second: RGB) -> Double {
        let a = luminance(first)
        let b = luminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    // MARK: - HSL

    public static func toHSL(_ rgb: RGB) -> (hue: Double, saturation: Double, lightness: Double) {
        let r = clamp(rgb.red)
        let g = clamp(rgb.green)
        let b = clamp(rgb.blue)
        let high = max(r, g, b)
        let low = min(r, g, b)
        let lightness = (high + low) / 2
        guard high != low else { return (0, 0, lightness) }
        let delta = high - low
        let saturation = lightness > 0.5 ? delta / (2 - high - low) : delta / (high + low)
        var hue: Double
        if high == r {
            hue = (g - b) / delta + (g < b ? 6 : 0)
        } else if high == g {
            hue = (b - r) / delta + 2
        } else {
            hue = (r - g) / delta + 4
        }
        hue /= 6
        return (hue, saturation, lightness)
    }

    public static func fromHSL(hue: Double, saturation: Double, lightness: Double) -> RGB {
        guard saturation > 0 else { return (lightness, lightness, lightness) }
        let q = lightness < 0.5 ? lightness * (1 + saturation) : lightness + saturation - lightness * saturation
        let p = 2 * lightness - q
        func channel(_ value: Double) -> Double {
            var t = value
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 0.5 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        return (channel(hue + 1.0 / 3), channel(hue), channel(hue - 1.0 / 3))
    }

    /// Bảng màu 3D cỡ `size`³ cho `CIColorCube` (RGBA float, đỏ chạy nhanh nhất), mỗi ô là ``tone(_:)``.
    public static func cube(size: Int) -> [Float] {
        let steps = max(2, size)
        var data = [Float]()
        data.reserveCapacity(steps * steps * steps * 4)
        let scale = Double(steps - 1)
        for blue in 0..<steps {
            for green in 0..<steps {
                for red in 0..<steps {
                    let toned = tone((Double(red) / scale, Double(green) / scale, Double(blue) / scale))
                    data.append(Float(toned.red))
                    data.append(Float(toned.green))
                    data.append(Float(toned.blue))
                    data.append(1)
                }
            }
        }
        return data
    }

    private static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }
}

#if canImport(Darwin)
    import Darwin
#else
    import Glibc
#endif
