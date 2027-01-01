import Lighting
import LightingIO
import SwiftUI

/// Bảng Thử kênh ở Cài đặt › Đèn (TL.5 PR 3; mẫu `design/lighting.html?view=settings&state=test`): mỗi thành phần của
/// đèn đang thử một thanh kéo 0 đến 255, "Đèn trước", "Đèn kế", "Đóng bảng thử". Mức đi ra đèn qua Xem thử trên đèn
/// (``LightingModule/setChannelTest(_:_:)``); đóng bảng thì đèn về cảnh đang chạy.
struct ChannelTestPanel: View {
    let module: LightingModule
    let session: LightingSession
    let test: ChannelTest

    var body: some View {
        let name = session.controller.rig.fixture(test.fixtureID)?.name ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: ChannelTestText.note).font(Typography.caption).foregroundStyle(Palette.text3)
            if let warning = ChannelTestText.linkWarning(session.link) {
                Text(verbatim: warning).font(Typography.caption).foregroundStyle(Palette.late)
            }
            ForEach(test.parts, id: \.self) { part in
                HStack(spacing: 10) {
                    Text(verbatim: ChannelTestText.label(name: name, part: part))
                        .font(Typography.control).foregroundStyle(Palette.text2).lineLimit(1)
                        .frame(width: 170, alignment: .leading)
                    Slider(value: levelBinding(part), in: 0...255)
                        .tint(Palette.accent)
                        .accessibilityLabel(Text(verbatim: ChannelTestText.label(name: name, part: part)))
                    Text(verbatim: "\(test.level(part))").font(Typography.number).foregroundStyle(Palette.text)
                        .frame(width: 32, alignment: .trailing)
                }
            }
            HStack(spacing: 6) {
                Button("Đèn trước") { module.stepChannelTest(forward: false) }
                Button("Đèn kế") { module.stepChannelTest(forward: true) }
                Spacer()
                Button("Đóng bảng thử") { module.closeChannelTest() }
            }
            .buttonStyle(ControlButtonStyle(small: true))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Palette.bgRaised)
    }

    private func levelBinding(_ part: ChannelTest.Part) -> Binding<Double> {
        Binding(
            get: { Double(test.level(part)) },
            set: { module.setChannelTest(part, Int($0.rounded())) })
    }
}

/// Chữ của bảng Thử kênh, hàm thuần để test.
enum ChannelTestText {
    static let note = String(localized: "Thử kênh: kéo để kiểm từng đèn. Đóng bảng là đèn về cảnh đang chạy.")

    /// "RGB 1 · đỏ".
    static func label(name: String, part: ChannelTest.Part) -> String { "\(name) · \(part.label)" }

    /// Chưa gửi được ra dây: bảng vẫn kéo được, đèn chưa sáng.
    static func linkWarning(_ link: LightingLinkStatus) -> String? {
        switch link {
        case .sending, .ready: return nil
        case .dropped: return String(localized: "Đang rớt dây: kéo vẫn được, cắm lại là đèn theo.")
        case .busy: return String(localized: "Phần mềm khác đang giữ dây: đèn chưa nhận mức thử.")
        case .noCable, .unconfirmed, .choose:
            return String(localized: "Chưa có dây USB-DMX: kéo vẫn được, đèn chưa sáng.")
        }
    }
}
