import AppKit
import CoreModel
import Foundation
import SwiftUI

/// Chữ và phép tính của khối màn nhắc trong trình soạn Cảnh (TB.7, phương án A ở mẫu `design/live-leftovers.html` mục
/// 3, Phuoc chọn 2026-12-23): tên khối, chữ mẫu lấy từ trang đang chiếu, dời và đổi cỡ theo tỉ lệ khung vẽ.
enum StageBlockText {
    /// Thứ tự trong danh sách "Khối màn nhắc" (như mẫu): trang kế, ghi chú lên đầu vì người hướng dẫn cần nhất.
    static let order: [StageDisplayOptions.Block] = [.next, .notes, .clock, .countdown, .title, .clip]

    /// Màu viền riêng của khối màn nhắc (xanh nhạt `--stage` của mẫu), khác màu vùng mà hội chúng thấy.
    static let tint = Palette.freeze

    static let messageNote = String(
        localized: "Lời nhắn gửi màn nhắc và hình Zoom (⌃⌘Z) luôn hiện ở chỗ mặc định, dù Cảnh có khối gì.")
    static let clipMissing = String(
        localized: "Cảnh này chưa có ô Clip còn lại: khi phát clip, màn nhắc không báo thời gian.")
    static let countdownMissing = String(
        localized: "Cảnh này chưa có ô Đếm ngược: đếm ngược ở menu Đồng hồ không hiện trên màn nhắc.")
    static let onlyStage = String(
        localized: "Khối chỉ hiện trên màn nhắc. Cùng Cảnh đưa lên LED thì hội chúng không thấy.")

    static func name(_ block: StageDisplayOptions.Block) -> String {
        switch block {
        case .title: return String(localized: "Tiêu đề")
        case .clock: return String(localized: "Giờ")
        case .countdown: return String(localized: "Đếm ngược")
        case .clip: return String(localized: "Clip còn lại")
        case .current: return String(localized: "Chữ trang")
        case .next: return String(localized: "Trang kế")
        case .notes: return String(localized: "Ghi chú")
        }
    }

    /// Chữ mẫu của từng khối: chữ thật của trang đang chiếu khi có, không thì câu mẫu.
    static func samples(
        sequence: SlideSequence?, index: Int?, now: Date, timeZone: TimeZone = .current
    ) -> [StageDisplayOptions.Block: String] {
        var samples: [StageDisplayOptions.Block: String] = [
            .title: String(localized: "Tên bài · Đoạn 1"),
            .next: String(localized: "Chữ của trang kế tiếp"),
            .notes: String(localized: "Ghi chú của trang cho người hướng dẫn"),
            .countdown: "12:30",
            .clip: String(localized: "Clip còn lại 0:42"),
            .clock: clock(now, timeZone: timeZone),
        ]
        if let sequence, let index, sequence.slides.indices.contains(index) {
            let entry = sequence.slides[index]
            var title = sequence.title
            if let label = entry.groupLabel { title += " · " + label.displayName }
            samples[.title] = title
            let next = index + 1
            if sequence.slides.indices.contains(next) {
                let text = sequence.slides[next].slide.plainText
                samples[.next] = text.isEmpty ? String(localized: "Trang kế không có chữ") : text
            } else {
                samples[.next] = String(localized: "Hết bài")
            }
            let notes = entry.slide.notes.trimmingCharacters(in: .whitespacesAndNewlines)
            samples[.notes] = notes.isEmpty ? String(localized: "Trang này chưa có ghi chú") : notes
        }
        return samples
    }

    static func clock(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// Khung sau khi kéo thân khối `translation` điểm ảnh của khung vẽ `canvas`.
    static func moved(_ frame: UnitRect, dx: Double, dy: Double, canvas: PixelSize) -> UnitRect {
        var moved = frame
        moved.x += dx / max(canvas.width, 1)
        moved.y += dy / max(canvas.height, 1)
        return moved.clamped
    }

    /// Khung sau khi kéo góc dưới phải (đổi cỡ, góc trên trái đứng yên).
    static func resized(_ frame: UnitRect, dx: Double, dy: Double, canvas: PixelSize) -> UnitRect {
        var resized = frame
        resized.width = min(max(frame.width + dx / max(canvas.width, 1), 0.05), 1 - frame.x)
        resized.height = min(max(frame.height + dy / max(canvas.height, 1), 0.05), 1 - frame.y)
        return resized.clamped
    }

    /// Khung từ ô số X, Y, Rộng, Cao (điểm ảnh của khung vẽ).
    static func unit(_ rect: PixelRect, canvas: PixelSize) -> UnitRect {
        UnitRect(
            x: rect.x / max(canvas.width, 1), y: rect.y / max(canvas.height, 1),
            width: rect.width / max(canvas.width, 1), height: rect.height / max(canvas.height, 1)
        ).clamped
    }

    /// Cảnh báo dưới danh sách khối: khối giờ giấc cần cho người hướng dẫn mà Cảnh chưa có.
    static func warnings(_ look: OutputLook) -> [String] {
        let missing = Set(LookEditing.missingStageBlocks(in: look))
        var lines: [String] = []
        if missing.contains(.countdown) { lines.append(countdownMissing) }
        if missing.contains(.clip) { lines.append(clipMissing) }
        return lines
    }
}

/// Khối màn nhắc vẽ trên khung vẽ của trình soạn Cảnh (thẻ Màn hình nhắc): viền xanh nhạt, nhãn tên, chữ mẫu; kéo thân
/// để dời, kéo góc dưới phải để đổi cỡ. Mỗi lần thả tay là một bước hoàn tác (`commit`).
struct StageBlockCanvasLayer: View {
    let look: OutputLook
    let scale: Double
    let samples: [StageDisplayOptions.Block: String]
    @Binding var selection: UUID?
    let preview: (OutputLook) -> Void
    let commit: (OutputLook) -> Void

    @State private var dragStart: (look: OutputLook, frame: UnitRect)?

    var body: some View {
        ForEach(look.stageBlocks.filter(\.visible)) { block in
            blockView(block)
        }
        if let id = selection, let block = look.stageBlocks.first(where: { $0.id == id }), block.visible,
            !look.builtIn
        {
            cornerHandle(block)
        }
    }

    private func blockView(_ block: StageBlockRegion) -> some View {
        let frame = block.placement(canvas: look.canvasSize)
        let selected = block.id == selection
        let fontSize = max(7, 30 * scale * block.effectiveScale * look.canvasSize.height / 1080)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(StageBlockText.tint.opacity(0.06))
            Rectangle().strokeBorder(
                StageBlockText.tint.opacity(selected ? 1 : 0.55), lineWidth: selected ? 1.5 : 1)
            Text(verbatim: samples[block.block] ?? "")
                .font(.system(size: fontSize, weight: block.block == .countdown ? .semibold : .regular))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(nil)
                .minimumScaleFactor(0.4)
                .padding(.horizontal, 6)
                .padding(.top, 20)
                .padding(.bottom, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .clipped()
            Text(verbatim: StageBlockText.name(block.block))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color(red: 0.02, green: 0.07, blue: 0.12))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(StageBlockText.tint)
        }
        .frame(width: max(1, frame.width * scale), height: max(1, frame.height * scale))
        .contentShape(Rectangle())
        .offset(x: frame.x * scale, y: frame.y * scale)
        .onTapGesture { selection = block.id }
        .gesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    guard !look.builtIn else { return }
                    if dragStart == nil {
                        selection = block.id
                        dragStart = (look, block.frame)
                    }
                    guard let start = dragStart else { return }
                    var updated = start.look
                    LookEditing.setStageBlockFrame(
                        StageBlockText.moved(
                            start.frame, dx: value.translation.width / scale, dy: value.translation.height / scale,
                            canvas: start.look.canvasSize),
                        of: block.id, in: &updated)
                    preview(updated)
                }
                .onEnded { _ in finish() })
    }

    private func cornerHandle(_ block: StageBlockRegion) -> some View {
        let frame = block.placement(canvas: look.canvasSize)
        let side: CGFloat = 10
        return Rectangle()
            .fill(StageBlockText.tint)
            .frame(width: side, height: side)
            .offset(x: (frame.x + frame.width) * scale - side / 2, y: (frame.y + frame.height) * scale - side / 2)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .onChanged { value in
                        if dragStart == nil { dragStart = (look, block.frame) }
                        guard let start = dragStart else { return }
                        var updated = start.look
                        LookEditing.setStageBlockFrame(
                            StageBlockText.resized(
                                start.frame, dx: value.translation.width / scale,
                                dy: value.translation.height / scale, canvas: start.look.canvasSize),
                            of: block.id, in: &updated)
                        preview(updated)
                    }
                    .onEnded { _ in finish() }
            )
            .help(Text("Kéo để đổi cỡ khối"))
    }

    private func finish() {
        guard dragStart != nil else { return }
        dragStart = nil
        commit(look)
    }
}

/// Cột phải của thẻ Màn hình nhắc: nhóm "Khối màn nhắc" (khối đã có: ẩn hiện, chọn; chưa có: mờ, bấm để thêm), cảnh
/// báo khối thiếu, thuộc tính khối đang chọn (X, Y, Rộng, Cao, Cỡ chữ, Luôn hiện, Xoá).
struct StageBlockInspector: View {
    let look: OutputLook
    @Binding var selection: UUID?
    let commit: (OutputLook) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Khối màn nhắc").font(Typography.caption).foregroundStyle(Palette.text3)
                Spacer()
                if !look.builtIn, !LookEditing.missingStageBlocks(in: look).isEmpty || look.stageBlocks.isEmpty {
                    Button {
                        var updated = look
                        LookEditing.addDefaultStageBlocks(to: &updated)
                        commit(updated)
                    } label: {
                        Text("Thêm bộ khối mặc định")
                    }
                    .buttonStyle(ControlButtonStyle(kind: .quiet, small: true))
                }
            }
            ForEach(StageBlockText.order, id: \.self) { kind in
                if let block = look.stageBlocks.first(where: { $0.block == kind }) {
                    row(block)
                } else {
                    missingRow(kind)
                }
            }
            ForEach(StageBlockText.warnings(look), id: \.self) { line in
                Text(verbatim: line).font(Typography.caption).foregroundStyle(Palette.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: StageBlockText.onlyStage).font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            if let id = selection, let block = look.stageBlocks.first(where: { $0.id == id }) {
                Divider()
                detail(block)
            }
        }
    }

    private func row(_ block: StageBlockRegion) -> some View {
        HStack(spacing: 8) {
            Toggle(isOn: visibleBinding(block)) { Text("Hiện") }
                .labelsHidden()
                .toggleStyle(.checkbox)
                .disabled(look.builtIn)
            Button {
                selection = block.id
            } label: {
                HStack(spacing: 6) {
                    Rectangle().strokeBorder(StageBlockText.tint, lineWidth: 1).frame(width: 10, height: 8)
                    Text(verbatim: StageBlockText.name(block.block))
                        .font(Typography.body)
                        .foregroundStyle(block.visible ? Palette.text : Palette.text3)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 6)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: Metrics.radius)
                        .fill(block.id == selection ? Palette.freezeSoft : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.hoverPlain)
        }
        .contextMenu {
            if !look.builtIn {
                Button {
                    remove(block)
                } label: {
                    Text("Xoá khối")
                }
            }
        }
    }

    private func missingRow(_ kind: StageDisplayOptions.Block) -> some View {
        Button {
            var updated = look
            if let added = LookEditing.addStageBlock(kind, to: &updated) {
                commit(updated)
                selection = added.id
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus").font(.system(size: 10)).frame(width: 18)
                Text(verbatim: StageBlockText.name(kind)).font(Typography.body)
                Spacer(minLength: 0)
                Text("chưa thêm").font(Typography.caption)
            }
            .foregroundStyle(Palette.text3)
            .padding(.horizontal, 6)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverPlain)
        .disabled(look.builtIn)
        .help(Text(verbatim: UIText.s("Thêm khối %@", "\(StageBlockText.name(kind))")))
    }

    private func detail(_ block: StageBlockRegion) -> some View {
        let canvas = look.canvasSize
        let frame = block.placement(canvas: canvas)
        let editable = !look.builtIn
        let fields: [(String, Double, (inout PixelRect, Double) -> Void)] = [
            ("X", frame.x, { $0.x = $1 }), ("Y", frame.y, { $0.y = $1 }),
            (String(localized: "Rộng"), frame.width, { $0.width = $1 }), ("Cao", frame.height, { $0.height = $1 }),
        ]
        return VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: StageBlockText.name(block.block)).font(Typography.columnTitle).foregroundStyle(Palette.text)
            HStack(spacing: 6) {
                ForEach(fields, id: \.0) { field in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: field.0).font(Typography.caption).foregroundStyle(Palette.text2)
                        LookPixelField(value: field.1, enabled: editable, width: 58) { value in
                            var rect = frame
                            field.2(&rect, value)
                            var updated = look
                            LookEditing.setStageBlockFrame(
                                StageBlockText.unit(rect, canvas: canvas), of: block.id, in: &updated)
                            commit(updated)
                        }
                    }
                }
            }
            HStack(spacing: 8) {
                Text("Cỡ chữ").font(Typography.caption).foregroundStyle(Palette.text2)
                Spacer()
                Stepper(value: scaleBinding(block), in: StageBlockRegion.scaleRange, step: 0.1) {
                    Text(verbatim: "\(Int((block.effectiveScale * 100).rounded()))%")
                        .font(Typography.number).foregroundStyle(Palette.text)
                }
                .disabled(!editable)
            }
            Toggle(isOn: visibleBinding(block)) {
                Text("Luôn hiện").font(Typography.control)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .disabled(!editable)
            Text(verbatim: StageBlockText.messageNote).font(Typography.caption).foregroundStyle(Palette.text3)
                .fixedSize(horizontal: false, vertical: true)
            if editable {
                Button(role: .destructive) {
                    remove(block)
                } label: {
                    Text("Xoá khối")
                }
                .buttonStyle(ControlButtonStyle(small: true))
            }
        }
    }

    private func visibleBinding(_ block: StageBlockRegion) -> Binding<Bool> {
        Binding(
            get: { block.visible },
            set: { visible in
                var updated = look
                LookEditing.setStageBlockVisible(visible, of: block.id, in: &updated)
                commit(updated)
            })
    }

    private func scaleBinding(_ block: StageBlockRegion) -> Binding<Double> {
        Binding(
            get: { block.effectiveScale },
            set: { value in
                var updated = look
                let rounded = (value * 10).rounded() / 10
                LookEditing.setStageBlockScale(abs(rounded - 1) < 0.001 ? nil : rounded, of: block.id, in: &updated)
                commit(updated)
            })
    }

    private func remove(_ block: StageBlockRegion) {
        var updated = look
        guard LookEditing.removeStageBlock(block.id, from: &updated) else { return }
        if selection == block.id { selection = nil }
        commit(updated)
    }
}
