import CoreModel
import SwiftUI

/// Hộp thoại "Tạo Vòng trước giờ nhóm" (TD.6 PR 2, mẫu `design/live.html` trạng thái "Vòng: hộp thoại tạo", Phuoc
/// duyệt 2026-12-02): tên, thứ tự media (kéo để đổi, số giây riêng từng ảnh, chữ cam đất khi đã chỉnh riêng, media
/// thiếu tệp có nhãn), số giây mỗi ảnh, đồng hồ đếm ngược và góc, ba lựa chọn "Khi tới giờ bắt đầu", dòng tóm tắt.
struct PreServiceLoopSheet: View {
    let draft: PreServiceLoopDraft
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    /// Một dòng của danh sách; `id` riêng để cùng một media thêm hai lần vẫn kéo được.
    struct Row: Identifiable, Equatable {
        let id = UUID()
        var mediaID: MediaID
        /// Số giây riêng của ảnh; `nil` theo số giây chung.
        var holdSeconds: Double?
    }

    @State private var title = ""
    @State private var rows: [Row] = []
    @State private var secondsPerImage: Double = 8
    @State private var countdown = true
    @State private var corner: PreServiceLoop.Corner = .bottomTrailing
    @State private var when: PlannedStartBehavior = .wait
    @State private var warning: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Tạo Vòng trước giờ nhóm")
                .font(Typography.blockTitle)
                .foregroundStyle(Palette.text)
            Text(verbatim: Self.lead)
                .font(Typography.body)
                .foregroundStyle(Palette.text2)
                .fixedSize(horizontal: false, vertical: true)
            field(String(localized: "Tên")) {
                TextField(text: $title) { Text("Tên vòng") }
                    .textFieldStyle(.roundedBorder)
            }
            field(
                String(localized: "Thứ tự"),
                hint: UIText.s("kéo để đổi · sửa số giây riêng từng ảnh · %@ media", "\(rows.count)")
            ) {
                list
            }
            HStack(alignment: .top, spacing: 24) {
                field(String(localized: "Mỗi ảnh đứng"), hint: String(localized: "3 đến 120 giây")) {
                    HStack(spacing: 6) {
                        secondsField($secondsPerImage)
                        Text("giây").font(Typography.body).foregroundStyle(Palette.text2)
                    }
                }
                field(countdownTitle) {
                    HStack(spacing: 8) {
                        Toggle(isOn: $countdown) { EmptyView() }
                            .toggleStyle(.switch)
                            .labelsHidden()
                            .disabled(startDate == nil)
                        Picker(selection: $corner) {
                            ForEach(PreServiceLoop.Corner.allCases, id: \.self) { corner in
                                Text(verbatim: Self.cornerName(corner)).tag(corner)
                            }
                        } label: {
                            EmptyView()
                        }
                        .labelsHidden()
                        .frame(width: 150)
                        .disabled(!countdown || startDate == nil)
                    }
                }
            }
            field(String(localized: "Khi tới giờ bắt đầu")) {
                VStack(alignment: .leading, spacing: 6) {
                    Picker(selection: $when) {
                        Text("Chờ bấm").tag(PlannedStartBehavior.wait)
                        Text("Dừng ở trang đang chiếu").tag(PlannedStartBehavior.stop)
                        Text("Sang mục kế").tag(PlannedStartBehavior.goNext)
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(verbatim: Self.whenHint(when))
                        .font(Typography.small)
                        .foregroundStyle(Palette.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let warning {
                Text(verbatim: warning)
                    .font(Typography.small)
                    .foregroundStyle(Palette.late)
            }
            HStack(spacing: 8) {
                summaryText
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    dismiss()
                } label: {
                    Text("Huỷ")
                }
                .buttonStyle(ControlButtonStyle())
                .keyboardShortcut(.cancelAction)
                Button(action: create) {
                    Text("Tạo vòng")
                }
                .buttonStyle(ControlButtonStyle(kind: .primary))
                .keyboardShortcut(.defaultAction)
                .disabled(rows.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 620)
        .background(Palette.bgOverlay)
        .onAppear {
            title = AppEnvironment.defaultLoopTitle(now: Date())
            rows = draft.media.filter { environment.library?.media[$0]?.kind != .audio }.map { Row(mediaID: $0) }
            countdown = startDate != nil
        }
    }

    // MARK: - Danh sách

    private var list: some View {
        VStack(spacing: 0) {
            if rows.isEmpty {
                Text("Chưa có media. Bấm “Thêm media” để chọn ảnh, video từ thư viện.")
                    .font(Typography.small)
                    .foregroundStyle(Palette.text3)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                List {
                    ForEach($rows) { $row in
                        rowView($row)
                            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 8))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    .onMove { rows.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(height: min(CGFloat(rows.count), 6) * 46 + 8)
            }
            Hairline()
            HStack {
                addMenu
                Spacer()
            }
            .padding(6)
        }
        .background(RoundedRectangle(cornerRadius: Metrics.radius).fill(Palette.bgStage))
        .overlay(RoundedRectangle(cornerRadius: Metrics.radius).strokeBorder(Palette.line))
    }

    private func rowView(_ row: Binding<Row>) -> some View {
        let info = environment.library?.media[row.wrappedValue.mediaID]
        let isMissing = info == nil || environment.content?.mediaURL(row.wrappedValue.mediaID) == nil
        let isVideo = info?.kind == .video
        let isCustom = row.wrappedValue.holdSeconds != nil
        return HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11))
                .foregroundStyle(Palette.text3)
                .help(Text("Kéo để đổi thứ tự"))
            Group {
                if let info {
                    MediaThumbnailView(info: info, isMissing: isMissing)
                } else {
                    Palette.bgRaised
                }
            }
            .frame(width: 58, height: 33)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            Text(verbatim: info?.originalName ?? String(localized: "Media đã xoá"))
                .font(Typography.body)
                .foregroundStyle(isMissing ? Palette.text3 : Palette.text)
                .strikethrough(isMissing)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if isMissing {
                Pill(text: String(localized: "Thiếu tệp"), foreground: Palette.text2, background: Palette.bgRaised)
                    .help(Text("Trang này giữ nền của trang trước, vẫn sang trang đúng nhịp"))
            }
            if isVideo && !isMissing {
                Text(verbatim: Self.videoText(info?.duration))
                    .font(Typography.numberSmall)
                    .foregroundStyle(Palette.text3)
            } else {
                HStack(spacing: 4) {
                    secondsField(
                        Binding(
                            get: { row.wrappedValue.holdSeconds ?? secondsPerImage },
                            set: { value in
                                let clamped = AppEnvironment.clampImageSeconds(value)
                                row.wrappedValue.holdSeconds = clamped == secondsPerImage ? nil : clamped
                            }),
                        custom: isCustom)
                    Text("giây")
                        .font(Typography.numberSmall)
                        .foregroundStyle(isCustom ? Palette.accent : Palette.text3)
                }
                .help(Text(verbatim: isCustom ? Self.customHint : String(localized: "Theo số giây chung")))
                .contextMenu {
                    Button {
                        row.wrappedValue.holdSeconds = nil
                    } label: {
                        Text("Theo số giây chung")
                    }
                    .disabled(!isCustom)
                }
            }
            IconButton(systemImage: "xmark", label: "Bỏ khỏi vòng", small: true) {
                rows.removeAll { $0.id == row.wrappedValue.id }
            }
        }
        .frame(height: 46)
    }

    private var addMenu: some View {
        Menu {
            let items = environment.loopCandidateMedia
            if items.isEmpty {
                Text("Thư viện chưa có ảnh hay video")
            }
            ForEach(items, id: \.id) { info in
                Button {
                    rows.append(Row(mediaID: info.id))
                } label: {
                    Label(info.originalName, systemImage: info.kind == .video ? "film" : "photo")
                }
            }
        } label: {
            Label {
                Text("Thêm media")
            } icon: {
                Image(systemName: "plus")
            }
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
        .disabled(rows.count >= PreServiceLoop.maxSlides)
    }

    private func secondsField(_ value: Binding<Double>, custom: Bool = false) -> some View {
        TextField(
            "", value: Binding(get: { Int(value.wrappedValue.rounded()) }, set: { value.wrappedValue = Double($0) }),
            format: .number
        )
        .textFieldStyle(.roundedBorder)
        .multilineTextAlignment(.trailing)
        .foregroundStyle(custom ? Palette.accent : Palette.text)
        .frame(width: 56)
    }

    // MARK: - Chữ

    private static let lead =
        String(
            localized: """
                Hệ thống dựng một bộ trình chiếu tự lặp từ các media bạn đã chọn, mỗi media một trang. \
                Bạn sửa vòng sau như sửa một bài bình thường.
                """)

    private static let customHint = String(localized: "Đã chỉnh riêng, chuột phải để về số giây chung")

    private var startDate: Date? { environment.activePlanStartDate }

    private var countdownTitle: String {
        guard let start = startDate else {
            return String(localized: "Đồng hồ đếm ngược (chương trình chưa có giờ bắt đầu)")
        }
        return UIText.s("Đồng hồ đếm ngược tới %@", "\(LiveClock.shortTime(start))")
    }

    static func cornerName(_ corner: PreServiceLoop.Corner) -> String {
        switch corner {
        case .bottomTrailing: return String(localized: "Góc dưới phải")
        case .bottomLeading: return String(localized: "Góc dưới trái")
        case .topTrailing: return String(localized: "Góc trên phải")
        case .topLeading: return String(localized: "Góc trên trái")
        }
    }

    static func whenHint(_ behavior: PlannedStartBehavior) -> String {
        switch behavior {
        case .wait:
            return String(
                localized: """
                    Vòng chạy tiếp, đồng hồ dừng ở 00:00, màn điều khiển hiện cảnh báo. \
                    Không có gì tự đổi trên màn LED. (mặc định)
                    """)
        case .stop: return String(localized: "Huỷ tự sang trang, nhạc mờ dần 3 giây, hình giữ nguyên.")
        case .goNext: return String(localized: "Đúng một lệnh sang mục kế của chương trình, nhạc mờ dần.")
        }
    }

    static func videoText(_ duration: Double?) -> String {
        guard let duration, duration.isFinite, duration > 0 else { return String(localized: "hết video") }
        let seconds = Int(duration.rounded())
        return String(format: "%d:%02d · hết video", seconds / 60, seconds % 60)
    }

    /// "6 trang · một vòng khoảng 3 phút 14 giây".
    static func summary(pages: Int, seconds: Double?) -> String {
        guard let seconds else { return UIText.s("%@ trang · có video chưa rõ thời lượng", "\(pages)") }
        let total = Int(seconds.rounded())
        let length =
            total >= 60
            ? UIText.s("%@ phút %@ giây", "\(total / 60)", "\(total % 60)") : UIText.s("%@ giây", "\(total)")
        return UIText.s("%@ trang · một vòng khoảng %@", "\(pages)", "\(length)")
    }

    private var entries: [PreServiceLoop.Entry] {
        rows.map { environment.loopEntry($0.mediaID, holdSeconds: $0.holdSeconds) }
    }

    private var summaryText: some View {
        let seconds = AppEnvironment.loopDuration(entries, secondsPerImage: secondsPerImage)
        return Text(verbatim: Self.summary(pages: rows.count, seconds: seconds))
            .font(Typography.small)
            .foregroundStyle(Palette.text2)
    }

    private func field<Content: View>(
        _ title: String, hint: String? = nil, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(verbatim: title).font(Typography.caption).foregroundStyle(Palette.text2)
                if let hint {
                    Text(verbatim: hint).font(Typography.small).foregroundStyle(Palette.text3)
                }
            }
            content()
        }
    }

    // MARK: - Tạo

    private func create() {
        // TB.5 PR 3: đồng hồ của vòng là khối đếm ngược trên LED kiểu Góc (neo theo góc đã chọn), không còn khối chữ.
        let led = countdown ? startDate.map { environment.loopLedCountdown(until: $0, corner: corner) } : nil
        let options = PreServiceLoop.Options(
            secondsPerImage: AppEnvironment.clampImageSeconds(secondsPerImage),
            countdown: countdown && startDate != nil, countdownCorner: corner, ledCountdown: led)
        let warnings = environment.createPreServiceLoop(
            title: title, entries: entries, options: options, atPlannedStart: when)
        if warnings.contains(.empty) {
            warning = String(localized: "Không có ảnh hay video nào dùng được: vòng chưa được tạo.")
            return
        }
        // G27: bỏ bớt media thì báo ở màn Trực tiếp sau khi đóng hộp, không lặng lẽ (chọn 230 ảnh chỉ còn 200 trang).
        for case .truncated(let dropped) in warnings {
            environment.slideAttachNotice = SlideAttachNotice(
                text: UIText.s(
                    "Đã tạo vòng %@ trang; bỏ %@ media cuối vì vòng tối đa %@ trang.",
                    "\(PreServiceLoop.maxSlides)", "\(dropped)", "\(PreServiceLoop.maxSlides)"),
                canUndo: false)
        }
        dismiss()
    }
}
