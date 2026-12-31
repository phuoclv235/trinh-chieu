import CoreModel
import Foundation
import SwiftUI

/// Trình đơn Trợ giúp: "Bảng Tình trạng" `⌥⌘I`, "Đánh dấu lúc này" `⌥⌘J` (TR.9), "Mở thư mục chẩn đoán", "Xuất gói
/// chẩn đoán…" (TR.4). Dữ liệu chỉ nằm trên máy của bạn.
///
/// Bản dựng thử (Debug) chạy với biến môi trường `TRINHCHIEU_DIAGNOSTICS_TEST=1` có thêm hai lệnh chặn luồng chính,
/// để nghiệm thu bộ canh luồng chính, và menu "Thử: giả rớt thiết bị" (TR.9 mục 4.4) cho từng vai.
struct DiagnosticsCommands: Commands {
    let environment: AppEnvironment

    var body: some Commands {
        CommandGroup(after: .help) {
            Divider()
            Button {
                environment.diagnostics.openHealthBoard()
            } label: {
                Text("Bảng Tình trạng")
            }
            .keyboardShortcut("i", modifiers: [.command, .option])
            .help(Text("Thiết bị, sức khoẻ máy và dòng thời gian của buổi này"))
            Button {
                environment.diagnostics.markNow()
            } label: {
                Text("Đánh dấu lúc này")
            }
            .keyboardShortcut("j", modifiers: [.command, .option])
            .help(Text("Ghi một mốc vào sổ sự kiện, để sau buổi biết chỗ nào bạn thấy lạ"))
            Button {
                environment.diagnostics.openFolder()
            } label: {
                Text("Mở thư mục chẩn đoán")
            }
            .help(Text("Nhật ký sự cố của Hệ thống. Dữ liệu này chỉ nằm trên máy của bạn."))
            Button {
                environment.diagnostics.exportBundle()
            } label: {
                Text("Xuất gói chẩn đoán…")
            }
            .help(Text("Gom nhật ký sự cố thành một tệp ZIP. Dữ liệu này chỉ nằm trên máy của bạn."))
            #if DEBUG
                if ProcessInfo.processInfo.environment["TRINHCHIEU_DIAGNOSTICS_TEST"] == "1" {
                    Divider()
                    Button {
                        Thread.sleep(forTimeInterval: 3)
                    } label: {
                        Text("Thử: chặn luồng chính 3 giây")
                    }
                    Button {
                        for index in 0..<5 {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 * Double(index)) {
                                Thread.sleep(forTimeInterval: 0.3)
                            }
                        }
                    } label: {
                        Text("Thử: chặn luồng chính 300 ms, năm lần")
                    }
                    Menu {
                        ForEach(DeviceRole.allCases, id: \.self) { role in
                            Button {
                                environment.diagnostics.simulateLinkDrops(role, times: 1)
                            } label: {
                                Text(verbatim: "Rớt 2 giây rồi có lại: \(role.localizedName)")
                            }
                        }
                        Divider()
                        ForEach(DeviceRole.allCases, id: \.self) { role in
                            Button {
                                environment.diagnostics.simulateLinkDrops(role, times: 4)
                            } label: {
                                Text(verbatim: "Chập chờn, rớt 4 lần trong 20 giây: \(role.localizedName)")
                            }
                        }
                    } label: {
                        // giữ tiếng Việt: menu thử chỉ có ở bản Debug
                        Text(verbatim: "Thử: giả rớt thiết bị")
                    }
                }
            #endif
        }
    }
}
