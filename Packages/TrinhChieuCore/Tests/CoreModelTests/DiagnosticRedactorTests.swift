import Foundation
import Testing

@testable import CoreModel

/// TR.9 PR 1: bộ quét che dữ liệu của gói chẩn đoán, danh sách cho phép của cấu hình, bộ dò bộ nhớ tăng đều.
/// Mọi khoá, số, tên dưới đây là giả, dựng ngay trong test (repo công khai).
@Suite("Chẩn đoán: che dữ liệu gói chẩn đoán và dò bộ nhớ (TR.9)")
struct DiagnosticRedactorTests {
    private static let fakeAnthropic = "sk-" + "ant-api03-" + String(repeating: "a1B2", count: 8)
    private static let fakeGoogle = "AI" + "za" + String(repeating: "Xy9_", count: 8)
    private static let fakeJWT =
        "eyJ" + "hbGciOiJIUzI1NiJ9" + ".eyJzdWIiOiIxMjM0NTY3ODkwIn0" + ".c2lnbmF0dXJlLWdpYS1sYXA"

    @Test("Che khoá API, mã đăng nhập, email, thư mục người dùng")
    func secrets() {
        var redactor = DiagnosticRedactor()
        let text = """
            key=\(Self.fakeAnthropic) gemini \(Self.fakeGoogle)
            Authorization: Bearer \(Self.fakeJWT)
            gửi tới nguoi.truc+test@vi-du.example.org
            đường dẫn /Users/nguoitruc/Music/bai.mp3 và /home/ci/x
            """
        let result = redactor.redact(text)
        #expect(!result.contains(Self.fakeAnthropic))
        #expect(!result.contains(Self.fakeGoogle))
        #expect(!result.contains("eyJ"))
        #expect(!result.contains("@"))
        #expect(!result.contains("nguoitruc"))
        #expect(result.contains("~/Music/bai.mp3"))
        #expect(redactor.counts[.apiKey] == 2)
        #expect(redactor.counts[.token] == 1)
        #expect(redactor.counts[.email] == 1)
        #expect(redactor.counts[.homePath] == 2)
    }

    @Test("Số phòng Zoom chỉ che khi đứng cạnh chữ zoom; số khác giữ nguyên")
    func zoomNumbers() {
        var redactor = DiagnosticRedactor()
        let result = redactor.redact(
            "Zoom meeting 812 3456 7890 mở lúc 9:00\nframes=123456789012 count 987654321\nzoomId: 98765432101")
        #expect(!result.contains("812 3456 7890"))
        #expect(!result.contains("98765432101"))
        #expect(result.contains("123456789012"))
        #expect(result.contains("987654321"))
        #expect(redactor.counts[.zoomNumber] == 2)
    }

    @Test("Tên máy và IP đổi thành nhãn, cùng tên cùng nhãn trên nhiều tệp; 127.0.0.1 giữ nguyên")
    func hostsAndAddresses() {
        var redactor = DiagnosticRedactor(hostNames: ["Mac-Studio-Cua-Hoi-Thanh"])
        let first = redactor.redact(
            "máy M4.localdomain nối 192.168.1.20 và 8.8.8.8, Mac-Studio-Cua-Hoi-Thanh nghe 127.0.0.1")
        let second = redactor.redact("lại 192.168.1.20 từ m4.localdomain; 10.0.0.5; phiên bản 999.1.1.1")
        #expect(!first.contains("M4.localdomain") && !second.contains("m4.localdomain"))
        // Tên đã biết thay trước (máy-1), rồi tên .local (máy-2); cùng tên cùng nhãn ở tệp thứ hai.
        #expect(first.contains("máy-1") && !first.contains("Mac-Studio"))
        #expect(first.contains("máy-2") && second.contains("máy-2"))
        #expect(first.contains("mạng-nội-bộ-1") && second.contains("mạng-nội-bộ-1"))
        #expect(second.contains("mạng-nội-bộ-2"))
        #expect(first.contains("địa-chỉ-1"))
        #expect(first.contains("127.0.0.1"))
        #expect(second.contains("999.1.1.1"))
    }

    @Test("Tên máy từ nhiều nguồn: gộp mọi dạng, bỏ tên chung, tên dài trước")
    func hostNameVariants() {
        let names = DiagnosticRedactor.hostNameVariants([
            "Phong May Hoi Thanh", "Phong-May-Hoi-Thanh", "Phong-May-Hoi-Thanh.localdomain", nil, "  ", "localhost",
        ])
        #expect(names.contains("Phong May Hoi Thanh"))
        #expect(names.contains("Phong-May-Hoi-Thanh"))
        #expect(names.contains("Phong-May-Hoi-Thanh.local"))
        #expect(names.contains("Phong-May-Hoi-Thanh.localdomain"))
        #expect(!names.contains("localhost") && !names.contains(""))
        #expect(names.first == "Phong-May-Hoi-Thanh.localdomain")
        #expect(zip(names, names.dropFirst()).allSatisfy { $0.count >= $1.count })
    }

    @Test("Hai dạng tên của cùng máy (có và không có .local) đều bị che, không lọt phần nào")
    func hostNameBothForms() {
        let names = DiagnosticRedactor.hostNameVariants(["Phong-May-Hoi-Thanh", "Phong-May-Hoi-Thanh-Tang-2.local"])
        var redactor = DiagnosticRedactor(hostNames: names)
        let text = """
            nối Phong-May-Hoi-Thanh.local, sau đó phong-may-hoi-thanh; máy kia Phong-May-Hoi-Thanh-Tang-2 \
            và Phong-May-Hoi-Thanh-Tang-2.local; bản ghi Phong-May-Hoi-Thanh.localdomain
            """
        let result = redactor.redact(text)
        #expect(!result.lowercased().contains("phong-may"))
        #expect(!result.contains("Tang-2"))
        #expect(result.contains("máy-1") && result.contains("máy-2"))
    }

    @Test("Chữ sạch đi qua nguyên vẹn, không đếm che")
    func cleanText() {
        var redactor = DiagnosticRedactor()
        let text = "# Tóm tắt\naudio-001 lúc 09:06, rớt 3 lần, 5,3 MB/phút\n"
        #expect(redactor.redact(text) == text)
        #expect(redactor.total == 0)
    }

    @Test("Danh sách cho phép: chỉ trường khai tên vào gói; nhánh khai tên giữ cả nhánh; JSON hỏng thì nil")
    func allowlist() throws {
        let config = """
            {"zoom":{"apiKey":"x","meetingNumber":"1","sendQuality":"high"},
             "outputs":[{"name":"LED Hội Thánh","resolution":"3840x2160","role":"led"}],
             "audio":{"bufferFrames":256,"latency":{"in":3,"out":4}},
             "library":{"path":"/Users/x/Thu vien"}}
            """
        let filtered = try #require(
            DiagnosticAllowlist.filter(
                json: Data(config.utf8),
                allowed: ["zoom.sendQuality", "outputs.[].resolution", "outputs.[].role", "audio.latency", "missing"]))
        let text = try #require(String(data: filtered, encoding: .utf8))
        #expect(text.contains("sendQuality") && text.contains("3840x2160") && text.contains("\"out\""))
        #expect(!text.contains("apiKey") && !text.contains("meetingNumber") && !text.contains("Hội Thánh"))
        #expect(!text.contains("library") && !text.contains("bufferFrames"))
        #expect(DiagnosticAllowlist.filter(json: Data("{hỏng".utf8), allowed: ["a"]) == nil)
        #expect(DiagnosticAllowlist.filter(json: Data("{}".utf8), allowed: ["a"]) == nil)
    }

    // MARK: - Bộ dò bộ nhớ

    private func feed(
        _ detector: inout MemoryTrendDetector, minutes: Double, start: Date, startMB: Double, rate: Double,
        jitter: Double = 0
    ) -> [MemoryTrendFinding] {
        var findings: [MemoryTrendFinding] = []
        var step = 0
        while Double(step) * 10 <= minutes * 60 {
            let minute = Double(step) * 10 / 60
            let wobble = jitter == 0 ? 0 : (step % 2 == 0 ? jitter : -jitter)
            let megabytes = startMB + rate * minute + wobble
            findings += detector.observe(
                footprint: UInt64(megabytes * 1_048_576), at: start.addingTimeInterval(Double(step) * 10))
            step += 1
        }
        return findings
    }

    @Test("Vụ 25/12: tăng 5,3 MB mỗi phút thì báo một lần sau 20 phút, không báo lặp")
    func steadyLeak() throws {
        let start = Date(timeIntervalSince1970: 0)
        var short = MemoryTrendDetector(physicalMemory: 16 << 30)
        #expect(feed(&short, minutes: 19, start: start, startMB: 600, rate: 5.3, jitter: 4).isEmpty)
        var detector = MemoryTrendDetector(physicalMemory: 16 << 30)
        let all = feed(&detector, minutes: 60, start: start, startMB: 600, rate: 5.3, jitter: 4)
        let growth = all.compactMap { finding -> Double? in
            if case .steadyGrowth(let rate) = finding { return rate }
            return nil
        }
        #expect(growth.count == 1)
        let rate = try #require(growth.first)
        #expect(abs(rate - 5.3) < 0.3)
        #expect(MemoryTrendFinding.steadyGrowth(megabytesPerMinute: rate).event(at: start).code == .diagMemoryGrowth)
    }

    @Test("Không báo khi bộ nhớ đứng yên, dao động mạnh hay tăng chậm dưới ngưỡng")
    func noFalseAlarm() {
        let start = Date(timeIntervalSince1970: 0)
        var flat = MemoryTrendDetector(physicalMemory: 16 << 30)
        #expect(feed(&flat, minutes: 60, start: start, startMB: 800, rate: 0, jitter: 30).isEmpty)
        var slow = MemoryTrendDetector(physicalMemory: 16 << 30)
        #expect(feed(&slow, minutes: 60, start: start, startMB: 800, rate: 1).isEmpty)
        var noisy = MemoryTrendDetector(physicalMemory: 16 << 30)
        #expect(feed(&noisy, minutes: 60, start: start, startMB: 800, rate: 2.5, jitter: 200).isEmpty)
    }

    @Test("Máy ngủ giữa chừng (mẫu cách quá 60 giây) thì đo lại từ đầu")
    func gapResets() {
        var detector = MemoryTrendDetector(physicalMemory: 16 << 30)
        let start = Date(timeIntervalSince1970: 0)
        #expect(feed(&detector, minutes: 15, start: start, startMB: 500, rate: 5).isEmpty)
        let later = start.addingTimeInterval(3_600)
        #expect(feed(&detector, minutes: 15, start: later, startMB: 575, rate: 5).isEmpty)
        let resumed = later.addingTimeInterval(15 * 60 + 10)
        #expect(!feed(&detector, minutes: 10, start: resumed, startMB: 650, rate: 5).isEmpty)
    }

    @Test("Quá 80% bộ nhớ máy báo một lần, xuống dưới 70% mới cho báo lại; mẫu lùi giờ bị bỏ")
    func highUsage() {
        var detector = MemoryTrendDetector(physicalMemory: 1_000)
        let start = Date(timeIntervalSince1970: 0)
        #expect(detector.observe(footprint: 850, at: start) == [.highUsage(fraction: 0.85)])
        #expect(detector.observe(footprint: 900, at: start.addingTimeInterval(10)).isEmpty)
        #expect(detector.observe(footprint: 950, at: start.addingTimeInterval(5)).isEmpty)
        #expect(detector.observe(footprint: 600, at: start.addingTimeInterval(20)).isEmpty)
        #expect(detector.observe(footprint: 810, at: start.addingTimeInterval(30)) == [.highUsage(fraction: 0.81)])
        var unknown = MemoryTrendDetector(physicalMemory: 0)
        #expect(unknown.observe(footprint: .max, at: start).isEmpty)
    }
}
