import Foundation

/// Phần đầu tệp tự dựng cho các định dạng media và lưu trữ, để thử bộ đọc mà không phải commit tệp mẫu lớn.
///
/// Chỉ phần đầu là đúng định dạng; dữ liệu phía sau rất ít hoặc rác. Kích thước khai báo đặt được để tạo phần đầu
/// "nói dối" (ảnh 60.000 × 60.000, video dài 10^9 giây).
public enum SyntheticHeaders {
    /// Ảnh PNG 1 × 1 hợp lệ (67 byte).
    public static func tinyPNG() -> Data {
        let base64 =
            "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        return Data(base64Encoded: base64) ?? Data()
    }

    /// PNG có khối IHDR đúng (CRC đúng) khai báo `width` × `height`, theo sau là một khối IDAT rác và IEND.
    public static func pngHeader(width: UInt32, height: UInt32) -> Data {
        var data = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        var header = Data()
        header.appendBigEndian(width)
        header.appendBigEndian(height)
        // Độ sâu 8 bit, RGBA, nén mặc định, lọc mặc định, không đan xen.
        header.append(contentsOf: [8, 6, 0, 0, 0])
        data.appendPNGChunk(type: "IHDR", payload: header)
        data.appendPNGChunk(type: "IDAT", payload: Data([0x78, 0x9C, 0x01, 0x02, 0x03, 0x04]))
        data.appendPNGChunk(type: "IEND", payload: Data())
        return data
    }

    /// MP4 có `ftyp` và `moov/mvhd` khai báo thời lượng `durationSeconds` (thang 1 đơn vị mỗi giây), không có rãnh
    /// nào, rồi một hộp `mdat` khai báo dài gần 4 GB mà không có dữ liệu.
    public static func mp4Header(durationSeconds: UInt32) -> Data {
        var data = Data()
        // ftyp: cỡ 20, nhãn chính isom, phiên bản phụ 0x200, một nhãn tương thích.
        data.appendBigEndian(UInt32(20))
        data.append(contentsOf: Array("ftypisom".utf8))
        data.appendBigEndian(UInt32(0x200))
        data.append(contentsOf: Array("isom".utf8))
        // moov chứa đúng một mvhd phiên bản 0 (108 byte).
        data.appendBigEndian(UInt32(116))
        data.append(contentsOf: Array("moov".utf8))
        data.appendBigEndian(UInt32(108))
        data.append(contentsOf: Array("mvhd".utf8))
        data.appendBigEndian(UInt32(0))  // phiên bản, cờ
        data.appendBigEndian(UInt32(0))  // ngày tạo
        data.appendBigEndian(UInt32(0))  // ngày sửa
        data.appendBigEndian(UInt32(1))  // thang thời gian: 1 đơn vị mỗi giây
        data.appendBigEndian(durationSeconds)
        data.appendBigEndian(UInt32(0x0001_0000))  // tốc độ 1,0
        data.append(contentsOf: [0x01, 0x00])  // âm lượng 1,0
        data.append(Data(count: 10))  // dành riêng
        let matrix: [UInt32] = [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000]
        for value in matrix {
            data.appendBigEndian(value)
        }
        data.append(Data(count: 24))  // pre_defined
        data.appendBigEndian(UInt32(2))  // mã rãnh kế tiếp
        // mdat khai báo 0xFFFFFFF0 byte, không có byte nào.
        data.appendBigEndian(UInt32(0xFFFF_FFF0))
        data.append(contentsOf: Array("mdat".utf8))
        return data
    }

    /// MP3: thẻ ID3v2.3 khai báo `id3Size` byte (mã hoá 7 bit mỗi byte), theo sau là một khung MPEG-1 Layer III
    /// 128 kbps 44,1 kHz toàn số 0.
    public static func mp3Header(id3Size: UInt32 = 0) -> Data {
        var data = Data(Array("ID3".utf8))
        data.append(contentsOf: [0x03, 0x00, 0x00])
        let size = min(id3Size, 0x0FFF_FFFF)
        data.append(contentsOf: [
            UInt8((size >> 21) & 0x7F), UInt8((size >> 14) & 0x7F), UInt8((size >> 7) & 0x7F), UInt8(size & 0x7F),
        ])
        data.append(contentsOf: [0xFF, 0xFB, 0x90, 0x64])
        data.append(Data(count: 413))
        return data
    }

    /// WAV PCM 48 kHz, 2 kênh, 16 bit, khối `data` khai báo `dataBytes` byte; chỉ ghi tối đa 64 byte số 0.
    public static func wavHeader(dataBytes: UInt32) -> Data {
        var data = Data(Array("RIFF".utf8))
        data.appendLittleEndian(dataBytes &+ 36)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        data.appendLittleEndian(UInt32(16))
        data.appendLittleEndian(UInt16(1))  // PCM
        data.appendLittleEndian(UInt16(2))  // 2 kênh
        data.appendLittleEndian(UInt32(48_000))
        data.appendLittleEndian(UInt32(48_000 * 4))
        data.appendLittleEndian(UInt16(4))
        data.appendLittleEndian(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        data.appendLittleEndian(dataBytes)
        data.append(Data(count: Int(min(dataBytes, 64))))
        return data
    }

    /// ZIP không có mục nào: chỉ bản ghi kết thúc thư mục trung tâm (22 byte).
    public static func emptyZIP() -> Data {
        Data([0x50, 0x4B, 0x05, 0x06]) + Data(count: 18)
    }

    /// Phần đầu 100 byte của tệp SQLite, trang 4096 byte, không có trang nào phía sau.
    public static func sqliteHeader() -> Data {
        var data = Data(Array("SQLite format 3".utf8))
        data.append(0)
        data.appendBigEndian(UInt16(4_096))
        data.append(contentsOf: [1, 1, 0, 64, 32, 32])
        data.append(Data(count: 100 - data.count))
        return data
    }

    /// CRC-32 (IEEE) như PNG và ZIP dùng.
    public static func crc32(_ bytes: some Sequence<UInt8>) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xEDB8_8320 : crc >> 1
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

extension Data {
    mutating func appendBigEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.bigEndian) { append(contentsOf: $0) }
    }

    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }

    mutating func appendPNGChunk(type: String, payload: Data) {
        appendBigEndian(UInt32(payload.count))
        let typeAndPayload = Data(Array(type.utf8)) + payload
        append(typeAndPayload)
        appendBigEndian(SyntheticHeaders.crc32(typeAndPayload))
    }
}
