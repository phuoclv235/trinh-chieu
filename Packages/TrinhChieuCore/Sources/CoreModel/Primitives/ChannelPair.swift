/// Một cặp kênh liền nhau của thiết bị âm thanh (TK.1): kênh `first` là trái, `first + 1` là phải, đếm từ 0. Trên giao
/// diện ghi từ 1 ("Kênh 3–4"). Gom các chỗ tự tính cặp kênh (tiếng Zoom về, tiếng gửi lên Zoom, ô chọn kênh ở Cài đặt)
/// về một kiểu để cùng một quy tắc lùi khi thiết bị ít kênh hơn lựa chọn.
public struct ChannelPair: Sendable, Hashable, Codable {
    /// Kênh trái, từ 0.
    public var first: Int

    /// Kênh trái lớn nhất nhận được; số lớn hơn (dữ liệu hỏng) bị kẹp lại để phép cộng không tràn.
    public static let maximumFirst = 4_096

    /// `first` âm thì về 0, cực lớn thì kẹp ở `maximumFirst`.
    public init(first: Int) {
        self.first = min(max(0, first), Self.maximumFirst)
    }

    public static let firstTwo = ChannelPair(first: 0)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(first: (try? container.decode(Int.self, forKey: .first)) ?? 0)
    }

    /// Cặp có đủ trên thiết bị có `channelCount` kênh.
    public func isAvailable(channelCount: Int) -> Bool {
        first + 1 < channelCount
    }

    /// Cặp dùng được trên thiết bị có `channelCount` kênh: giữ nếu đủ, không thì về kênh 1–2. Thiết bị dưới 2 kênh: cặp 0
    /// (thiết bị một kênh phát trùng cả hai).
    public func resolved(channelCount: Int) -> ChannelPair {
        isAvailable(channelCount: channelCount) ? self : .firstTwo
    }

    /// Chữ trên giao diện, đếm từ 1: "3–4".
    public var title: String {
        "\(first + 1)–\(first + 2)"
    }

    /// Mọi cặp chọn được trên thiết bị: 1–2, 3–4…; kênh lẻ cuối (số kênh lẻ) bị bỏ. Dưới 2 kênh: không có cặp nào.
    public static func all(channelCount: Int) -> [ChannelPair] {
        guard channelCount >= 2 else { return [] }
        return stride(from: 0, to: channelCount - 1, by: 2).map { ChannelPair(first: $0) }
    }

    /// Bảng kênh cho đầu ra của thiết bị: phần tử `i` là kênh nguồn đưa vào kênh `i` của thiết bị (0 trái, 1 phải) hoặc
    /// −1 (im). Cặp không đủ trên thiết bị thì về kênh 1–2; thiết bị một kênh nhận kênh trái.
    public func channelMap(channelCount: Int) -> [Int] {
        guard channelCount > 0 else { return [] }
        var map = [Int](repeating: -1, count: channelCount)
        let pair = resolved(channelCount: channelCount)
        map[pair.first] = 0
        if pair.first + 1 < channelCount {
            map[pair.first + 1] = 1
        }
        return map
    }

    /// Kênh của thiết bị đọc làm trái, phải khi thu tiếng vào: kênh trái còn trên thiết bị mà kênh phải không còn thì
    /// lấy kênh trái cho cả hai; kênh trái cũng không còn thì về kênh 1 (và 2 nếu có). Thiết bị không kênh: `nil`.
    public func inputChannels(channelCount: Int) -> (left: Int, right: Int)? {
        guard channelCount > 0 else { return nil }
        let left = first < channelCount ? first : 0
        let right = left + 1 < channelCount ? left + 1 : left
        return (left, right)
    }
}
