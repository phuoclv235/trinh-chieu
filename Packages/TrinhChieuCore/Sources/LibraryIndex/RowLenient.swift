import GRDB

extension Row {
    /// Đọc một ô mà không bao giờ sập: NULL, sai kiểu hay thiếu cột đều trả `nil`. Subscript không tuỳ chọn của GRDB
    /// dừng chương trình khi tệp cơ sở dữ liệu hỏng có ô NULL hay sai kiểu (TR.6).
    func lenient<Value: DatabaseValueConvertible>(_ index: Int, as type: Value.Type = Value.self) -> Value? {
        guard index >= 0, index < count else { return nil }
        let raw: DatabaseValue = self[index]
        return Value.fromDatabaseValue(raw)
    }

    /// Như bản theo chỉ số cột nhưng theo tên cột.
    func lenient<Value: DatabaseValueConvertible>(_ column: String, as type: Value.Type = Value.self) -> Value? {
        guard let raw: DatabaseValue = self[column] else { return nil }
        return Value.fromDatabaseValue(raw)
    }
}
