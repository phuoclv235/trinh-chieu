import AppKit
import NodeSync
import SwiftUI

/// Màn ghép và màn chờ trên các màn của máy con (TM.6, mẫu `design/nodes.html` trạng thái `node-pairing`,
/// `node-pairing-search`, `node-paired-waiting`): mỗi màn một cửa sổ đen không viền mức `.screenSaver`, không nhận
/// chuột. Chữ nằm trong 5/6 trên của màn: 1/6 dưới thường khuất trên LED. Màn có vai không có thẻ (đầu ra vẽ ở đó).
@MainActor final class NodeScreenCards {
    private var windows: [String: (window: NSWindow, host: NSHostingView<NodeScreenCardView>)] = [:]

    /// Hiện đúng các thẻ trong `cards` (khoá là UUID màn), đóng thẻ của màn khác.
    func show(_ cards: [String: NodeScreenCard], screens: (String) -> NSScreen?) {
        for (uuid, entry) in windows where cards[uuid] == nil || screens(uuid) == nil {
            entry.window.orderOut(nil)
            entry.window.close()
            windows[uuid] = nil
        }
        for (uuid, card) in cards {
            guard let screen = screens(uuid) else { continue }
            let view = NodeScreenCardView(card: card, height: screen.frame.height)
            if let entry = windows[uuid] {
                if entry.window.frame != screen.frame {
                    entry.window.setFrame(screen.frame, display: true)
                }
                entry.host.rootView = view
                continue
            }
            let window = NSWindow(
                contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .screenSaver
            window.backgroundColor = .black
            window.isOpaque = true
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let host = NSHostingView(rootView: view)
            window.contentView = host
            window.setFrame(screen.frame, display: false)
            window.orderFrontRegardless()
            windows[uuid] = (window, host)
        }
    }

    func closeAll() {
        for entry in windows.values {
            entry.window.orderOut(nil)
            entry.window.close()
        }
        windows.removeAll()
    }
}

/// Một thẻ: cỡ chữ theo chiều cao màn (`vh` như mẫu), nên màn 720 hay 2160 đều cùng bố cục.
struct NodeScreenCardView: View {
    let card: NodeScreenCard
    let height: CGFloat

    private func vh(_ value: CGFloat) -> CGFloat { height * value / 100 }

    var body: some View {
        GeometryReader { proxy in
            VStack(spacing: vh(1.6)) {
                Text(verbatim: card.kind)
                    .font(.system(size: vh(2.5), weight: .medium))
                    .foregroundStyle(Color(white: 0.6))
                Text(verbatim: card.title)
                    .font(.system(size: vh(5.4), weight: .semibold))
                    .foregroundStyle(.white)
                Text(verbatim: card.screenLine)
                    .font(.system(size: vh(2.3)))
                    .foregroundStyle(Color(white: 0.56))
                if let code = card.code {
                    codeView(code)
                }
                if let howTo = card.howTo {
                    (Text(verbatim: howTo + " ")
                        + Text(verbatim: card.howToEmphasis ?? "").fontWeight(.semibold).foregroundColor(.white))
                        .font(.system(size: vh(3.3), weight: .medium))
                        .foregroundStyle(Color(white: 0.85))
                }
                if let waiting = card.waiting {
                    Text(verbatim: waiting)
                        .font(.system(size: vh(4.6), weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.top, vh(3))
                }
                if let detail = card.waitingDetail {
                    Text(verbatim: detail)
                        .font(.system(size: vh(2.8)))
                        .foregroundStyle(Color(white: 0.65))
                }
                statusView
                    .padding(.top, vh(2.2))
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, vh(6))
            .frame(width: proxy.size.width, height: proxy.size.height * 5 / 6)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .background(Color.black)
    }

    private func codeView(_ halves: [String]) -> some View {
        HStack(spacing: vh(5)) {
            ForEach(Array(halves.enumerated()), id: \.offset) { index, half in
                if index > 0 {
                    Capsule().fill(Color(white: 0.35)).frame(width: vh(4), height: vh(0.7))
                }
                Text(verbatim: half)
                    .font(.system(size: vh(19), weight: .semibold).monospacedDigit())
                    .tracking(vh(1.1))
                    .foregroundStyle(.white)
            }
        }
        .padding(.top, vh(3))
        .padding(.bottom, vh(2.4))
        .accessibilityLabel(Text(verbatim: "Mã ghép " + halves.joined().map { String($0) }.joined(separator: " ")))
    }

    private var statusView: some View {
        HStack(spacing: vh(1.4)) {
            Circle()
                .fill(card.dot == .ok ? Color(red: 0.435, green: 0.812, blue: 0.525) : Color.clear)
                .overlay(Circle().strokeBorder(Color(white: 0.56), lineWidth: card.dot == .ok ? 0 : vh(0.18)))
                .frame(width: vh(1.2), height: vh(1.2))
            Text(verbatim: card.status)
            if let countdown = card.countdown {
                Rectangle().fill(Color(white: 0.22)).frame(width: 1, height: vh(2.6))
                HStack(spacing: vh(1.2)) {
                    ZStack {
                        Circle().stroke(Color(white: 0.17), lineWidth: vh(0.3))
                        Circle()
                            .trim(from: 0, to: card.countdownFraction ?? 0)
                            .stroke(Color(white: 0.65), style: StrokeStyle(lineWidth: vh(0.3), lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    .frame(width: vh(3.4), height: vh(3.4))
                    Text(verbatim: countdown).monospacedDigit()
                }
                .foregroundStyle(Color(white: 0.56))
            }
        }
        .font(.system(size: vh(2.5)))
        .foregroundStyle(Color(white: 0.65))
    }
}

/// Ảnh thử trên các màn của máy con (TM.7, nút "Ảnh thử" ở Cài đặt › Máy con của máy chủ): mỗi màn một cửa sổ không
/// viền nằm trên đầu ra (mức trên `.screenSaver`), không nhận chuột: lưới, khung viền, vòng tròn giữa, tên máy, màn,
/// vai, độ phân giải. Tự tắt theo thời hạn máy chủ gửi; tắt là đầu ra hiện lại ngay (đầu ra vẫn vẽ bên dưới).
@MainActor final class NodeTestPatternWindows {
    private var windows: [String: (window: NSWindow, host: NSHostingView<NodeTestPatternView>)] = [:]

    func show(_ patterns: [String: NodeTestPatternText], screens: (String) -> NSScreen?) {
        for (uuid, entry) in windows where patterns[uuid] == nil || screens(uuid) == nil {
            entry.window.orderOut(nil)
            entry.window.close()
            windows[uuid] = nil
        }
        for (uuid, text) in patterns {
            guard let screen = screens(uuid) else { continue }
            let view = NodeTestPatternView(text: text)
            if let entry = windows[uuid] {
                if entry.window.frame != screen.frame {
                    entry.window.setFrame(screen.frame, display: true)
                }
                if entry.host.rootView.text != text {
                    entry.host.rootView = view
                }
                continue
            }
            let window = NSWindow(
                contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
            window.backgroundColor = .black
            window.isOpaque = true
            window.hasShadow = false
            window.ignoresMouseEvents = true
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
            let host = NSHostingView(rootView: view)
            window.contentView = host
            window.setFrame(screen.frame, display: false)
            window.orderFrontRegardless()
            windows[uuid] = (window, host)
        }
    }

    func closeAll() {
        for entry in windows.values {
            entry.window.orderOut(nil)
            entry.window.close()
        }
        windows.removeAll()
    }
}

/// Ảnh thử một màn: nền đen, lưới 16 × 9, khung viền trắng, đường chéo, vòng tròn giữa và chữ ở giữa.
struct NodeTestPatternView: View {
    let text: NodeTestPatternText

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let vh = size.height / 100
            ZStack {
                Canvas { context, canvas in
                    var grid = Path()
                    for column in 1..<16 {
                        let x = canvas.width * CGFloat(column) / 16
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: canvas.height))
                    }
                    for row in 1..<9 {
                        let y = canvas.height * CGFloat(row) / 9
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: canvas.width, y: y))
                    }
                    context.stroke(grid, with: .color(Color(white: 0.35)), lineWidth: 1)
                    var diagonals = Path()
                    diagonals.move(to: .zero)
                    diagonals.addLine(to: CGPoint(x: canvas.width, y: canvas.height))
                    diagonals.move(to: CGPoint(x: canvas.width, y: 0))
                    diagonals.addLine(to: CGPoint(x: 0, y: canvas.height))
                    context.stroke(diagonals, with: .color(Color(white: 0.25)), lineWidth: 1)
                    let radius = canvas.height * 0.4
                    let circle = Path(
                        ellipseIn: CGRect(
                            x: canvas.width / 2 - radius, y: canvas.height / 2 - radius, width: radius * 2,
                            height: radius * 2))
                    context.stroke(circle, with: .color(Color(white: 0.6)), lineWidth: 2)
                    context.stroke(
                        Path(CGRect(origin: .zero, size: canvas).insetBy(dx: 2, dy: 2)), with: .color(.white),
                        lineWidth: 4)
                }
                VStack(spacing: vh * 1.6) {
                    Text(verbatim: text.kind)
                        .font(.system(size: vh * 2.5, weight: .medium))
                        .foregroundStyle(Color(white: 0.7))
                    Text(verbatim: text.title)
                        .font(.system(size: vh * 6, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(verbatim: text.screenLine)
                        .font(.system(size: vh * 3.2))
                        .foregroundStyle(.white)
                    Text(verbatim: text.roleLine)
                        .font(.system(size: vh * 3.2, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text(verbatim: text.footer)
                        .font(.system(size: vh * 2.3))
                        .foregroundStyle(Color(white: 0.65))
                }
                .multilineTextAlignment(.center)
                .padding(.horizontal, vh * 4)
                .padding(.vertical, vh * 3)
                .background(Color.black.opacity(0.85))
            }
            .frame(width: size.width, height: size.height)
        }
        .background(Color.black)
        .accessibilityElement(children: .combine)
    }
}
