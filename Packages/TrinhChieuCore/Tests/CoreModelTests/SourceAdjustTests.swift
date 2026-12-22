import Foundation
import Testing

@testable import CoreModel

/// N3a: Chỉnh hình nguồn (TV.3, ĐC11).
@Suite("Chỉnh hình nguồn: ma trận màu, Lấy trắng, mã hoá")
struct SourceAdjustTests {
    static let samples: [(Double, Double, Double)] = [(0.5, 0.5, 0.5), (0.9, 0.1, 0.1), (0.85, 0.65, 0.55)]

    @Test("Không chỉnh: ma trận đơn vị, màu thử giữ nguyên")
    func noneIsIdentity() {
        #expect(SourceAdjust.none.colorMatrix == .identity)
        #expect(SourceAdjust.none.isNone)
        #expect(!SourceAdjust.none.changesColor)
        #expect(!SourceAdjust(rotate180: true).isNone)
        #expect(!SourceAdjust(rotate180: true).changesColor)
        for (r, g, b) in Self.samples {
            let out = SourceAdjust.none.colorMatrix.apply(r, g, b)
            #expect(abs(out.red - r) < 1e-12 && abs(out.green - g) < 1e-12 && abs(out.blue - b) < 1e-12)
        }
    }

    /// Bản chép của `adjust_color` trong `Compose.metal` (không cân trắng), để ma trận khớp đúng bộ lọc vùng.
    static func shaderReference(_ rgb: (Double, Double, Double), b: Double, c: Double, s: Double) -> [Double] {
        var v = [rgb.0, rgb.1, rgb.2]
        v = v.map { b < 0 ? $0 * (1 + b) : $0 + (1 - $0) * b }
        v = v.map { ($0 - 0.5) * c + 0.5 }
        let luma = 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2]
        v = v.map { luma + ($0 - luma) * s }
        return v.map { min(max($0, 0), 1) }
    }

    @Test("Sáng, tương phản, bão hoà ở hai đầu biên khớp shader bộ lọc vùng với ba màu thử")
    func matchesRegionFilter() {
        for b in [-1.0, -0.4, 0, 0.6, 1] {
            for c in [0.0, 0.5, 1, 2] {
                for s in [0.0, 1, 2] {
                    let matrix = SourceAdjust(brightness: b, contrast: c, saturation: s).colorMatrix
                    for sample in Self.samples {
                        let out = matrix.apply(sample.0, sample.1, sample.2)
                        let want = Self.shaderReference(sample, b: b, c: c, s: s)
                        #expect(abs(out.red - want[0]) < 1e-9, "b \(b) c \(c) s \(s)")
                        #expect(abs(out.green - want[1]) < 1e-9)
                        #expect(abs(out.blue - want[2]) < 1e-9)
                    }
                }
            }
        }
    }

    @Test("Nhiệt màu dương ấm hơn (đỏ tăng, xanh dương giảm); sắc dương bớt xanh lá")
    func temperatureAndTint() {
        let warm = SourceAdjust(temperature: 1).colorMatrix.apply(0.5, 0.5, 0.5)
        #expect(warm.red > 0.5 && warm.blue < 0.5 && abs(warm.green - 0.5) < 1e-12)
        let cool = SourceAdjust(temperature: -1).colorMatrix.apply(0.5, 0.5, 0.5)
        #expect(cool.red < 0.5 && cool.blue > 0.5)
        let purple = SourceAdjust(tint: 1).colorMatrix.apply(0.5, 0.5, 0.5)
        #expect(purple.green < 0.5)
    }

    @Test("Lấy trắng: mẫu ám vàng, ám xanh, ám lá về xám trung tính, sai số dưới 2/255; các thanh khác giữ nguyên")
    func whiteBalance() {
        let keeping = SourceAdjust(brightness: 0.1, contrast: 1.1)
        for sample in [
            RGBA(red: 200, green: 180, blue: 140), RGBA(red: 150, green: 170, blue: 210),
            RGBA(red: 160, green: 190, blue: 160),
        ] {
            let result = SourceAdjust.whiteBalance(sample: sample, keeping: keeping)
            #expect(result.brightness == 0.1 && result.contrast == 1.1)
            var balanceOnly = result
            balanceOnly.brightness = 0
            balanceOnly.contrast = 1
            let out = balanceOnly.colorMatrix.apply(
                Double(sample.red) / 255, Double(sample.green) / 255, Double(sample.blue) / 255)
            let spread = max(out.red, out.green, out.blue) - min(out.red, out.green, out.blue)
            #expect(spread < 2.0 / 255, "\(sample)")
        }
    }

    @Test("Lấy trắng: mẫu đen hoặc cháy trắng giữ nguyên phép chỉnh")
    func whiteBalanceRejectsBadSamples() {
        let keeping = SourceAdjust(temperature: 0.3)
        for sample in [RGBA(red: 5, green: 6, blue: 4), .white, RGBA(red: 255, green: 200, blue: 120), .black] {
            #expect(SourceAdjust.whiteBalance(sample: sample, keeping: keeping) == keeping)
        }
    }

    @Test("Giải mã khoan dung: sai kiểu, ngoài biên về giá trị hợp lệ; mã hoá khứ hồi")
    func coding() throws {
        let odd = try JSONDecoder().decode(
            SourceAdjust.self,
            from: Data(#"{"brightness":5,"contrast":"cao","saturation":-1,"temperature":0.2,"khac":1}"#.utf8))
        #expect(odd == SourceAdjust(brightness: 1, contrast: 1, saturation: 0, temperature: 0.2))
        let value = SourceAdjust(rotate180: true, brightness: -0.2, contrast: 1.3, saturation: 0.8, tint: -0.1)
        #expect(try JSONDecoder().decode(SourceAdjust.self, from: JSONEncoder().encode(value)) == value)
        #expect(SourceAdjust(brightness: .nan, contrast: .infinity).clamped() == .none)
    }

    @Test(
        "InputSource: không chỉnh thì không ghi khoá adjust; tệp cũ đọc và ghi lại y nguyên; adjust hỏng là không chỉnh"
    )
    func inputSourceField() throws {
        let old = Data(
            #"{"crop":{"height":1,"width":1,"x":0,"y":0},"frameRate":30,"id":"capture-1","kind":{"bundleID":"a","type":"application"},"name":"Trình duyệt","showsCursor":false}"#
                .utf8)
        let decoded = try JSONDecoder().decode(InputSource.self, from: old)
        #expect(decoded.adjust == nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let rewritten = try encoder.encode(decoded)
        #expect(!String(decoding: rewritten, as: UTF8.self).contains("adjust"))
        #expect(try JSONDecoder().decode(InputSource.self, from: rewritten) == decoded)

        var withAdjust = decoded
        withAdjust.adjust = SourceAdjust(temperature: 0.4)
        let data = try encoder.encode(withAdjust)
        #expect(String(decoding: data, as: UTF8.self).contains("\"adjust\""))
        #expect(try JSONDecoder().decode(InputSource.self, from: data).adjust == SourceAdjust(temperature: 0.4))

        let none = InputSource(name: "x", kind: .application(bundleID: "a"), adjust: .none)
        #expect(none.adjust == nil)
        let broken = Data(
            #"{"id":"capture-2","kind":{"bundleID":"a","type":"application"},"adjust":"rác"}"#.utf8)
        #expect(try JSONDecoder().decode(InputSource.self, from: broken).adjust == nil)
    }

    @Test("Ma trận: thiếu số thì lấy phần ma trận đơn vị, ba hàng cho shader")
    func matrixShape() {
        #expect(ColorMatrix3x4(values: []).values == ColorMatrix3x4.identity.values)
        #expect(ColorMatrix3x4.identity.rows == [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0]])
    }
}

@Suite("Trễ tiếng: AudioDelayLine")
struct AudioDelayLineTests {
    @Test("Trễ 0: ra đúng từng mẫu vào")
    func passthrough() {
        var line = AudioDelayLine(sampleRate: 48_000)
        var samples: [Float] = (0..<1_000).map { Float($0) / 1_000 }
        let original = samples
        line.process(&samples)
        #expect(samples == original)
    }

    @Test("Trễ 100 ms ở 48 kHz lùi đúng 4.800 mẫu, kể cả khối vào dài hơn bộ đệm")
    func delaysExactly() {
        var line = AudioDelayLine(sampleRate: 48_000, maxDelay: 0.2)
        line.setDelay(0.1)
        #expect(line.delay == 0.1)
        let input: [Float] = (0..<30_000).map { Float(($0 % 997) + 1) }
        var output = input
        line.process(&output)
        // Bỏ qua phần mờ chéo đầu (bắt đầu từ trễ 0).
        for index in 4_800 + 480..<input.count {
            #expect(output[index] == input[index - 4_800])
        }
        #expect(line.capacitySamples == 9_600)
    }

    @Test("Đổi trễ giữa chừng: không có bước nhảy lớn hơn 1% với tín hiệu đều")
    func smoothChange() {
        var line = AudioDelayLine(sampleRate: 48_000)
        line.setDelay(0.05)
        let sine: [Float] = (0..<48_000).map { sin(Float($0) * 2 * .pi * 50 / 48_000) }
        var first = Array(sine[0..<24_000])
        line.process(&first)
        line.setDelay(0.12)
        var second = Array(sine[24_000...])
        line.process(&second)
        let joined = first + second
        var largest: Float = 0
        for index in 10_000..<joined.count - 1 {
            largest = max(largest, abs(joined[index + 1] - joined[index]))
        }
        // Bước lớn nhất của sóng 50 Hz là 2π·50/48 000 ≈ 0,0065; mờ chéo không được làm vượt 1% biên độ.
        #expect(largest < 0.0065 + 0.01)
    }

    @Test("Trễ ngoài biên bị kẹp; tần số hỏng dùng 48 kHz; reset xoá tiếng cũ")
    func limits() {
        var line = AudioDelayLine(sampleRate: .nan, maxDelay: 5)
        #expect(line.sampleRate == 48_000)
        line.setDelay(9)
        #expect(line.delay == AudioDelayLine.maxDelayLimit)
        line.setDelay(-1)
        #expect(line.delay == 0)
        line.setDelay(0.01)
        var loud = [Float](repeating: 1, count: 2_000)
        line.process(&loud)
        line.reset()
        var quiet = [Float](repeating: 0, count: 480)
        line.process(&quiet)
        #expect(quiet.allSatisfy { $0 == 0 })
    }
}

/// TV.3b: Trễ tiếng của camera trên ``InputSource``.
@Suite("Trễ tiếng của camera: lưu, kẹp, chọn trễ gửi Zoom")
struct CameraAudioDelayTests {
    static func camera(_ id: String, delay: Int) -> InputSource {
        InputSource(
            id: InputSourceID(id), name: id,
            kind: .camera(CameraIdentity(uniqueID: "uid-\(id)", modelID: "Cam", name: id)),
            audioDelayMilliseconds: delay)
    }

    @Test("Kẹp 0...400; nguồn không phải camera luôn 0")
    func clamps() {
        #expect(Self.camera("camera-a", delay: 900).audioDelayMilliseconds == 400)
        #expect(Self.camera("camera-a", delay: -5).audioDelayMilliseconds == 0)
        let window = InputSource(name: "Cửa sổ", kind: .application(bundleID: "x"), audioDelayMilliseconds: 120)
        #expect(window.audioDelayMilliseconds == 0)
    }

    @Test("Mã hoá khứ hồi; trễ 0 không ghi ra tệp, tệp cũ đọc ra 0")
    func coding() throws {
        let source = Self.camera("camera-a", delay: 120)
        let data = try JSONEncoder().encode(source)
        let back = try JSONDecoder().decode(InputSource.self, from: data)
        #expect(back.audioDelayMilliseconds == 120)
        let zero = try JSONEncoder().encode(Self.camera("camera-b", delay: 0))
        #expect(String(decoding: zero, as: UTF8.self).contains("audioDelay") == false)
        #expect(try JSONDecoder().decode(InputSource.self, from: zero).audioDelayMilliseconds == 0)
    }

    @Test("Trễ gửi Zoom: lớn nhất trong các camera đang chạy, không camera nào chạy thì 0")
    func sendDelay() {
        let sources = [Self.camera("camera-a", delay: 80), Self.camera("camera-b", delay: 120)]
        #expect(InputSource.sendAudioDelay(of: sources, running: []) == 0)
        #expect(InputSource.sendAudioDelay(of: sources, running: [InputSourceID("camera-a")]) == 80)
        #expect(
            InputSource.sendAudioDelay(of: sources, running: [InputSourceID("camera-a"), InputSourceID("camera-b")])
                == 120)
    }
}
