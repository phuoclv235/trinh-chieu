import AppKit
import CoreModel
import RenderEngine
import SwiftUI
import os

/// Nút LIVE (T1.25 mục 0 điểm 10, Phuoc 2026-12-15: "Nút Live để thao tác nhanh gắn hoặc không gắn Màn LED").
///
/// Tắt: Hệ thống đóng cửa sổ Đầu ra chính, không chiếm màn LED; mọi lớp, clip, âm thanh, Zoom vẫn chạy và khung xem
/// trước vẫn hiện đúng hình sẽ ra. Bật lại: cửa sổ đầu ra mở lại trên đúng màn đã gán (theo UUID màn), hiện ngay khung
/// đang có. Trạng thái lưu trong cài đặt máy, không vào `ShowState`; Màn hình nhắc, Cửa sổ phát, hình gửi Zoom không đổi.
extension AppEnvironment {
    /// Live đang bật: Đầu ra chính được phép gắn lên màn LED.
    var isMainOutputLive: Bool {
        settings.value.mainOutputAttached
    }

    /// Cách bộ gắn đầu ra giữ màn LED theo nút LIVE và ô "Khi Live tắt: để màn LED đen".
    var mainOutputHold: MainOutputHold {
        if settings.value.mainOutputAttached { return .attached }
        return settings.value.holdBlackWhenLiveOff ? .black : .released
    }

    /// Nút LIVE, Bảng lệnh (không có phím tắt, Phuoc 2026-12-23).
    func toggleMainOutput() {
        setMainOutputLive(!settings.value.mainOutputAttached)
    }

    func setMainOutputLive(_ live: Bool) {
        guard settings.value.mainOutputAttached != live else { return }
        settings.value.mainOutputAttached = live
        Logger(.output, "Outputs").notice(
            // giữ tiếng Việt: dòng nhật ký
            "Nút LIVE: \(live ? "gắn" : "gỡ", privacy: .public) màn LED")
        outputs.refresh()
    }

    /// Đổi ô "Khi Live tắt: để màn LED đen": có hiệu lực ngay nếu Live đang tắt.
    func setBlackWhenLiveOff(_ black: Bool) {
        settings.value.holdBlackWhenLiveOff = black
        outputs.refresh()
    }
}

/// Thanh nhắc khi mở app mà nút LIVE đang tắt (T1.25): lần trước bạn đã gỡ màn LED, Hệ thống giữ nguyên lựa chọn.
/// Bấm "Gắn màn LED" hay đóng thanh; bật Live ở chỗ khác thì thanh tự ẩn.
struct LiveOffReminder: View {
    @Environment(AppEnvironment.self) private var environment
    /// Chỉ nhắc một lần mỗi lần mở app.
    @State private var dismissed = false
    @State private var wasOffAtLaunch: Bool?

    var body: some View {
        // Khung luôn có (kể cả rỗng) để `onAppear` chạy một lần lúc mở cửa sổ.
        VStack(spacing: 0) {
            if wasOffAtLaunch == true, !dismissed, !environment.isMainOutputLive {
                HStack(spacing: 12) {
                    Text("LIVE TẮT")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.text2)
                    Text("Màn LED chưa gắn: hình chỉ hiện ở khung xem trước, chưa ra LED.")
                        .font(Typography.control)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        environment.setMainOutputLive(true)
                    } label: {
                        Text("Gắn màn LED")
                    }
                    .buttonStyle(ControlButtonStyle(small: true))
                    IconButton(systemImage: "xmark", label: "Hide warning", small: true) {
                        dismissed = true
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 12)
                .padding(.vertical, 4)
                .frame(minHeight: 38)
                .background(Palette.bgRaised)
                .overlay(alignment: .bottom) { Hairline() }
                .accessibilityElement(children: .contain)
            }
        }
        .onAppear {
            if wasOffAtLaunch == nil {
                wasOffAtLaunch = !environment.isMainOutputLive
            }
        }
    }
}

extension AppEnvironment {
    /// Lệnh ⌘K "Tắt kéo góc mọi đầu ra" (N8.2): lối thoát khi lỡ kéo góc làm không thấy gì trên màn. Chỉ tắt công tắc,
    /// giữ số đã chỉnh để bật lại được.
    func disableAllOutputWarps() {
        var assignments = settings.value.outputAssignments
        var changed = false
        for index in assignments.indices where assignments[index].warp?.enabled == true {
            assignments[index].warp?.enabled = false
            changed = true
        }
        guard changed else { return }
        settings.value.outputAssignments = assignments
        Logger(.output, "Outputs").notice("Tắt kéo góc mọi đầu ra")
        outputs.refresh()
    }

    /// Kéo góc đã lưu của một màn (N8.3), đã sửa nếu số trong cài đặt hỏng.
    func outputWarp(forDisplay uuid: String) -> OutputWarp {
        settings.value.outputAssignments.first { $0.displayUUID == uuid }?.warp?.repaired() ?? .identity
    }

    /// Lưu kéo góc của một màn đã gán vai và đẩy ngay ra màn (N8.3). Màn chưa gán vai thì bỏ qua: kéo góc đi theo
    /// dòng gán vai trong cài đặt.
    func saveOutputWarp(_ warp: OutputWarp, forDisplay uuid: String) {
        var assignments = settings.value.outputAssignments
        guard let index = assignments.firstIndex(where: { $0.displayUUID == uuid }) else { return }
        let value: OutputWarp? = warp == .identity ? nil : warp
        guard assignments[index].warp != value else { return }
        assignments[index].warp = value
        settings.value.outputAssignments = assignments
        outputs.previewWarp(value, forDisplay: uuid)
    }
}

extension AppEnvironment {
    /// Bật ảnh thử `pattern` (hay tắt khi `nil`) cho đầu ra `role` (N6 PR 2, mẫu `design/test-patterns.html`). Lớp đè
    /// theo đầu ra, không phải lệnh trình chiếu: không vào chương trình, sổ khôi phục hay nhật ký buổi nhóm; các đầu ra
    /// khác chạy tiếp. Màn LED đang chiếu chương trình (đã gắn, Live bật) thì hỏi lại trước khi thay hình; đang có ảnh
    /// thử thì đổi kiểu thẳng, không hỏi lại.
    func requestTestPattern(_ pattern: TestPattern?, for role: OutputRole) {
        guard let pattern else {
            outputs.setTestPattern(nil, for: role, viewingArea: .full)
            return
        }
        let onAir = outputs.attached[role] != nil && !(role == .program && outputs.isMainHeld)
        if role == .program, onAir, outputs.testPatterns[.program] == nil,
            !TestPatternPrompt.confirm(pattern: pattern)
        {
            return
        }
        let area = role == .program ? viewingArea(for: .program) : .full
        outputs.setTestPattern(pattern, for: role, viewingArea: area)
    }

    /// Tắt ảnh thử ở mọi đầu ra, đầu ra trở lại cảnh đang chiếu (cắt thẳng).
    func clearTestPatterns() {
        for role in outputs.testPatterns.keys {
            outputs.setTestPattern(nil, for: role, viewingArea: .full)
        }
    }
}

/// Hộp hỏi lại khi bật ảnh thử trên màn LED đang chiếu (mẫu `test-patterns.html` trạng thái "confirm"): nút mặc định
/// là Huỷ để Enter vô tình không đưa ảnh thử lên trước hội chúng.
@MainActor enum TestPatternPrompt {
    static func confirm(pattern: TestPattern) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Màn LED đang chiếu chương trình")
        alert.informativeText =
            UIText.s(
                """
                Ảnh thử %@ sẽ thay hình trên LED cho tới khi bạn tắt. Hội chúng sẽ thấy ảnh thử. Trình \
                chiếu vẫn chạy bên dưới.
                """, "\(pattern.title)")
        let cancel = alert.addButton(withTitle: String(localized: "Huỷ"))
        let show = alert.addButton(withTitle: String(localized: "Hiện ảnh thử trên LED"))
        show.hasDestructiveAction = true
        cancel.keyEquivalent = "\r"
        show.keyEquivalent = ""
        return alert.runModal() == .alertSecondButtonReturn
    }
}
