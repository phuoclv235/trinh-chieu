import Foundation

/// Nhiệm kỳ (`term`) của cặp Máy chính và Máy dự phòng (TM.11, mục 3 và 5.4): số nguyên không âm, tăng một mỗi lần
/// quyền điều khiển đổi máy, không bao giờ lùi. Mọi quyết định "ai là máy chủ" dựa vào số này, không dựa vào đồng hồ.
/// Máy chủ chưa từng có cặp dự phòng (hay bản cũ) là 0.
public enum StandbyTerm {
    /// Trần để một tin hỏng không đẩy nhiệm kỳ lên quá xa khiến không máy nào theo kịp.
    public static let maxValue = 1_000_000_000

    /// Số đọc từ mạng hay đĩa: âm hay quá trần là không hợp lệ.
    public static func isValid(_ term: Int) -> Bool {
        (0...maxValue).contains(term)
    }

    /// Nhiệm kỳ kế tiếp sau mọi số đã biết. Số không hợp lệ bị bỏ.
    public static func next(after terms: Int...) -> Int {
        next(afterAll: terms)
    }

    static func next(afterAll terms: [Int]) -> Int {
        min((terms.filter(isValid).max() ?? 0) + 1, maxValue)
    }

    /// Máy con theo máy chủ có nhiệm kỳ `term` không, khi đã từng thấy `highest` (mục 5.4 điều 2).
    public static func follows(_ term: Int, highest: Int) -> Bool {
        term >= highest
    }

    /// Đọc khoan dung một trường `term`: vắng, sai kiểu, ngoài khoảng là 0.
    static func read<Key: CodingKey>(_ container: KeyedDecodingContainer<Key>, _ key: Key) -> Int {
        let raw = (try? container.decodeIfPresent(Int.self, forKey: key)) ?? nil
        return raw.flatMap { isValid($0) ? $0 : nil } ?? 0
    }
}

/// Nhiệm kỳ đọc lại từ đĩa lúc mở ứng dụng.
public struct StandbyTermLoad: Sendable, Hashable {
    public var record: StandbyTermRecord
    /// Tệp hỏng: số này là suy ra (số lớn nhất còn đọc được cộng một), chưa chắc máy này đang cầm quyền. Xem
    /// ``MasterStartup``.
    public var recovered: Bool

    public init(record: StandbyTermRecord, recovered: Bool) {
        self.record = record
        self.recovered = recovered
    }
}

/// Tệp nhiệm kỳ trên đĩa của một máy. Tầng ứng dụng ghi nguyên tử (`encoded()`), ghi xong mới làm việc khác.
public struct StandbyTermRecord: Sendable, Hashable, Codable {
    public private(set) var term: Int
    /// Từ lúc nào máy này cầm nhiệm kỳ đó (chỉ để hiện "từ 09:31"); không dùng để quyết định.
    public var since: Date?

    public init(term: Int = 0, since: Date? = nil) {
        self.term = min(max(term, 0), StandbyTerm.maxValue)
        self.since = since
    }

    /// Chỉ nâng, không bao giờ hạ. `false` khi số mới không lớn hơn (không cần ghi đĩa).
    @discardableResult
    public mutating func raise(to next: Int, since: Date? = nil) -> Bool {
        guard StandbyTerm.isValid(next), next > term else {
            return false
        }
        term = next
        self.since = since
        return true
    }

    private enum CodingKeys: String, CodingKey {
        case term
        case since
    }

    /// Thiếu `term`, sai kiểu hay ngoài khoảng là tệp hỏng (ném lỗi cho ``load(_:own:seen:)``).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let term = try container.decode(Int.self, forKey: .term)
        guard StandbyTerm.isValid(term) else {
            throw DecodingError.dataCorruptedError(forKey: .term, in: container, debugDescription: "nhiệm kỳ lạ")
        }
        self.term = term
        since = (try? container.decodeIfPresent(Date.self, forKey: .since)) ?? nil
    }

    public func encoded() -> Data {
        Data((NodeCoding.encodeLine(self) ?? "{\"term\":\(term)}").utf8)
    }

    /// Đọc lại lúc mở ứng dụng; không ném lỗi.
    /// - `data`: nội dung tệp; `nil` khi chưa có tệp.
    /// - `own`: nhiệm kỳ của chính máy này ở nguồn khác (dấu nhận quyền trong sổ).
    /// - `seen`: nhiệm kỳ của máy khác từng thấy (Bonjour, `hello`).
    ///
    /// Tệp đọc được thì lấy số lớn nhất của tệp và `own`, không lấy `seen` (đó là quyền của máy khác). Tệp hỏng thì lấy
    /// số lớn nhất trong mọi nguồn cộng một (mục 12), và đánh dấu ``StandbyTermLoad/recovered``.
    public static func load(_ data: Data?, own: [Int] = [], seen: [Int] = []) -> StandbyTermLoad {
        let mine = own.filter(StandbyTerm.isValid).max() ?? 0
        guard let data else {
            return StandbyTermLoad(record: StandbyTermRecord(term: mine), recovered: false)
        }
        if var record = try? NodeCoding.makeDecoder().decode(StandbyTermRecord.self, from: data) {
            record.raise(to: mine)
            return StandbyTermLoad(record: record, recovered: false)
        }
        return StandbyTermLoad(record: StandbyTermRecord(term: StandbyTerm.next(afterAll: own + seen)), recovered: true)
    }
}

/// Máy chính mở lại (mục 5.4 điều 3): trước khi phát cảnh, dò các máy chủ cùng `masterID` trong ``probeTime`` giây rồi
/// quyết định. Cũng dùng khi mạng nối lại lúc cả hai đang là máy chủ (điều 4). Thuần.
public enum MasterStartup {
    /// Thời gian dò (giây): Bonjour và `GET /node/term`.
    public static let probeTime: TimeInterval = 2

    /// Một máy chủ khác cùng `masterID` đang chạy.
    public struct Found: Sendable, Hashable {
        public var term: Int
        /// Từ lúc nào máy đó cầm quyền (`GET /node/term`), cho câu "đang điều khiển từ 09:31".
        public var since: Date?

        public init(term: Int, since: Date? = nil) {
            self.term = term
            self.since = since
        }
    }

    public enum Decision: Sendable, Hashable {
        /// Chạy (hay chạy tiếp) làm máy chủ như thường.
        case run
        /// Máy kia có nhiệm kỳ cao hơn: không làm máy chủ, hiện hộp hỏi. Không tự bỏ cổng ra đang chiếu.
        case ask(Found)
    }

    /// `own.recovered`: nhiệm kỳ của máy này chỉ là suy ra từ tệp hỏng (đã cộng một) nên một máy khác đang chạy từ số
    /// ngay dưới đó trở lên vẫn được coi là đang cầm quyền; không thì tệp hỏng thành cách giành quyền.
    public static func decide(own: StandbyTermLoad, found: [Found]) -> Decision {
        guard let best = found.filter({ StandbyTerm.isValid($0.term) }).max(by: { $0.term < $1.term }) else {
            return .run
        }
        let mine = own.recovered ? own.record.term - 1 : own.record.term
        if best.term > mine || (own.recovered && best.term == mine && best.term > 0) {
            return .ask(best)
        }
        return .run
    }
}
