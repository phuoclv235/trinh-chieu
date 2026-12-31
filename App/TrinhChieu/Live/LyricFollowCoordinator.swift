import CoreModel
import Foundation
import LiveCaption
import Observation
import SwiftUI

/// Dò theo lời hát, chế độ Gợi ý (TA.7 PR 2, mẫu `design/live-follow.html` trạng thái `hint`, `no-asr`): khi bài đang
/// lên màn có bật dò và bộ nhận dạng đang chạy (Phiên dịch hoặc Chỉ nghe), lời nghe được đi qua ``LyricFollower``; gợi ý
/// làm thẻ trang đó có viền "Đang hát tới đây" 3 giây. **Không bao giờ tự sang trang** (chế độ Tự chuyển là PR 3, chỉ
/// mở khi đạt số đo); viền chỉ ở màn điều khiển, Màn LED và xem trước không đổi.
///
/// Không tự bật bộ nhận dạng (tính phí theo phút). Lựa chọn từng bài lưu theo máy ở ``modeKey(_:)``, không đổi tệp bộ
/// trình chiếu.
@MainActor @Observable final class LyricFollowCoordinator {
    enum Mode: String, CaseIterable {
        case off
        case hint
    }

    /// Thẻ đang được gợi ý (chỉ số trong chuỗi trang của nguồn đang lên màn).
    private(set) var hint: (source: LiveSource, index: Int)?
    /// Bộ nhận dạng đang chạy (Phiên dịch bật hoặc Chỉ nghe).
    private(set) var isListening = false
    /// Tăng mỗi lần đổi lựa chọn dò (từng bài hay mặc định chung) để giao diện vẽ lại.
    private(set) var modeRevision = 0

    /// Đổi lựa chọn của một bài từ giao diện.
    func choose(_ mode: Mode, for presentationID: UUID) {
        Self.setMode(mode, for: presentationID)
        modeRevision &+= 1
    }

    /// Đổi mặc định chung từ Cài đặt.
    func chooseDefault(_ value: Default) {
        Self.setDefault(value)
        modeRevision &+= 1
    }

    @ObservationIgnored private var follower: LyricFollower?
    @ObservationIgnored private var followed: (source: LiveSource, revision: Int)?
    @ObservationIgnored private var lastIndex: Int?
    @ObservationIgnored private var hintClear: Task<Void, Never>?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private let origin = Date()

    /// Viền gợi ý giữ chừng này giây.
    static let hintDuration: Duration = .seconds(3)

    static func modeKey(_ presentationID: UUID) -> String { "lyricFollow.\(presentationID.uuidString)" }

    /// Mặc định chung ở Cài đặt › Trực tiếp (mẫu trạng thái `settings`).
    enum Default: String, CaseIterable {
        case perSong
        case all
        case disabled
    }

    static let defaultKey = "lyricFollow.default"

    static var storedDefault: Default {
        UserDefaults.standard.string(forKey: defaultKey).flatMap(Default.init(rawValue:)) ?? .perSong
    }

    static func setDefault(_ value: Default) {
        UserDefaults.standard.set(value.rawValue, forKey: defaultKey)
    }

    /// Lựa chọn riêng của bài (chưa tính mặc định chung).
    static func mode(for presentationID: UUID) -> Mode {
        UserDefaults.standard.string(forKey: modeKey(presentationID)).flatMap(Mode.init(rawValue:)) ?? .off
    }

    /// Chế độ thật sự dùng: "Tắt hết" và "Gợi ý cho mọi bài" thắng lựa chọn từng bài.
    static func effectiveMode(for presentationID: UUID) -> Mode {
        switch storedDefault {
        case .disabled: return .off
        case .all: return .hint
        case .perSong: return mode(for: presentationID)
        }
    }

    static func setMode(_ mode: Mode, for presentationID: UUID) {
        if mode == .off {
            UserDefaults.standard.removeObject(forKey: modeKey(presentationID))
        } else {
            UserDefaults.standard.set(mode.rawValue, forKey: modeKey(presentationID))
        }
    }

    private var now: TimeInterval { Date().timeIntervalSince(origin) }

    /// Phiên nhận dạng bật hay tắt.
    func setListening(_ listening: Bool, environment: AppEnvironment) {
        guard listening != isListening else { return }
        isListening = listening
        if listening {
            ticker = Task { [weak self, weak environment] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(250))
                    guard let self, let environment else { return }
                    self.tick(environment)
                }
            }
        } else {
            ticker?.cancel()
            ticker = nil
            reset()
        }
    }

    /// Một đoạn nhận dạng (nháp hoặc chốt). Gọi trên luồng chính.
    func heard(_ text: String, segmentID: UUID, environment: AppEnvironment) {
        guard isListening, sync(environment) else { return }
        guard var follower else { return }
        let events = follower.heard(text, segmentID: segmentID, at: now)
        self.follower = follower
        apply(events)
    }

    private func tick(_ environment: AppEnvironment) {
        guard sync(environment), var follower else { return }
        let events = follower.tick(now: now)
        self.follower = follower
        apply(events)
    }

    /// Theo đúng bài và trang đang lên màn; trả `false` khi bài đang lên không bật dò.
    private func sync(_ environment: AppEnvironment) -> Bool {
        guard let state = environment.show?.state, let live = state.live, !state.isFrozen,
            let sequence = environment.sequence(for: live.source),
            let presentationID = sequence.slides.first?.presentationID,
            Self.effectiveMode(for: presentationID) == .hint
        else {
            reset()
            return false
        }
        let revision = environment.contentRevision
        if followed?.source != live.source || followed?.revision != revision || follower == nil {
            var fresh = LyricFollower(pages: LyricFollower.pages(of: sequence), autoAdvance: false)
            fresh.setCurrent(index: live.slideIndex, manual: false, at: now)
            follower = fresh
            followed = (live.source, revision)
            lastIndex = live.slideIndex
            clearHint()
        } else if lastIndex != live.slideIndex {
            // Người trực sang trang (bấm tay hay phím): bộ dò theo trang mới, gợi ý cũ bỏ.
            follower?.setCurrent(index: live.slideIndex, manual: true, at: now)
            lastIndex = live.slideIndex
            clearHint()
        }
        return true
    }

    private func apply(_ events: [LyricFollower.Event]) {
        for event in events {
            switch event {
            case .hint(let index, _), .advance(let index, _):
                guard let source = followed?.source else { continue }
                hint = (source, index)
                hintClear?.cancel()
                hintClear = Task { [weak self] in
                    try? await Task.sleep(for: Self.hintDuration)
                    guard !Task.isCancelled else { return }
                    self?.hint = nil
                }
            case .lost:
                clearHint()
            }
        }
    }

    private func clearHint() {
        hintClear?.cancel()
        hintClear = nil
        if hint != nil { hint = nil }
    }

    private func reset() {
        follower = nil
        followed = nil
        lastIndex = nil
        clearHint()
    }

    /// Chỉ số thẻ cần viền gợi ý cho nguồn đang xem.
    func hintIndex(for source: LiveSource) -> Int? {
        guard let hint, hint.source == source else { return nil }
        return hint.index
    }
}

/// Đèn "Dò theo lời hát" ở đầu khung trang (mẫu `design/live-follow.html`, trạng thái `hint` và `no-asr`). Chưa có bộ
/// nghe thì nhắc bật Chỉ nghe; Hệ thống không tự bật vì bộ nghe tính phí theo phút.
struct LyricFollowBadge: View {
    let presentationID: UUID
    /// Đầu khung hẹp: chỉ chấm trạng thái (câu ở chú giải) và nút Chỉ nghe dạng biểu tượng.
    var compact = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var interpretation

    var body: some View {
        let _ = environment.lyricFollow.modeRevision
        if LyricFollowCoordinator.effectiveMode(for: presentationID) == .hint {
            let listening = environment.lyricFollow.isListening
            let status =
                listening
                ? String(localized: "Dò theo lời hát · gợi ý") : String(localized: "Dò theo lời hát · đang chờ")
            HStack(spacing: 6) {
                Circle().fill(listening ? Palette.ok : Palette.text3).frame(width: 6, height: 6)
                    .help(Text(verbatim: status))
                    .accessibilityLabel(Text(verbatim: status))
                if !compact {
                    Text(verbatim: status)
                        .font(Typography.caption)
                        .foregroundStyle(listening ? Palette.text2 : Palette.text3)
                        .lineLimit(1)
                }
                if !listening {
                    Button {
                        interpretation.setListensWhenOff(true, environment: environment)
                    } label: {
                        if compact {
                            Image(systemName: "headphones").accessibilityLabel(Text("Chỉ nghe"))
                        } else {
                            Label {
                                Text("Chỉ nghe")
                            } icon: {
                                Image(systemName: "headphones")
                            }
                        }
                    }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                    .help(
                        Text(
                            verbatim:
                                "Bật Phiên dịch hoặc Chỉ nghe để dò theo lời hát. Hệ thống không tự bật vì bộ nghe tính phí theo phút."
                        ))
                }
            }
        }
    }
}
