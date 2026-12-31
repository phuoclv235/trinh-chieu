import CoreModel
import NodeSync
import SwiftUI

/// Dải "Máy này đang điều khiển từ …" sau khi máy dự phòng nhận điều khiển (TM.11, mẫu `standby-took`): liệt kê thứ máy
/// này chưa có kèm việc cần làm tay. Có rồi thì ô tự mất; bạn đóng được dải.
struct StandbyTookBand: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        if let took = environment.takeover.took {
            HStack(spacing: 0) {
                title(took)
                Rectangle().fill(Palette.line).frame(width: 1)
                missing
                IconButton(systemImage: "xmark", label: "Hide warning", small: true) {
                    environment.takeover.dismiss()
                }
                .padding(.horizontal, 8)
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(Palette.bgRaised)
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityElement(children: .contain)
        }
    }

    private func title(_ took: StandbyTakeover.Took) -> some View {
        let followers = environment.nodes.statuses.values.filter(\.connected).count
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Lamp(style: .steady(Palette.accent))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: StandbyText.tookOver(since: took.since, timeZone: .current))
                    .font(Typography.bodyStrong)
                    .foregroundStyle(Palette.text)
                Text(verbatim: StandbyText.tookOverDetail(masterName: took.masterName, followers: followers))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
            }
            .lineLimit(1)
        }
        .fixedSize()
        .padding(.leading, 16)
        .padding(.trailing, 20)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var missing: some View {
        let cells = Self.cells(environment.takeover.missing(environment))
        if cells.isEmpty {
            Text(verbatim: StandbyText.nothingMissing)
                .font(Typography.caption)
                .foregroundStyle(Palette.text2)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text(verbatim: StandbyText.missingTitle)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.late)
                .padding(.leading, 16)
                .padding(.trailing, 12)
            ForEach(cells) { cell in
                Rectangle().fill(Palette.line).frame(width: 1)
                view(cell)
            }
        }
    }

    private struct MissingCell: Identifiable {
        let item: StandbyText.Missing
        let line: StandbyText.Line
        var id: String { line.title }
    }

    /// Hai bước hỏng có thể ra cùng một dòng: chỉ giữ một ô.
    private static func cells(_ items: [StandbyText.Missing]) -> [MissingCell] {
        var seen: Set<String> = []
        return items.compactMap { item in
            guard let line = StandbyText.missing(item), seen.insert(line.title).inserted else { return nil }
            return MissingCell(item: item, line: line)
        }
    }

    private func view(_ cell: MissingCell) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: cell.line.title)
                    .font(Typography.controlStrong)
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                Text(verbatim: cell.line.detail)
                    .font(Typography.caption)
                    .foregroundStyle(Palette.text3)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            action(cell.item)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func action(_ item: StandbyText.Missing) -> some View {
        switch item {
        case .zoom(let isInstalled):
            if isInstalled { zoomButton }
        case .interpretation(let hasKeys):
            if hasKeys, let interpretation = environment.preflight.interpretation {
                Button {
                    interpretation.toggle(environment)
                } label: {
                    Text(verbatim: StandbyText.startInterpretation)
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        default:
            EmptyView()
        }
    }

    /// Một phòng thì bấm là vào; nhiều phòng thì chọn; chưa lưu phòng nào thì không có nút (thêm phòng ở ô Zoom).
    @ViewBuilder private var zoomButton: some View {
        let meeting = environment.zoomMeeting
        let rooms = meeting.book.rooms
        if rooms.count == 1, let room = rooms.first {
            Button {
                meeting.join(room)
            } label: {
                Text(verbatim: StandbyText.joinZoom)
            }
            .buttonStyle(ControlButtonStyle(small: true))
        } else if !rooms.isEmpty {
            Menu {
                ForEach(rooms) { room in
                    Button {
                        meeting.join(room)
                    } label: {
                        Text(verbatim: room.name)
                    }
                }
            } label: {
                Text(verbatim: StandbyText.joinZoom)
            }
            .menuStyle(.button)
            .buttonStyle(ControlButtonStyle(small: true))
            .fixedSize()
            .menuHover()
        }
    }
}
