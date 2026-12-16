import CoreModel
import os

extension Logger {
    /// Nhật ký mang mã module (`docs/ban-do-ma.md` mục 3): subsystem `app.trinhchieu`, mục `<mã>.<tên>`. Không gọi
    /// thẳng `Logger(subsystem:category:)` trong mã của ứng dụng; `scripts/ban-do.py --check` chặn việc đó.
    init(_ module: LogModule, _ name: String) {
        self.init(subsystem: LogModule.subsystem, category: module.category(name))
    }
}
