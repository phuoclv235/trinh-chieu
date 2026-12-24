import Foundation
import Testing

@testable import CoreModel

@Suite("Khoá màu (TV.7)")
struct ChromaKeyTests {
    let key = ChromaKey()

    func alpha(_ red: Double, _ green: Double, _ blue: Double, _ key: ChromaKey = ChromaKey()) -> Double {
        key.apply(red: red, green: green, blue: blue).alpha
    }

    @Test("Bảng màu mẫu trên phông xanh lá: phông, nếp nhăn tối thì trong; da, trắng, đen, đỏ thì giữ")
    func greenTable() {
        let phong = ChromaKey.unit(ChromaKey.green)
        #expect(abs(alpha(phong[0], phong[1], phong[2])) <= 0.02)
        #expect(abs(alpha(0.10, 0.60, 0.25)) <= 0.02)  // chỗ tối, nếp nhăn của phông
        #expect(abs(alpha(0.05, 0.85, 0.35)) <= 0.02)  // chỗ đèn rọi sáng
        for keep in [[0.87, 0.67, 0.55], [1.0, 1.0, 1.0], [0.0, 0.0, 0.0], [0.8, 0.1, 0.1], [0.2, 0.3, 0.8]] {
            #expect(abs(alpha(keep[0], keep[1], keep[2]) - 1) <= 0.02, "\(keep)")
        }
        let nhat = alpha(0.6, 0.9, 0.6)  // xanh nhạt (áo): giữ phần lớn, không mất hẳn
        #expect(nhat > 0.5)
    }

    @Test("Phông xanh dương: phông trong, da giữ, xanh lá không bị khoá")
    func blueTable() {
        let blue = ChromaKey(color: ChromaKey.blue)
        let phong = ChromaKey.unit(ChromaKey.blue)
        #expect(abs(alpha(phong[0], phong[1], phong[2], blue)) <= 0.02)
        #expect(abs(alpha(0.87, 0.67, 0.55, blue) - 1) <= 0.02)
        #expect(abs(alpha(0.0, 0.69, 0.25, blue) - 1) <= 0.02)
        #expect(blue.parameters.dominantChannel == 2)
    }

    @Test("Bộ số shader: Cb, Cr BT.709, ngưỡng tăng dần, viền mềm không bằng 0, kênh trội lục")
    func parameters() {
        let p = key.parameters
        #expect(abs(p.keyCb - -0.142) < 0.002 && abs(p.keyCr - -0.327) < 0.002)
        #expect(abs(p.lower - 0.12) < 1e-6 && p.upper > p.lower)
        #expect(p.dominantChannel == 1)
        let hard = ChromaKey(smoothness: 0).parameters
        #expect(hard.upper - hard.lower >= Float(ChromaKey.minimumSoftness) * 0.999)
        #expect(MemoryLayout<ChromaKey.Parameters>.size <= 32)
    }

    @Test("Khử ám kéo kênh lục về trung bình hai kênh kia; tắt khoá thì giữ nguyên")
    func spillAndDisabled() {
        let full = ChromaKey(spill: 1).apply(red: 0.8, green: 0.9, blue: 0.6)
        #expect(abs(full.rgb[1] - 0.7) < 1e-9 && full.rgb[0] == 0.8)
        let none = ChromaKey(spill: 0).apply(red: 0.8, green: 0.9, blue: 0.6)
        #expect(none.rgb == [0.8, 0.9, 0.6])
        let off = ChromaKey(enabled: false).apply(red: 0, green: 0.69, blue: 0.25)
        #expect(off.alpha == 1)
        #expect(ChromaKey().apply(red: .nan, green: 2, blue: -1).alpha.isFinite)
    }

    @Test("Kẹp tham số; NaN về mặc định")
    func clamps() {
        let k = ChromaKey(color: RGBA(red: 1, green: 2, blue: 3, alpha: 9), similarity: 5, smoothness: -1, spill: .nan)
        #expect(k.similarity == 1 && k.smoothness == 0 && k.spill == 0.10 && k.color.alpha == 255)
    }

    @Test("Đọc khoan dung: chuỗi thay số, thiếu trường, màu sai định dạng thì lấy mặc định")
    func lenient() throws {
        let json = #"{"color":"xanh","similarity":"cao","spill":0.5}"#
        let decoded = try JSONDecoder().decode(ChromaKey.self, from: Data(json.utf8))
        #expect(decoded == ChromaKey(spill: 0.5))
        let empty = try JSONDecoder().decode(ChromaKey.self, from: Data("{}".utf8))
        #expect(empty == ChromaKey())
    }

    @Test("Nguồn vào: khứ hồi; khoá màu thắng tách người; trường hỏng thì không khoá")
    func onInputSource() throws {
        let camera = InputSource(
            id: InputSourceID("camera-a"), name: "Bục giảng",
            kind: .camera(CameraIdentity(uniqueID: "u", modelID: "m", name: "FX30")), allowsCutout: true,
            chromaKey: ChromaKey())
        #expect(camera.matteMode == .chroma)
        let list = InputSourceList(sources: [camera])
        #expect(!list.allowsCutout(camera.id))
        var paused = camera
        paused.chromaKey?.enabled = false
        #expect(paused.matteMode == .person)
        #expect(InputSourceList(sources: [paused]).allowsCutout(camera.id))
        let decoded = try JSONDecoder().decode(InputSource.self, from: try JSONEncoder().encode(camera))
        #expect(decoded == camera)
        let web = InputSource(name: "Đồ hoạ", kind: .webPage(WebPageRef(url: "https://a.b")), chromaKey: ChromaKey())
        #expect(web.matteMode == .chroma)
        var object = try #require(
            try JSONSerialization.jsonObject(with: try JSONEncoder().encode(web)) as? [String: Any])
        object["chromaKey"] = "rác"
        let broken = try JSONDecoder().decode(
            InputSource.self, from: try JSONSerialization.data(withJSONObject: object))
        #expect(broken.chromaKey == nil && broken.matteMode == .none)
        let plain = InputSource(name: "Keynote", kind: .application(bundleID: "k"))
        let text = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        #expect(!text.contains("chromaKey"))
    }
}
