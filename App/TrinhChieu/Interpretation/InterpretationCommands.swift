import CoreModel
import SwiftUI

/// Menu "Phiên dịch": Bật, Tắt, chiều dịch, phụ đề trên từng đầu ra, đặt khoá dịch vụ.
struct InterpretationCommands: Commands {
    let environment: AppEnvironment
    let controller: InterpretationController

    var body: some Commands {
        CommandMenu("Phiên dịch") {
            Button(controller.isRunning ? "Tắt phiên dịch" : "Bật phiên dịch") {
                controller.toggle(environment)
            }
            .keyboardShortcut("i", modifiers: [.command, .option, .control])
            Text(controller.status)
            Divider()
            let direction = Binding(get: { controller.direction }, set: { controller.direction = $0 })
            Picker("Chiều dịch", selection: direction) {
                ForEach(InterpretationDirection.allCases) { direction in
                    Text(direction.title).tag(direction)
                }
            }
            .pickerStyle(.inline)
            Divider()
            ForEach(OutputTarget.allCases, id: \.self) { target in
                Toggle(
                    Self.name(target),
                    isOn: Binding(
                        get: { environment.show?.state.captions.visible.contains(target) ?? false },
                        set: {
                            environment.send(.setCaptionsVisible(target, $0))
                            controller.refreshOverlay(environment)
                        }))
            }
            Toggle(
                "Nghỉ dịch khi chiếu bài hát",
                isOn: Binding(get: { controller.restsDuringSongs }, set: { controller.restsDuringSongs = $0 }))
            Toggle(
                "Hiệu ứng phụ đề trên LED",
                isOn: Binding(get: { controller.usesOverlay }, set: { controller.usesOverlay = $0 }))
            Toggle(
                "Phụ đề dạng đoạn văn",
                isOn: Binding(get: { controller.paragraphCaptions }, set: { controller.paragraphCaptions = $0 }))
            Divider()
            Button("Người nói mới (trao mic)") {
                controller.newSpeaker()
            }
            .keyboardShortcut("n", modifiers: [.command, .option, .control])
            .disabled(!controller.isRunning)
            Button(controller.eventContext.isEmpty ? "Bối cảnh buổi nhóm…" : "Bối cảnh buổi nhóm (đã có)…") {
                controller.askEventContext(environment)
            }
            Divider()
            Button("Đặt khoá Gemini…") {
                controller.askKey(name: "gemini", title: "Khoá Gemini (nhận dạng giọng nói)")
            }
            Button("Đặt khoá Anthropic…") {
                controller.askKey(name: "anthropic", title: "Khoá Anthropic (dịch bằng Claude)")
            }
        }
    }

    static func name(_ target: OutputTarget) -> String {
        switch target {
        case .program: "Phụ đề trên đầu ra chính (LED)"
        case .broadcast: "Phụ đề trên cửa sổ phát (Zoom)"
        case .stage: "Phụ đề trên màn hình nhắc"
        }
    }
}
