import CoreModel
import RenderEngine
import SwiftUI

/// Menu "Đầu ra" (mẫu `design/test-patterns.html`): Live của đầu ra chính và Ảnh thử theo từng đầu ra (N6 PR 2).
struct OutputCommands: Commands {
    let environment: AppEnvironment

    /// Đầu ra có mục Ảnh thử. Cửa sổ phát không có: hình gửi Zoom không bao giờ đổi vì ảnh thử.
    static let testPatternRoles: [OutputRole] = [.program, .stage]

    var body: some Commands {
        CommandMenu(Text(verbatim: "Đầu ra")) {
            Toggle(
                isOn: Binding(
                    get: { environment.isMainOutputLive },
                    set: { environment.setMainOutputLive($0) })
            ) {
                Text(verbatim: "Đầu ra chính: Live")
            }
            let song = environment.liveBilingualSongID
            Toggle(
                isOn: Binding(
                    get: { song.map { environment.songShowsTranslation($0) } ?? false },
                    set: { on in if let song { environment.setSongShowsTranslation(song, on) } })
            ) {
                Text(verbatim: "Song ngữ cho bài đang chiếu")
            }
            .keyboardShortcut("b", modifiers: [.command, .control])
            .disabled(song == nil)
            // TB.8: kéo, đổi cỡ khối Zoom và khối phụ đề trên khung xem trước LED.
            Toggle(
                isOn: Binding(
                    get: { environment.livePlacementEditor.isEditing },
                    set: { _ in environment.toggleLivePlacementEditing() })
            ) {
                Text(verbatim: "Chỉnh vị trí khối Zoom, phụ đề")
            }
            .keyboardShortcut("k", modifiers: [.command, .control])
            Divider()
            Menu {
                ForEach(Self.testPatternRoles, id: \.self) { role in
                    Menu {
                        ForEach(TestPattern.allCases, id: \.self) { pattern in
                            Toggle(
                                isOn: Binding(
                                    get: { environment.outputs.testPatterns[role] == pattern },
                                    set: { on in environment.requestTestPattern(on ? pattern : nil, for: role) })
                            ) {
                                Text(verbatim: pattern.title)
                            }
                        }
                        Divider()
                        Toggle(
                            isOn: Binding(
                                get: { environment.outputs.testPatterns[role] == nil },
                                set: { _ in environment.requestTestPattern(nil, for: role) })
                        ) {
                            Text(verbatim: "Tắt")
                        }
                    } label: {
                        Text(verbatim: Self.menuTitle(role))
                    }
                }
                Divider()
                Button {
                    environment.clearTestPatterns()
                } label: {
                    Text(verbatim: "Tắt mọi ảnh thử")
                }
                .disabled(environment.outputs.testPatterns.isEmpty)
            } label: {
                Text(verbatim: "Ảnh thử")
            }
        }
    }

    static func menuTitle(_ role: OutputRole) -> String {
        role == .program ? "Đầu ra chính · LED" : role.localizedName
    }
}
