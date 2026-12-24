import AppKit
import CoreModel
import SwiftUI

/// Mục "Giới thiệu TrinhChieu" trong menu ứng dụng: bảng Giới thiệu chuẩn của macOS, thêm logo và dòng
/// "Sản phẩm của Mục vụ truyền thông Cơ Đốc Oneway" ở phần ghi công.
struct AboutCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(UIText.s("Giới thiệu %@", "\(AboutPanel.appName)")) { AboutPanel.show() }
        }
    }
}

@MainActor
enum AboutPanel {
    /// Tên ảnh logo trong `Assets.xcassets`. Thiếu ảnh thì bảng chỉ hiện chữ, không lỗi.
    static let logoAssetName = "OnewayLogo"
    static let publisher = String(localized: "Mục vụ truyền thông Cơ Đốc Oneway")

    static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "TrinhChieu"
    }

    static func show() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits()])
    }

    /// Phần ghi công: dòng giới thiệu rồi logo ở dưới cùng (rộng tối đa 96 pt, trắng 85%), căn giữa, màu chữ theo giao diện tối.
    static func credits() -> NSAttributedString {
        let centered = NSMutableParagraphStyle()
        centered.alignment = .center
        centered.paragraphSpacing = 6
        let result = NSMutableAttributedString()

        result.append(
            NSAttributedString(
                string: String(localized: "Sản phẩm của\n"),
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                    .foregroundColor: NSColor.secondaryLabelColor,
                ]))
        result.append(
            NSAttributedString(
                string: publisher,
                attributes: [
                    .font: NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .semibold),
                    .foregroundColor: NSColor.labelColor,
                ]))
        if let logo = NSImage(named: logoAssetName), logo.size.width > 0 {
            let width = min(96, logo.size.width)
            let height = logo.size.height * width / logo.size.width
            let attachment = NSTextAttachment()
            attachment.image = logo
            attachment.bounds = CGRect(x: 0, y: 0, width: width, height: height)
            result.append(NSAttributedString(string: "\n"))
            result.append(NSAttributedString(attachment: attachment))
        }
        result.addAttribute(.paragraphStyle, value: centered, range: NSRange(location: 0, length: result.length))
        return result
    }
}
