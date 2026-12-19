import Foundation
import Testing

@testable import TrinhChieu

@Suite("Dò theo lời hát: lựa chọn từng bài và mặc định chung (TA.7 PR 2)", .serialized)
@MainActor struct LyricFollowModeTests {
    @Test("Mặc định chung thắng lựa chọn từng bài; Theo từng bài thì dùng lựa chọn của bài")
    func effectiveMode() {
        let id = UUID()
        let previous = UserDefaults.standard.string(forKey: LyricFollowCoordinator.defaultKey)
        defer {
            LyricFollowCoordinator.setMode(.off, for: id)
            if let previous {
                UserDefaults.standard.set(previous, forKey: LyricFollowCoordinator.defaultKey)
            } else {
                UserDefaults.standard.removeObject(forKey: LyricFollowCoordinator.defaultKey)
            }
        }
        LyricFollowCoordinator.setDefault(.perSong)
        #expect(LyricFollowCoordinator.effectiveMode(for: id) == .off)
        LyricFollowCoordinator.setMode(.hint, for: id)
        #expect(LyricFollowCoordinator.effectiveMode(for: id) == .hint)
        LyricFollowCoordinator.setDefault(.disabled)
        #expect(LyricFollowCoordinator.effectiveMode(for: id) == .off)
        LyricFollowCoordinator.setMode(.off, for: id)
        LyricFollowCoordinator.setDefault(.all)
        #expect(LyricFollowCoordinator.effectiveMode(for: id) == .hint)
    }

    @Test("Chưa nghe thì không có gợi ý nào")
    func noHintWhenIdle() {
        let follow = LyricFollowCoordinator()
        #expect(!follow.isListening)
        #expect(follow.hintIndex(for: .presentation(id: UUID(), arrangementID: nil)) == nil)
    }
}
