import CoreModel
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
        return settings.value.blackWhenLiveOff ? .black : .released
    }

    /// `⌘B`, nút LIVE, Bảng lệnh.
    func toggleMainOutput() {
        setMainOutputLive(!settings.value.mainOutputAttached)
    }

    func setMainOutputLive(_ live: Bool) {
        guard settings.value.mainOutputAttached != live else { return }
        settings.value.mainOutputAttached = live
        Logger(.output, "Outputs").notice(
            "Nút LIVE: \(live ? "gắn" : "gỡ", privacy: .public) màn LED")
        outputs.refresh()
    }

    /// Đổi ô "Khi Live tắt: để màn LED đen": có hiệu lực ngay nếu Live đang tắt.
    func setBlackWhenLiveOff(_ black: Bool) {
        settings.value.blackWhenLiveOff = black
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
                    Text(verbatim: "LIVE TẮT")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Palette.text2)
                    Text(verbatim: "Màn LED chưa gắn: hình chỉ hiện ở khung xem trước, chưa ra LED.")
                        .font(Typography.control)
                        .foregroundStyle(Palette.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        environment.setMainOutputLive(true)
                    } label: {
                        Text(verbatim: "Gắn màn LED (⌘B)")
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
}
