import CoreModel
import SwiftUI

/// Ngăn kéo của vùng giữa chế độ Trực tiếp (Phuoc 2026-12-20): thanh mảnh ở đáy vùng giữa, hai ngăn "Trang chiếu & Media"
/// và "Bảng Zoom" (`⌥S`). Bấm ngăn Bảng Zoom thì Bảng Sân khấu trượt lên thay chỗ hai khung; bấm lại hoặc bấm ngăn kia thì
/// trả về. Cùng một khoá `live.stageBoard` với nút Bảng ở ô Zoom, khung Sân khấu thu nhỏ ở ô Zoom và phím `⌥S`.
///
/// Tự trả về Trang chiếu & Media khi bấm khung Chương trình, khung Thư viện (Bài hát), khung xem trước LED hay Màn nhắc
/// (``View/returnsToSlidesOnTap()``).
struct LiveCenterDrawer: View {
    static let height: CGFloat = 28

    @Environment(AppEnvironment.self) private var environment
    @AppStorage(LiveCenterPane.storageKey) private var showsStageBoard = false

    var body: some View {
        let meeting = environment.zoomMeeting
        let isLive = environment.show?.state.pinnedInput?.id == .zoomFeed(.stage)
        HStack(spacing: 0) {
            let origin = environment.browseOrigin
            tab(
                title: String(localized: "Trang chiếu & Media"), systemImage: "rectangle.split.2x1",
                selected: !showsStageBoard,
                tint: origin?.color ?? Palette.accent,
                source: origin.map {
                    (color: $0.color, title: $0.title(planPosition: environment.planPosition(of: $0)))
                }
            ) {
                LiveCenterPane.set(boardOpen: false)
            }
            Rectangle().fill(Palette.line).frame(width: 1).padding(.vertical, 6)
            tab(
                title: String(localized: "Bảng Zoom"), systemImage: "rectangle.3.group", selected: showsStageBoard,
                key: "⌥S",
                tint: Palette.layerZoom
            ) {
                LiveCenterPane.set(boardOpen: !showsStageBoard)
            }
            if let status = LiveCenterPane.zoomStatus(
                inRoom: meeting.currentRoom != nil, guests: meeting.guests.count, isLive: isLive)
            {
                HStack(spacing: 6) {
                    Lamp(style: isLive ? .breathing(Palette.ok) : .steady(Palette.ok))
                    Text(verbatim: status)
                        .font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
                }
                .padding(.leading, 10)
                .allowsHitTesting(false)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background(Palette.bgPanel)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    /// `tint`: màu vạch trên ngăn đang mở theo nguồn (cam Chương trình, tím Thư viện, hồng Bảng Zoom). `source`: chấm
    /// màu và tên nguồn của khung trang, để khi đang xem Bảng Zoom vẫn biết bấm về sẽ gặp bài nào (mục 5 mẫu
    /// `design/ui-fix-0926.html`).
    private func tab(
        title: String, systemImage: String, selected: Bool, key: String? = nil, tint: Color,
        source: (color: Color, title: String)? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: systemImage).font(.system(size: 11))
                Text(verbatim: title).font(selected ? Typography.controlStrong : Typography.control).lineLimit(1)
                if let source {
                    Circle().fill(source.color).frame(width: 6, height: 6)
                    Text(verbatim: source.title)
                        .font(Typography.small).foregroundStyle(Palette.text3).lineLimit(1)
                }
                if let key { KeyCap(keys: key, bare: true) }
            }
            .foregroundStyle(selected ? Palette.text : Palette.text2)
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
            .background(selected ? Palette.bgPressed : Color.clear)
            .overlay(alignment: .top) {
                if selected { Rectangle().fill(tint).frame(height: 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .help(Text(verbatim: key == nil ? title : "\(title) (\(key ?? ""))"))
    }
}

/// Ngăn đang hiện ở vùng giữa: Trang chiếu & Media hay Bảng Zoom. Lưu ở `UserDefaults` (khoá cũ `live.stageBoard`, giữ
/// để bản trước mở lại đúng ngăn).
enum LiveCenterPane {
    static let storageKey = "live.stageBoard"

    @MainActor
    static func set(boardOpen: Bool) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: storageKey) != boardOpen else { return }
        withAnimation(.easeInOut(duration: 0.18)) {
            defaults.set(boardOpen, forKey: storageKey)
        }
    }

    /// Dòng trạng thái cạnh ngăn Bảng Zoom: chưa vào phòng thì không hiện gì.
    static func zoomStatus(inRoom: Bool, guests: Int, isLive: Bool) -> String? {
        guard inRoom else { return nil }
        return UIText.s("%@ người dự · ", "\(guests)")
            + (isLive ? String(localized: "Sân khấu đang trên LED") : String(localized: "Sân khấu chưa lên màn"))
    }
}

extension View {
    /// Bấm vào khung này thì vùng giữa trả về Trang chiếu & Media (đóng Bảng Zoom). Cử chỉ chạy song song, không chặn
    /// nút, bấm đúp hay kéo thả của khung.
    func returnsToSlidesOnTap() -> some View {
        simultaneousGesture(TapGesture().onEnded { LiveCenterPane.set(boardOpen: false) })
    }
}
