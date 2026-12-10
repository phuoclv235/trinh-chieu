import Foundation
import SwiftUI

/// Trình đơn Trợ giúp: "Mở thư mục chẩn đoán", "Xuất gói chẩn đoán…" (TR.4). Dữ liệu chỉ nằm trên máy của bạn.
///
/// Bản dựng thử (Debug) chạy với biến môi trường `TRINHCHIEU_DIAGNOSTICS_TEST=1` có thêm hai lệnh chặn luồng chính,
/// để nghiệm thu bộ canh luồng chính.
struct DiagnosticsCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandGroup(after: .help) {
            Divider()
            Button {
                environment.diagnostics.openFolder()
            } label: {
                Text(verbatim: "Mở thư mục chẩn đoán")
            }
            .help(Text(verbatim: "Nhật ký sự cố của Hệ thống. Dữ liệu này chỉ nằm trên máy của bạn."))
            Button {
                environment.diagnostics.exportBundle()
            } label: {
                Text(verbatim: "Xuất gói chẩn đoán…")
            }
            .help(Text(verbatim: "Gom nhật ký sự cố thành một tệp ZIP. Dữ liệu này chỉ nằm trên máy của bạn."))
            #if DEBUG
                if ProcessInfo.processInfo.environment["TRINHCHIEU_DIAGNOSTICS_TEST"] == "1" {
                    Divider()
                    Button {
                        Thread.sleep(forTimeInterval: 3)
                    } label: {
                        Text(verbatim: "Thử: chặn luồng chính 3 giây")
                    }
                    Button {
                        for index in 0..<5 {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 * Double(index)) {
                                Thread.sleep(forTimeInterval: 0.3)
                            }
                        }
                    } label: {
                        Text(verbatim: "Thử: chặn luồng chính 300 ms, năm lần")
                    }
                }
            #endif
        }
    }
}
