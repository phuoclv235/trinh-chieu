import AppKit

// Màn chắn (TR.3): ứng dụng phụ không hiện ở Dock, giữ khung cuối trên màn đầu ra khi Hệ thống sập và mở lại nó.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = CurtainAppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
