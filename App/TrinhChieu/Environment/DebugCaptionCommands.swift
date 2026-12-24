#if DEBUG
    import CoreModel
    import SwiftUI

    /// Menu "Gỡ lỗi" (chỉ bản Debug, TP.1 PR 2): đẩy phụ đề mẫu vào lõi để thử lớp phụ đề trên đầu ra trước khi có
    /// dịch vụ phiên dịch (TP.2). Chữ menu không dịch vì bản phát hành không có menu này.
    struct DebugCaptionCommands: Commands {
        let environment: AppEnvironment

        var body: some Commands {
            CommandMenu(Text("Gỡ lỗi")) {
                Button {
                    DebugCaptionFeeder.shared.pushNext(environment)
                } label: {
                    Text("Phụ đề thử (thêm một dòng)")
                }
                .keyboardShortcut("j", modifiers: [.command, .option, .control])
                Button {
                    environment.send(.clearCaptions)
                } label: {
                    Text("Xoá chữ phụ đề")
                }
                Button {
                    environment.send(.setCaptionsRunning(false))
                    DebugCaptionFeeder.shared.reset()
                } label: {
                    Text("Tắt phiên dịch")
                }
                Divider()
                ForEach(OutputTarget.allCases, id: \.self) { target in
                    Button {
                        let shown = environment.show?.state.captions.visible.contains(target) ?? false
                        environment.send(.setCaptionsVisible(target, !shown))
                    } label: {
                        Text(verbatim: UIText.s("Bật hoặc tắt phụ đề: %@", "\(target.rawValue)"))
                    }
                }
                Divider()
                ForEach(CaptionStyle.allCases, id: \.self) { style in
                    Button {
                        for target in OutputTarget.allCases {
                            environment.send(.setCaptionStyle(target, style))
                        }
                    } label: {
                        Text(verbatim: UIText.s("Kiểu phụ đề: %@", "\(style.rawValue)"))
                    }
                }
            }
        }
    }

    /// Năm câu mẫu Việt và Anh; mỗi lần bấm thêm một câu, giữ hai câu mới nhất như bộ ghép dòng (TP.1 PR 1).
    @MainActor final class DebugCaptionFeeder {
        static let shared = DebugCaptionFeeder()

        private static let vietnamese = [
            String(localized: "Hôm nay chúng ta cùng mở Giăng đoạn 3 câu 16."),
            String(localized: "Vì Đức Chúa Trời yêu thương thế gian, đến nỗi đã ban Con một của Ngài,"),
            String(localized: "hầu cho hễ ai tin Con ấy không bị hư mất mà được sự sống đời đời."),
            String(localized: "Ân điển ấy được ban cho mỗi người chúng ta, không phân biệt ai."),
            String(localized: "Xin Hội Thánh cùng đứng dậy hát thánh ca số 12."),
        ]
        private static let english = [
            "Today let us open John chapter 3 verse 16.",
            "For God so loved the world, that he gave his only begotten Son,",
            "that whosoever believeth in him should not perish, but have everlasting life.",
            "That grace is given to each one of us, without distinction.",
            "Let the church stand together and sing hymn number 12.",
        ]

        private var index = 0

        func pushNext(_ environment: AppEnvironment) {
            if environment.show?.state.captions.isRunning != true {
                environment.send(.setCaptionsRunning(true))
            }
            index += 1
            let count = Self.vietnamese.count
            let end = (index - 1) % count + 1
            let start = max(0, end - 2)
            let vietnamese = Array(Self.vietnamese[start..<end])
            let english = Array(Self.english[start..<end])
            environment.send(.updateCaptions(CaptionFrameSnapshot(lines: ["vi": vietnamese, "en": english])))
        }

        func reset() {
            index = 0
        }
    }
#endif
