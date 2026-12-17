import CoreModel
import Foundation
import os

/// `MediaLocator` của máy con (TM.6): tra tệp đã chép đủ trong `NodeMediaStore`. Vòng vẽ đọc từ luồng riêng, luồng
/// chính thay nguyên bảng khi bộ đệm đổi (`NodeMediaSyncStatus.files`); không đọc đĩa. Tệp chưa có thì `nil`: lớp đó
/// giữ hình cũ (cổng cảnh `NodeSceneGate` đã thay lớp), không làm hỏng cả cảnh.
final class NodeMediaLocator: MediaLocator {
    private let table = OSAllocatedUnfairLock<[MediaID: URL]>(initialState: [:])

    func url(for id: MediaID) -> URL? {
        table.withLock { $0[id] }
    }

    func update(files: [MediaID: URL]) {
        table.withLock { $0 = files }
    }
}
