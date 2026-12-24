import CoreModel
import SwiftUI

/// Mục cập nhật trong menu ứng dụng, ngay dưới "Giới thiệu" (TU.1).
struct UpdateCommands: Commands {
    let updater: AppUpdater

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Kiểm tra cập nhật…") { updater.checkForUpdates() }
            if case .disabled(let reason) = updater.availability {
                Text(reason)
            }
            if let previous = updater.previous {
                Button(UIText.s("Quay về bản %@ (%@)…", "\(previous.version)", "\(previous.build)")) {
                    updater.restorePrevious()
                }
            }
            Button("Mọi bản phát hành…") { updater.openReleasesPage() }
        }
    }
}
