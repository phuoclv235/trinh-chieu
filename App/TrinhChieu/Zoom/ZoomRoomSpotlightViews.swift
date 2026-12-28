import AppKit
import CoreModel
import SwiftUI

/// Tiêu điểm phòng Zoom (TZ.20, mẫu `design/zoom-room-spotlight.html`, Phuoc chọn A 2026-12-28): nút hồng trên từng
/// dòng Người dự, dải đầu cột, nút gỡ nhanh ở ô Zoom. Màu hồng Zoom (`Palette.layerZoom`) tách với cam của Tiêu điểm LED.

extension ZoomRoomSpotlight.Failure {
    /// Câu báo cho người trực: nói đúng việc cần làm.
    var message: String {
        switch self {
        case .bridgeOutdated:
            return String(localized: "Cầu nối Zoom cần cập nhật để đặt tiêu điểm phòng.")
        case .notInMeeting:
            return String(localized: "Oneway Studio chưa vào phòng Zoom.")
        case .noPrivilege:
            return String(
                localized:
                    "Oneway Studio chưa là chủ phòng hay đồng chủ trì. Nhờ chủ phòng chọn Oneway Studio, bấm … rồi “Make co-host”."
            )
        case .notEnoughCameras:
            return String(localized: "Zoom cần ít nhất 3 người bật camera mới cho đặt tiêu điểm.")
        case .full:
            return String(localized: "Đã đủ 9 người tiêu điểm phòng. Bỏ bớt một người, hoặc bấm thường để thay hết.")
        case .cameraOff:
            return String(localized: "Zoom chỉ cho tiêu điểm người đang bật camera.")
        case .notAllowed:
            return String(localized: "Zoom không cho đặt tiêu điểm người này.")
        case .notSpotlighted:
            return String(localized: "Người này không còn trong tiêu điểm phòng.")
        case .timeout:
            return String(localized: "Zoom chưa trả lời. Hệ thống giữ nguyên tiêu điểm cũ.")
        case .sdk:
            return String(localized: "Zoom chưa đặt được tiêu điểm. Thử lại sau giây lát.")
        }
    }
}

/// Biểu tượng hình camera có dấu cộng, cho mọi chỗ của Tiêu điểm phòng Zoom.
enum RoomSpotlightGlyph {
    static let name = "video.badge.plus"
}

/// Nút hồng của một người ở cột Người dự: bấm thay hết, ⌥ bấm thêm, đang hồng thì bỏ.
struct RoomSpotlightButton: View {
    let id: StageTileID
    @Environment(AppEnvironment.self) private var environment
    @State private var isHovered = false
    @State private var blink = false

    var body: some View {
        let meeting = environment.zoomMeeting
        let user = Self.participant(id)
        let isOn = user.map { meeting.roomSpotlight.contains($0) } ?? false
        let isPending = user != nil && meeting.roomSpotlightPending?.personID == user
        let blocker = isOn ? meeting.roomSpotlightBlocker : meeting.personSpotlightBlocker(for: id)
        let enabled = blocker == nil && meeting.roomSpotlightPending == nil
        Button {
            meeting.tapRoomSpotlight(id, additive: NSEvent.modifierFlags.contains(.option))
        } label: {
            Image(systemName: RoomSpotlightGlyph.name)
                .font(.system(size: 10.5, weight: .medium))
                .frame(width: Metrics.controlHeightSmall, height: Metrics.controlHeightSmall)
                .foregroundStyle(
                    isOn && !isPending
                        ? Palette.bgWindow
                        : (enabled
                            ? (isHovered || isPending ? Palette.layerZoom : Palette.text2) : Palette.textDisabled)
                )
                .background(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .fill(
                            isOn && !isPending
                                ? Palette.layerZoom : (isHovered && enabled ? Palette.bgHover : Palette.bgRaised))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .strokeBorder(isPending || isOn ? Palette.layerZoom : Palette.lineStrong, lineWidth: 1)
                )
                .opacity(isPending && blink ? 0.45 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .onHover { isHovered = $0 }
        .help(Text(verbatim: helpText(isOn: isOn, blocker: blocker)))
        .accessibilityLabel(Text("Tiêu điểm phòng Zoom"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .task(id: isPending) {
            blink = false
            guard isPending else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                withAnimation(.easeInOut(duration: 0.4)) { blink.toggle() }
            }
        }
    }

    private static func participant(_ id: StageTileID) -> UInt32? {
        if case .participant(let value) = id { return value }
        return nil
    }

    private func helpText(isOn: Bool, blocker: ZoomRoomSpotlight.Failure?) -> String {
        if let blocker { return blocker.message }
        return isOn
            ? String(localized: "Bỏ người này khỏi tiêu điểm phòng Zoom")
            : String(localized: "Tiêu điểm cho cả phòng Zoom (giữ ⌥ khi bấm: thêm người, tối đa 9)")
    }
}

/// Dải đầu cột Người dự: ai đang được tiêu điểm cả phòng, nút Bỏ hết; lời báo khi Zoom từ chối hay thiếu quyền.
struct RoomSpotlightBand: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let meeting = environment.zoomMeeting
        if meeting.roomSpotlightAvailable {
            content(meeting)
        }
    }

    @ViewBuilder private func content(_ meeting: ZoomMeetingController) -> some View {
        let names = meeting.roomSpotlight.compactMap { id in
            meeting.roster.participants.first { $0.id == id }?.displayName
        }
        if let notice = meeting.roomSpotlightNotice ?? meeting.roomSpotlightBlocker.flatMap(Self.standing) {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 10)).foregroundStyle(Palette.late)
                Text(verbatim: notice.message)
                    .font(Typography.small).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if meeting.roomSpotlightNotice != nil {
                    Button {
                        meeting.dismissRoomSpotlightFailure()
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                    }
                    .buttonStyle(.plain).foregroundStyle(Palette.text3)
                    .accessibilityLabel(Text("Đóng"))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.late.opacity(0.08)))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.late.opacity(0.5), lineWidth: 1)
            )
            .task(id: meeting.roomSpotlightNotice) {
                guard meeting.roomSpotlightNotice != nil else { return }
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { meeting.dismissRoomSpotlightFailure() }
            }
        } else if !names.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: RoomSpotlightGlyph.name).font(.system(size: 10)).foregroundStyle(Palette.layerZoom)
                Text(verbatim: UIText.s("Tiêu điểm phòng: %@", names.joined(separator: ", ")))
                    .font(Typography.small).foregroundStyle(Palette.text)
                    .lineLimit(2)
                Spacer(minLength: 0)
                RoomSpotlightClearButton()
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.layerZoom.opacity(0.14)))
            .overlay(
                RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(
                    Palette.layerZoom.opacity(0.55), lineWidth: 1))
        }
    }

    /// Lý do mờ nút kéo dài (thiếu quyền, Cầu nối cũ) thì hiện thường trực; chưa vào phòng thì không.
    private static func standing(_ failure: ZoomRoomSpotlight.Failure) -> ZoomRoomSpotlight.Failure? {
        failure == .notInMeeting ? nil : failure
    }
}

/// Nút "Gỡ tiêu điểm" (Phuoc 2026-12-28: "Bổ sung thêm nút Gỡ Spotlight để gỡ nhanh trong khung Zoom"): bỏ hết tiêu
/// điểm của cả phòng Zoom một lần bấm. Dùng ở dải đầu cột Người dự và ô Zoom màn Trực tiếp.
struct RoomSpotlightClearButton: View {
    var compact = false
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let meeting = environment.zoomMeeting
        let blocked = meeting.roomSpotlightBlocker != nil || meeting.roomSpotlightPending != nil
        Button {
            meeting.clearRoomSpotlight()
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                Text("Gỡ tiêu điểm").lineLimit(1)
            }
            .font(Typography.small)
            .padding(.horizontal, 7)
            .frame(height: compact ? 16 : 20)
            .foregroundStyle(blocked ? Palette.textDisabled : Palette.layerZoom)
            .background(Capsule().fill(Palette.layerZoom.opacity(0.14)))
            .overlay(Capsule().strokeBorder(Palette.layerZoom.opacity(0.55), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(blocked || meeting.roomSpotlight.isEmpty)
        .help(
            Text(
                verbatim: meeting.roomSpotlightBlocker?.message
                    ?? String(localized: "Gỡ hết tiêu điểm của cả phòng Zoom")))
    }
}
