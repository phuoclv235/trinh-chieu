import CoreMediaIO
import Foundation

// Tiện ích camera ảo (TZ.2): chạy như dịch vụ CoreMediaIO, hệ thống nạp khi có phần mềm hỏi danh sách camera.
let providerSource = CameraProviderSource(clientQueue: nil)
CMIOExtensionProvider.startService(provider: providerSource.provider)
CFRunLoopRun()
