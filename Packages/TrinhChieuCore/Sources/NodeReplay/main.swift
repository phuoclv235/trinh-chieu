// node-replay: chạy một máy chủ và nhiều máy con trong bộ nhớ theo kịch bản, không đụng mạng (giai đoạn 2b, TM.4).
//
//   swift run --package-path Packages/TrinhChieuCore node-replay [--seed <số>] <kịch bản.jsonl>
//
// Vào: tệp JSONL, mỗi dòng một bước có `at` (giây) và `op` (không có tệp thì đọc stdin). Cách viết các bước ở
// `NodeScript` (`Sources/NodeSync/NodeSimulationScript.swift`); kịch bản mẫu ở
// `Tests/NodeSyncTests/Fixtures/kich-ban-mau.jsonl`.
// Ra (stdout): mỗi sự kiện quan sát được một dòng có mốc giờ giả (pha của máy con, mã ghép, cảnh được vẽ, gán vai,
// cảnh báo của máy chủ, đồng hồ khi `status`). Thống kê và bất biến bị vi phạm ra stderr. Đồng hồ, mạng và nguồn ngẫu
// nhiên là giả: cùng kịch bản, cùng hạt giống thì cùng kết quả từng byte (`scripts/check.sh` so với tệp mẫu).
// Mã thoát: 0 đạt; 1 kịch bản hỏng (báo số dòng) hay không đọc được tệp; 2 có bất biến bị vi phạm.

import Foundation
import NodeSync

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

var arguments = Array(CommandLine.arguments.dropFirst())
var seed: UInt64?
if let index = arguments.firstIndex(of: "--seed") {
    guard arguments.indices.contains(index + 1), let value = UInt64(arguments[index + 1]) else {
        fail("--seed cần một số tự nhiên")
    }
    seed = value
    arguments.removeSubrange(index...(index + 1))
}

let input: String
if let path = arguments.first {
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
        fail("Không đọc được \(path)")
    }
    input = text
} else {
    input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
}

let steps: [NodeScriptStep]
switch NodeScript.parse(input) {
case .success(let parsed):
    steps = parsed
case .failure(let error):
    fail(error.description)
}

let result = await NodeSimulation(steps: steps, seed: seed).run()
for line in result.lines {
    print(line)
}
FileHandle.standardError.write(Data((result.stats.joined(separator: "\n") + "\n").utf8))
if !result.violations.isEmpty {
    exit(2)
}
