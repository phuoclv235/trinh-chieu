import Foundation
import Testing

@testable import CoreModel

/// Sinh số giả ngẫu nhiên có hạt giống (SplitMix64).
private struct SessionRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Quy tắc một bộ trình chiếu một phiên soạn (T1.14a mục 3).
@Suite("EditorSessions: một bộ một phiên soạn")
struct EditorSessionsTests {
    let a = fixedID(1)
    let b = fixedID(2)
    let c = fixedID(3)
    let d = fixedID(4)

    @Test("Mở cửa sổ cho bộ chưa mở ở đâu")
    func openWindow() {
        var sessions = EditorSessions()
        #expect(sessions.requestWindow(for: a) == .openWindow(a, closeInMain: false))
        #expect(sessions.windows == [a])
        #expect(sessions.main == nil)
    }

    @Test("Mở cửa sổ cho bộ đang mở ở cửa sổ chính: cửa sổ chính đóng bộ đó trước")
    func openWindowClosesMain() {
        var sessions = EditorSessions()
        #expect(sessions.requestMain(for: a) == .openInMain(a))
        #expect(sessions.requestWindow(for: a) == .openWindow(a, closeInMain: true))
        #expect(sessions.main == nil)
        #expect(sessions.windows == [a])
    }

    @Test("Mở lại bộ đã có cửa sổ: đưa cửa sổ lên trước, không tạo mới")
    func reopenFocuses() {
        var sessions = EditorSessions()
        _ = sessions.requestWindow(for: a)
        #expect(sessions.requestWindow(for: a) == .focusWindow(a))
        #expect(sessions.windows == [a])
    }

    @Test("Cửa sổ chính mở bộ đang có cửa sổ: đưa cửa sổ lên trước, cửa sổ chính không đổi")
    func mainFocusesExistingWindow() {
        var sessions = EditorSessions()
        _ = sessions.requestMain(for: b)
        _ = sessions.requestWindow(for: a)
        #expect(sessions.requestMain(for: a) == .focusWindow(a))
        #expect(sessions.main == b)
    }

    @Test("Cửa sổ chính mở bộ khác, rồi đóng")
    func mainOpenAndClose() {
        var sessions = EditorSessions()
        #expect(sessions.requestMain(for: a) == .openInMain(a))
        #expect(sessions.requestMain(for: b) == .openInMain(b))
        #expect(sessions.main == b)
        #expect(sessions.requestMain(for: nil) == nil)
        #expect(sessions.main == nil)
    }

    @Test("Tối đa 3 cửa sổ: cái thứ tư bị từ chối, không tự đóng hộ")
    func maxWindows() {
        var sessions = EditorSessions()
        for id in [a, b, c] {
            #expect(sessions.requestWindow(for: id) == .openWindow(id, closeInMain: false))
        }
        #expect(sessions.requestWindow(for: d) == .refusedTooManyWindows)
        #expect(sessions.windows == [a, b, c])
        #expect(sessions.requestWindow(for: b) == .focusWindow(b))
    }

    @Test("Bị từ chối thì bộ đang ở cửa sổ chính vẫn ở đó")
    func refusedKeepsMain() {
        var sessions = EditorSessions()
        _ = sessions.requestMain(for: d)
        for id in [a, b, c] { _ = sessions.requestWindow(for: id) }
        #expect(sessions.requestWindow(for: d) == .refusedTooManyWindows)
        #expect(sessions.main == d)
    }

    @Test("Đóng một cửa sổ thì mở được cửa sổ mới, thứ tự giữ nguyên")
    func closeWindow() {
        var sessions = EditorSessions()
        for id in [a, b, c] { _ = sessions.requestWindow(for: id) }
        sessions.closeWindow(b)
        #expect(sessions.windows == [a, c])
        #expect(sessions.requestWindow(for: d) == .openWindow(d, closeInMain: false))
        #expect(sessions.windows == [a, c, d])
        sessions.closeWindow(b)
        #expect(sessions.windows == [a, c, d])
    }

    @Test("Bộ bị xoá khỏi thư viện: đóng ở cửa sổ chính và bỏ khỏi cửa sổ")
    func removeDeleted() {
        var sessions = EditorSessions()
        _ = sessions.requestMain(for: a)
        _ = sessions.requestWindow(for: b)
        _ = sessions.requestWindow(for: c)
        sessions.removeDeleted([a, c, d])
        #expect(sessions.main == nil)
        #expect(sessions.windows == [b])
    }

    @Test("Khởi tạo từ trạng thái cũ: bỏ trùng, giới hạn 3, bộ có cửa sổ không ở cửa sổ chính")
    func initNormalizes() {
        let sessions = EditorSessions(main: a, windows: [a, b, b, c, d])
        #expect(sessions.windows == [a, b, c])
        #expect(sessions.main == nil)
        #expect(EditorSessions(main: d, windows: [a]).main == d)
    }

    @Test("1.000 chuỗi thao tác ngẫu nhiên: không mã nào vừa ở cửa sổ chính vừa ở cửa sổ, không trùng, không quá 3")
    func randomOperations() {
        var random = SessionRandom(state: 0x1414)
        let ids = (1...6).map(fixedID)
        for sequence in 0..<1_000 {
            var sessions = EditorSessions()
            for _ in 0..<Int.random(in: 1...40, using: &random) {
                let id = ids.randomElement(using: &random)!
                let before = sessions
                switch Int.random(in: 0..<5, using: &random) {
                case 0:
                    let outcome = sessions.requestWindow(for: id)
                    switch outcome {
                    case .openWindow(let opened, let closeInMain):
                        #expect(opened == id && sessions.windows.last == id)
                        #expect(closeInMain == (before.main == id))
                    case .focusWindow(let focused):
                        #expect(focused == id && before.windows.contains(id) && sessions == before)
                    case .refusedTooManyWindows:
                        #expect(before.windows.count == EditorSessions.maxWindows && sessions == before)
                    case .openInMain:
                        Issue.record("requestWindow không bao giờ mở ở cửa sổ chính")
                    }
                case 1:
                    let outcome = sessions.requestMain(for: Bool.random(using: &random) ? id : nil)
                    if case .focusWindow = outcome { #expect(sessions == before) }
                case 2: sessions.closeWindow(id)
                case 3: sessions.removeDeleted([id])
                default: _ = sessions.requestMain(for: nil)
                }
                let main = sessions.main
                #expect(main.map { !sessions.windows.contains($0) } ?? true, "Chuỗi \(sequence)")
                #expect(Set(sessions.windows).count == sessions.windows.count, "Chuỗi \(sequence)")
                #expect(sessions.windows.count <= EditorSessions.maxWindows, "Chuỗi \(sequence)")
            }
        }
    }
}
