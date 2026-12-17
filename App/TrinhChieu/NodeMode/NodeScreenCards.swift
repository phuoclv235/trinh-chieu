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
