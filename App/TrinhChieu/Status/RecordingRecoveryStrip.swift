import CoreModel
import SwiftUI

/// Dải báo sau khi sập lúc đang ghi (TG.1 PR 3, mẫu `design/recording.html` trạng thái "crash"): tệp ghi dở vẫn xem
/// được tới lúc sập. Không tự ghi tiếp.
struct RecordingRecoveryStrip: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        let files = environment.recording.unfinishedFiles.map { URL(fileURLWithPath: $0) }
        if let last = files.last {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.late)
                    .accessibilityHidden(true)
                Text(verbatim: message(last: last, count: files.count))
                    .font(Typography.control)
                    .foregroundStyle(Palette.text)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    environment.recording.revealInFinder(files)
                } label: {
                    Label {
                        Text("Hiện trong Finder")
                    } icon: {
                        Image(systemName: "folder")
                    }
                }
                .buttonStyle(ControlButtonStyle(small: true))
                Button("Bỏ qua") { environment.recording.dismissUnfinished() }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
            }
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.vertical, 4)
            .frame(minHeight: 38)
            .background(Palette.late.opacity(0.1))
            .overlay(alignment: .bottom) { Hairline() }
            .accessibilityElement(children: .contain)
        }
    }

    private func message(last: URL, count: Int) -> String {
        let modified = (try? last.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        let until = modified.map { UIText.s(" tới %@", "\(RecordingFormat.clock($0))") } ?? ""
        let more = count > 1 ? UIText.s(" và %@ phần trước", "\(count - 1)") : ""
        return
            UIText.s(
                "Lần ghi trước chưa kết thúc đúng cách. Tệp vẫn xem được%@ (\u{201C}%@\u{201D}%@).", "\(until)",
                "\(last.lastPathComponent)", "\(more)")
    }
}

/// Các dải báo sau khi mở lại: khôi phục buổi chiếu, vừa nhận điều khiển (TM.11), bản ghi dở; dải tự ghi (TG.2). Gộp thành một view để `MainWindow.body` không
/// thêm biểu thức (CI-09).
struct StartupBanners: View {
    var body: some View {
        VStack(spacing: 0) {
            RecoveryBanner()
            StandbyTookBand()
            RecordingRecoveryStrip()
            AutoRecordingStrip()
        }
    }
}
