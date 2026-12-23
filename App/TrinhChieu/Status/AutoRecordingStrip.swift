import CoreModel
import SwiftUI

/// Dải báo của tự ghi theo mục (TG.2, mẫu `design/recording.html` trạng thái "auto-warn", "auto-cap", "auto-orphan"):
/// còn ít phút tới trần (Ghi thêm 30 phút), đã tự dừng vì chạm trần, vẫn đang ghi sau khi đóng chương trình. Không có
/// hộp thoại: buổi đang chạy không bị chặn.
struct AutoRecordingStrip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let recording = environment.recording
        if let notice = recording.autoNotice {
            HStack(spacing: 12) {
                Image(systemName: icon(notice))
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.late)
                    .accessibilityHidden(true)
                message(notice, recording: recording)
                    .font(Typography.control)
                    .foregroundStyle(Palette.text2)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                buttons(notice, recording: recording)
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

    private func icon(_ notice: AutoRecordingNotice) -> String {
        switch notice {
        case .warn: "clock"
        case .capped: "record.circle"
        case .orphan: "exclamationmark.triangle.fill"
        }
    }

    private func message(_ notice: AutoRecordingNotice, recording: RecordingController) -> Text {
        let run = recording.autoRun
        let item = run?.itemTitle.map { " ở mục \u{201C}\($0)\u{201D}" } ?? ""
        switch notice {
        case .warn(let stopAt):
            let minutes = max(1, Int((stopAt.timeIntervalSinceNow / 60).rounded(.up)))
            return Text(verbatim: "Tự ghi sẽ dừng lúc \(RecordingFormat.clock(stopAt)), còn \(minutes) phút.")
                .foregroundColor(Palette.text).bold()
                + Text(verbatim: " Trần \(run?.capMinutes ?? 0) phút của hành động\(item).")
        case .capped(let at, let cap, let file):
            let name = file.map { " Tệp \u{201C}\($0)\u{201D} xem được ngay." } ?? ""
            return Text(verbatim: "Đã tự dừng ghi lúc \(RecordingFormat.clock(at))").foregroundColor(Palette.text)
                .bold()
                + Text(verbatim: " vì chạm trần \(cap) phút.\(name)")
        case .orphan:
            let stop = run.map { " Tự dừng lúc \(RecordingFormat.clock($0.stopAt)) nếu không dừng trước." } ?? ""
            let origin =
                run?.itemTitle.map { " (tự bắt đầu ở mục \u{201C}\($0)\u{201D} của chương trình vừa đóng)." } ?? "."
            return Text(verbatim: "Vẫn đang ghi hình").foregroundColor(Palette.text).bold()
                + Text(verbatim: origin + stop)
        }
    }

    @ViewBuilder private func buttons(_ notice: AutoRecordingNotice, recording: RecordingController) -> some View {
        switch notice {
        case .warn:
            Button("Để tự dừng") { recording.dismissAutoNotice() }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            Button {
                recording.extendAutoRecording()
            } label: {
                Label {
                    Text(verbatim: "Ghi thêm \(RecordingActionGuard.extendMinutes) phút")
                } icon: {
                    Image(systemName: "plus")
                }
            }
            .buttonStyle(ControlButtonStyle(kind: .primary, small: true))
        case .capped:
            Button {
                recording.revealInFinder()
            } label: {
                Label {
                    Text(verbatim: "Hiện trong Finder")
                } icon: {
                    Image(systemName: "folder")
                }
            }
            .buttonStyle(ControlButtonStyle(small: true))
            Button("Bỏ qua") { recording.dismissAutoNotice() }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
        case .orphan:
            Button("Bỏ qua") { recording.dismissAutoNotice() }
                .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            Button("Dừng ghi…") { environment.confirmStopRecording() }
                .buttonStyle(ControlButtonStyle(small: true))
        }
    }
}
