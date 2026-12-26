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
                // G43: số phút còn lại đếm lùi. Chỉ dải báo (hiện vài phút trước trần) dựng lại mỗi 15 giây.
                TimelineView(.periodic(from: .now, by: 15)) { _ in
                    message(notice, recording: recording)
                }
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
        let item = run?.itemTitle.map { UIText.s(" ở mục \u{201C}%@\u{201D}", "\($0)") } ?? ""
        switch notice {
        case .warn(let stopAt):
            let minutes = max(1, Int((stopAt.timeIntervalSinceNow / 60).rounded(.up)))
            return Text(
                verbatim: UIText.s(
                    "Tự ghi sẽ dừng lúc %@, còn %@ phút.", "\(RecordingFormat.clock(stopAt))", "\(minutes)")
            )
            .foregroundColor(Palette.text).bold()
                + Text(verbatim: UIText.s(" Trần %@ phút của hành động%@.", "\(run?.capMinutes ?? 0)", "\(item)"))
        case .capped(let at, let cap, let file):
            let name = file.map { UIText.s(" Tệp \u{201C}%@\u{201D} xem được ngay.", "\($0)") } ?? ""
            return Text(verbatim: UIText.s("Đã tự dừng ghi lúc %@", "\(RecordingFormat.clock(at))")).foregroundColor(
                Palette.text
            )
            .bold()
                + Text(verbatim: UIText.s(" vì chạm trần %@ phút.%@", "\(cap)", "\(name)"))
        case .orphan:
            let stop =
                run.map { UIText.s(" Tự dừng lúc %@ nếu không dừng trước.", "\(RecordingFormat.clock($0.stopAt))") }
                ?? ""
            let origin =
                run?.itemTitle.map {
                    UIText.s(" (tự bắt đầu ở mục \u{201C}%@\u{201D} của chương trình vừa đóng).", "\($0)")
                } ?? "."
            return Text("Vẫn đang ghi hình").foregroundColor(Palette.text).bold()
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
                    Text(verbatim: UIText.s("Ghi thêm %@ phút", "\(RecordingActionGuard.extendMinutes)"))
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
                    Text("Hiện trong Finder")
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
