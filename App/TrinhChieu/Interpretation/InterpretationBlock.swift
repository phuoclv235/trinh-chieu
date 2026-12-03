import CoreModel
import SwiftUI

/// Khối "Phiên dịch" ở cột phải màn Trực tiếp: bản gọn của mẫu `design/translation.js` (TP.1m, TP.4m) cho sự kiện
/// 2026-12-03 (Phuoc: "Nên có các nút bấm để thao tác trực quan"). Bật tắt, chiều dịch, người nói mới, bối cảnh buổi
/// nhóm, phụ đề trên từng đầu ra; mỗi nút làm đúng việc của mục cùng tên trong menu Phiên dịch.
struct InterpretationBlock: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(InterpretationController.self) private var controller

    /// Đang nghỉ dịch thì chữ vàng cho dễ thấy.
    private var statusColor: Color {
        controller.status == InterpretationController.restingStatus ? Palette.late : Palette.text3
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Lamp(style: controller.isRunning ? .breathing(Palette.ok) : .off)
                Text(verbatim: "Phiên dịch").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.text2)
                Text(verbatim: controller.status).font(Typography.caption).foregroundStyle(statusColor)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Button {
                    controller.toggle(environment)
                } label: {
                    Text(verbatim: controller.isRunning ? "Tắt" : "Bật")
                }
                .buttonStyle(ControlButtonStyle(kind: controller.isRunning ? .standard : .primary, small: true))
                .help(Text(verbatim: "Bật hoặc tắt phiên dịch (⌃⌥⌘I)"))
            }
            Picker(selection: direction) {
                ForEach(InterpretationDirection.allCases) { direction in
                    Text(verbatim: direction.title).tag(direction)
                }
            } label: {
                Text(verbatim: "Chiều dịch")
            }
            // Menu chứ không phải nút chia đoạn: ba chiều dịch dài hơn cột phải hẹp, nút chia đoạn không co lại được
            // và đẩy cả cột tràn ra ngoài cửa sổ (Phuoc 2026-12-03).
            .pickerStyle(.menu)
            .labelsHidden()
            .help(Text(verbatim: "Đổi chiều khi đang dịch thì Hệ thống nối lại ngay"))
            HStack(spacing: 8) {
                Button {
                    controller.newSpeaker()
                } label: {
                    Text(verbatim: "Người nói mới")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .disabled(!controller.isRunning)
                .help(Text(verbatim: "Trao mic: bộ dịch quên ngữ cảnh và phong cách của người trước (⌃⌥⌘N)"))
                Button {
                    controller.askEventContext(environment)
                } label: {
                    Text(verbatim: controller.eventContext.isEmpty ? "Bối cảnh…" : "Bối cảnh (đã có)…")
                }
                .buttonStyle(ControlButtonStyle(small: true))
                .help(Text(verbatim: "Chủ đề, tên riêng, thuật ngữ của buổi nhóm để dịch sát hơn"))
            }
            HStack(spacing: 8) {
                captionToggle(.program, title: "LED")
                captionToggle(.broadcast, title: "Zoom")
                captionToggle(.stage, title: "Màn nhắc")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // Bối cảnh dịch đi theo chương trình đang mở: đổi chương trình là đổi bối cảnh, cả khi đang dịch.
        .task(id: environment.activePlan?.id) { controller.syncEventContext(environment) }
    }

    private var direction: Binding<InterpretationDirection> {
        Binding(get: { controller.direction }, set: { controller.direction = $0 })
    }

    /// Nút bật tắt phụ đề trên một đầu ra; đèn sáng khi phụ đề đang hiện ở đó.
    private func captionToggle(_ target: OutputTarget, title: String) -> some View {
        let isOn = environment.show?.state.captions.visible.contains(target) ?? false
        return Button {
            environment.send(.setCaptionsVisible(target, !isOn))
            controller.refreshOverlay(environment)
        } label: {
            HStack(spacing: 6) {
                Lamp(style: isOn ? .steady(Palette.ok) : .idle)
                Text(verbatim: title)
            }
        }
        .buttonStyle(ControlButtonStyle(small: true))
        .help(Text(verbatim: InterpretationCommands.name(target)))
        .accessibilityValue(Text(verbatim: isOn ? "Đang hiện" : "Đang ẩn"))
    }
}
